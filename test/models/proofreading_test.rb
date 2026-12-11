require "test_helper"

class ProofreadingTest < ActiveSupport::TestCase
  setup do
    @author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    @project = Project.create!(name: "Campaign", creator: @author)
    @post = @project.posts.create!(author: @author, title: "Original Title", body: "Original")
    @proofreading = @post.proofreadings.create!(requester: @author, source_body: @post.body)
  end

  test "applying a successful suggestion updates the post and records the application" do
    @proofreading.update!(status: :succeeded, suggested_body: "Improved")
    @post.post_reviews.create!(user: @author, decision: :ng)

    @proofreading.apply!

    assert_equal "Improved", @post.reload.body
    assert_not_nil @proofreading.reload.applied_at
    assert_empty @post.post_reviews
  end

  test "a stale suggestion cannot overwrite a newer draft" do
    @proofreading.update!(status: :succeeded, suggested_body: "Stale suggestion")
    @post.update!(body: "Newer draft")

    assert_raises(ActiveRecord::RecordInvalid) { @proofreading.apply! }
    assert_equal "Newer draft", @post.reload.body
  end
end
