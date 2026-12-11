require "test_helper"

class PostPublisherTest < ActiveSupport::TestCase
  PNG = Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aWQAAAAASUVORK5CYII=")
  setup do
    @admin = User.create!(x_uid: "x-admin", username: "admin", name: "Admin")
    @social_account = SocialAccount.create!(
      external_uid: "5555",
      username: "team_x",
      name: "Team X",
      access_token: "valid-token",
      refresh_token: "valid-refresh",
      token_expires_at: 2.hours.from_now,
      connected_by: @admin
    )
    @project = Project.create!(name: "Campaign", creator: @admin, social_account: @social_account)
    @post = @project.posts.create!(author: @admin, title: "Internal Title", body: "Hello from team_x")
    @post.claim_for_publishing!
    @post.reload
  end

  test "publishes via XApi.client and records external_post_id and external_post_url" do
    assert PostPublisher.new(@post).call

    @post.reload
    assert_equal "published", @post.status
    assert_not_nil @post.posted_at
    assert_not_nil @post.external_post_id
    assert_equal "https://x.com/team_x/status/#{@post.external_post_id}", @post.external_post_url
    assert_equal 1, XApi::MockClient.instance.published_posts.size
    assert_equal "Hello from team_x", XApi::MockClient.instance.published_posts.first[:text]
    assert_equal "valid-token", XApi::MockClient.instance.published_posts.first[:access_token]
  end

  test "marks post failed when project has no connected social account" do
    @project.update!(social_account: nil)

    assert_not PostPublisher.new(@post).call
    @post.reload
    assert_equal "failed", @post.status
    assert_equal "unlinked", @post.error_code
    assert_present_message @post.error_message
  end

  test "refreshes token once and retries when X API returns 401" do
    XApi::MockClient.instance.enqueue_post_error(XApi::UnauthorizedError.new("Token expired"))

    assert PostPublisher.new(@post).call

    @post.reload
    assert_equal "published", @post.status
    assert_equal [ "valid-refresh" ], XApi::MockClient.instance.refreshed_tokens
    assert_equal @social_account.reload.access_token, XApi::MockClient.instance.published_posts.first[:access_token]
  end

  test "marks post failed with unauthorized if retry after refresh also fails" do
    XApi::MockClient.instance.enqueue_post_error(
      XApi::UnauthorizedError.new("Token expired"),
      XApi::UnauthorizedError.new("Still invalid")
    )

    assert_not PostPublisher.new(@post).call
    @post.reload
    assert_equal "failed", @post.status
    assert_equal "unauthorized", @post.error_code
  end

  test "records duplicate and unknown errors without automatic retry" do
    XApi::MockClient.instance.enqueue_post_error(XApi::ForbiddenError.new("Duplicate content", code: "duplicate"))
    assert_not PostPublisher.new(@post).call
    assert_equal "failed", @post.reload.status
    assert_equal "duplicate", @post.error_code

    @post.claim_for_publishing!
    @post.reload
    XApi::MockClient.instance.enqueue_post_error(XApi::ServerError.new("Timed out"))
    assert_not PostPublisher.new(@post).call
    assert_equal "failed", @post.reload.status
    assert_equal "unknown", @post.error_code
  end

  test "re-raises RateLimitError when raise_on_rate_limit is true" do
    XApi::MockClient.instance.enqueue_post_error(XApi::RateLimitError.new("Too many requests"))

    assert_raises(XApi::RateLimitError) do
      PostPublisher.new(@post, raise_on_rate_limit: true).call
    end
    assert_equal "posting", @post.reload.status
  end

  test "uploads each saved image and publishes its media ids" do
    @post.images.attach(io: StringIO.new(PNG), filename: "first.png", content_type: "image/png")
    @post.images.attach(io: StringIO.new(PNG + "second"), filename: "second.png", content_type: "image/png")

    assert PostPublisher.new(@post).call
    images = XApi::MockClient.instance.uploaded_images
    assert_equal [ PNG, PNG + "second" ], images.map { |image| image[:media] }
    assert_equal images.map { |image| image[:id] }, XApi::MockClient.instance.published_posts.first[:media_ids]
  end

  test "refreshes token when an image upload is unauthorized" do
    @post.images.attach(io: StringIO.new(PNG), filename: "first.png", content_type: "image/png")
    XApi::MockClient.instance.enqueue_upload_error(XApi::UnauthorizedError.new("Token expired"))

    assert PostPublisher.new(@post).call
    assert_equal [ "valid-refresh" ], XApi::MockClient.instance.refreshed_tokens
    assert_equal @social_account.reload.access_token, XApi::MockClient.instance.uploaded_images.first[:access_token]
  end

  test "does not publish when an image upload fails" do
    @post.images.attach(io: StringIO.new(PNG), filename: "first.png", content_type: "image/png")
    XApi::MockClient.instance.enqueue_upload_error(XApi::InvalidRequestError.new("Invalid image"))

    assert_not PostPublisher.new(@post).call
    assert_equal "failed", @post.reload.status
    assert_empty XApi::MockClient.instance.published_posts
  end

  test "marks the post failed when a saved image is missing" do
    @post.images.attach(io: StringIO.new(PNG), filename: "image.png", content_type: "image/png")
    blob = @post.images.first.blob
    blob.service.delete(blob.key)

    assert_not PostPublisher.new(@post).call
    assert_equal "failed", @post.reload.status
    assert_empty XApi::MockClient.instance.published_posts
  end

  private

  def assert_present_message(value)
    assert value.present?, "Expected error message to be present"
  end
end
