require "test_helper"

class PostTest < ActiveSupport::TestCase
  setup do
    @author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    @project = Project.create!(name: "Campaign", creator: @author)
    @post = @project.posts.create!(author: @author, title: "Draft Title", body: "A draft")
  end

  test "title is required" do
    @post.title = ""
    assert_not @post.valid?
    assert_includes @post.errors.attribute_names, :title
  end

  test "title is limited to 100 characters" do
    @post.title = "a" * 101
    assert_not @post.valid?
    assert_includes @post.errors.attribute_names, :title
  end

  test "body is limited to 280 characters" do
    @post.body = "a" * 281
    assert_not @post.valid?
    assert_includes @post.errors.attribute_names, :body
  end

  test "assignee must be a project member" do
    outsider = User.create!(x_uid: "x-outsider", username: "outsider", name: "Outsider")
    @post.assignee = outsider

    assert_not @post.valid?
  end

  test "only one caller can claim a post for publishing" do
    assert @post.claim_for_publishing!
    assert_not @post.claim_for_publishing!
    assert_equal "posting", @post.reload.status
  end

  test "scheduled posts require a future time" do
    @post.status = :scheduled
    @post.scheduled_at = 1.minute.ago

    assert_not @post.valid?
    assert_includes @post.errors.attribute_names, :scheduled_at
  end

  test "editing a failed post resets it to a draft" do
    @post.update!(status: :failed, error_code: "invalid", error_message: "retry")

    @post.update!(body: "Corrected draft")

    assert_equal "draft", @post.status
    assert_nil @post.error_code
  end
end
