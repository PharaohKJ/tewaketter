require "test_helper"

class PostVersionTest < ActiveSupport::TestCase
  setup do
    @author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    @project = Project.create!(name: "Campaign", creator: @author)
    @post = @project.posts.create!(author: @author, title: "Title v1", body: "Body v1")
  end

  test "automatically creates version 1 on post creation with author name" do
    assert_equal 1, @post.versions.count
    version = @post.versions.first
    assert_equal 1, version.version_number
    assert_equal "Author", version.editor_name
    assert_equal @author, version.editor
    assert_equal "Title v1", version.title
    assert_equal "Body v1", version.body
  end

  test "creates version 2 when title or body is updated" do
    editor = User.create!(x_uid: "x-editor", username: "editor", name: "Editor User")
    Current.user = editor

    @post.update!(title: "Title v2", body: "Body v2")

    assert_equal 2, @post.versions.count
    v2 = @post.versions.last
    assert_equal 2, v2.version_number
    assert_equal "Editor User", v2.editor_name
    assert_equal editor, v2.editor
    assert_equal "Title v2", v2.title
    assert_equal "Body v2", v2.body
  ensure
    Current.user = nil
  end

  test "does not create new version when updating non-content attributes like status" do
    assert_no_difference("@post.versions.count") do
      @post.update!(status: :failed, error_code: "err", error_message: "failed")
    end
  end
end
