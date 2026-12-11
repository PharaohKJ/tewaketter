require "test_helper"

class PublishPostJobTest < ActiveJob::TestCase
  setup do
    @author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    @social_account = SocialAccount.create!(
      external_uid: "4242",
      username: "scheduled_x",
      name: "Scheduled X",
      access_token: "scheduled-access-token",
      refresh_token: "scheduled-refresh-token",
      token_expires_at: 2.hours.from_now,
      connected_by: @author
    )
    @project = Project.create!(name: "Campaign", creator: @author, social_account: @social_account)
    @post = @project.posts.create!(author: @author, title: "Scheduled Title", body: "Scheduled message")
  end

  test "publishes a current scheduled post via XApi client when its scheduled time arrives" do
    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)

    travel_to run_at do
      PublishPostJob.perform_now(@post, scheduled_at: run_at)
    end

    @post.reload
    assert_equal "published", @post.status
    assert_not_nil @post.posted_at
    assert_not_nil @post.external_post_id
    assert_equal "https://x.com/scheduled_x/status/#{@post.external_post_id}", @post.external_post_url
    assert_equal 1, XApi::MockClient.instance.published_posts.size
    assert_equal "Scheduled message", XApi::MockClient.instance.published_posts.first[:text]
  end

  test "uploads saved images when a scheduled post is published" do
    image = Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aWQAAAAASUVORK5CYII=")
    @post.images.attach(io: StringIO.new(image), filename: "image.png", content_type: "image/png")
    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)

    travel_to(run_at) { PublishPostJob.perform_now(@post, scheduled_at: run_at) }
    assert @post.reload.published?
    assert_equal image, XApi::MockClient.instance.uploaded_images.first[:media]
    assert_equal [ XApi::MockClient.instance.uploaded_images.first[:id] ], XApi::MockClient.instance.published_posts.first[:media_ids]
  end

  test "marks scheduled post as failed when project has no connected X account" do
    @project.update!(social_account: nil)
    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)

    travel_to run_at do
      PublishPostJob.perform_now(@post, scheduled_at: run_at)
    end

    @post.reload
    assert_equal "failed", @post.status
    assert_equal "unlinked", @post.error_code
  end

  test "retries on rate limit and marks failed after attempts are exhausted" do
    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)
    XApi::MockClient.instance.enqueue_post_error(
      XApi::RateLimitError.new("Limit 1"),
      XApi::RateLimitError.new("Limit 2"),
      XApi::RateLimitError.new("Limit 3")
    )

    travel_to run_at do
      perform_enqueued_jobs do
        PublishPostJob.perform_later(@post, scheduled_at: run_at)
      end
    end

    @post.reload
    assert_equal "failed", @post.status
    assert_equal "rate_limited", @post.error_code
  end

  test "a stale job does not publish after schedule changes or is cancelled" do
    first_time = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: first_time, by: @author)
    second_time = 2.hours.from_now
    @post.schedule!(at: second_time, by: @author)

    travel_to 3.hours.from_now do
      PublishPostJob.perform_now(@post, scheduled_at: first_time)
    end
    assert_equal "scheduled", @post.reload.status

    @post.cancel_schedule!
    travel_to 4.hours.from_now do
      PublishPostJob.perform_now(@post, scheduled_at: second_time)
    end
    assert_equal "draft", @post.reload.status
  end

  test "review-required scheduled post with an ng expires once without publishing" do
    run_at = 1.hour.from_now.change(usec: 0)
    @post.update!(requires_review: true)
    @post.post_reviews.create!(user: @author, decision: :ng)
    @post.schedule!(at: run_at, by: @author)

    travel_to run_at do
      2.times { PublishPostJob.perform_now(@post, scheduled_at: run_at) }
    end

    assert @post.reload.expired?
    assert_empty XApi::MockClient.instance.published_posts
    assert_equal 1, @post.post_review_expirations.count
    expiration = @post.post_review_expirations.first
    assert_equal run_at, expiration.scheduled_at
    assert_equal run_at, expiration.expired_at
    assert_equal 1, @post.post_reviews.count
  end

  test "review-required scheduled post without ng publishes" do
    run_at = 1.hour.from_now.change(usec: 0)
    @post.update!(requires_review: true)
    @post.schedule!(at: run_at, by: @author)

    travel_to(run_at) { PublishPostJob.perform_now(@post, scheduled_at: run_at) }

    assert @post.reload.published?
    assert_empty @post.post_review_expirations
    assert_equal 1, XApi::MockClient.instance.published_posts.size
  end

  test "ordinary scheduled post publishes even with an ng" do
    run_at = 1.hour.from_now.change(usec: 0)
    @post.post_reviews.create!(user: @author, decision: :ng)
    @post.schedule!(at: run_at, by: @author)

    travel_to(run_at) { PublishPostJob.perform_now(@post, scheduled_at: run_at) }

    assert @post.reload.published?
    assert_empty @post.post_review_expirations
  end

  test "an ng among approvals expires each rescheduled attempt and retains reviews" do
    reviewer = User.create!(x_uid: "x-reviewer", username: "reviewer", name: "Reviewer")
    @post.update!(requires_review: true)
    @post.post_reviews.create!(user: @author, decision: :ok)
    @post.post_reviews.create!(user: reviewer, decision: :ng)

    first_time = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: first_time, by: @author)
    travel_to(first_time) { PublishPostJob.perform_now(@post, scheduled_at: first_time) }
    assert @post.reload.expired?

    second_time = 2.hours.from_now.change(usec: 0)
    @post.schedule!(at: second_time, by: @author)
    travel_to(second_time) { PublishPostJob.perform_now(@post, scheduled_at: second_time) }

    assert @post.reload.expired?
    assert_equal [ first_time, second_time ], @post.post_review_expirations.order(:scheduled_at).pluck(:scheduled_at)
    assert_equal 2, @post.post_reviews.count
    assert_empty XApi::MockClient.instance.published_posts
  end

  test "review-required scheduled post with only approvals publishes" do
    run_at = 1.hour.from_now.change(usec: 0)
    @post.update!(requires_review: true)
    @post.post_reviews.create!(user: @author, decision: :ok)
    @post.schedule!(at: run_at, by: @author)

    travel_to(run_at) { PublishPostJob.perform_now(@post, scheduled_at: run_at) }

    assert @post.reload.published?
    assert_equal 1, @post.post_reviews.count
    assert_empty @post.post_review_expirations
  end
end
