require "test_helper"
require "base64"

class PostImagesTest < ActionDispatch::IntegrationTest
  PNG = Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aWQAAAAASUVORK5CYII=")

  setup do
    @user = User.create!(x_uid: "mock:images", username: "images", name: "Images")
    @project = Project.create!(name: "Images", creator: @user)
    post session_path, params: { username: "images" }
  end

  test "saves four images with a draft" do
    assert_difference("Post.count", 1) do
      post project_posts_path(@project), params: { post: { title: "Title", body: "Body", creation_mode: "draft", images: Array.new(4) { upload } } }
    end

    assert_response :redirect
    assert_equal 4, Post.last.images.count
  end

  test "rejects more than four images" do
    assert_no_difference("Post.count") do
      post project_posts_path(@project), params: { post: { title: "Title", body: "Body", creation_mode: "draft", images: Array.new(5) { upload } } }
    end

    assert_response :unprocessable_entity
  end

  test "rejects an image exceeding five megabytes" do
    assert_no_difference("Post.count") do
      post project_posts_path(@project), params: { post: { title: "Title", body: "Body", creation_mode: "draft", images: [ upload(PNG + ("x" * (5.megabytes - PNG.bytesize + 1))) ] } }
    end

    assert_response :unprocessable_entity
  end

  test "rejects an invalid image type" do
    assert_no_difference("Post.count") do
      post project_posts_path(@project), params: { post: { title: "Title", body: "Body", creation_mode: "draft", images: [ upload("not an image", "text/plain") ] } }
    end

    assert_response :unprocessable_entity
  end

  test "accepts an image exactly five megabytes" do
    content = PNG + ("x" * (5.megabytes - PNG.bytesize))
    assert_difference("Post.count", 1) do
      post project_posts_path(@project), params: { post: { title: "Title", body: "Body", images: [ upload(content) ] } }
    end
    assert_equal 5.megabytes, Post.last.images.first.blob.byte_size
  end

  test "keeps existing images on invalid update and can replace one" do
    record = @project.posts.create!(author: @user, title: "Title", body: "Body")
    record.images.attach(io: StringIO.new(PNG), filename: "original.png", content_type: "image/png")
    attachment_id = record.images.first.id

    patch project_post_path(@project, record), params: { post: { title: "Updated", body: "Body", remove_image_ids: [ attachment_id ], images: [ upload("bad", "text/plain") ] } }
    assert_response :unprocessable_entity
    assert_equal [ attachment_id ], record.reload.images.map(&:id)
    assert_equal "Title", record.title

    patch project_post_path(@project, record), params: { post: { title: "Updated", body: "Body", remove_image_ids: [ attachment_id ], images: [ upload ] } }
    assert_response :redirect
    assert_equal 1, record.reload.images.count
    assert_not_equal attachment_id, record.images.first.id
  end

  test "does not allow deleting another post's attachment" do
    record = @project.posts.create!(author: @user, title: "Title", body: "Body")
    other = @project.posts.create!(author: @user, title: "Other", body: "Body")
    other.images.attach(io: StringIO.new(PNG), filename: "other.png", content_type: "image/png")

    patch project_post_path(@project, record), params: { post: { title: "Title", body: "Body", remove_image_ids: [ other.images.first.id ] } }
    assert_response :not_found
    assert_equal 1, other.reload.images.count
  end

  test "changing images clears the review" do
    record = @project.posts.create!(author: @user, title: "Title", body: "Body")
    record.post_reviews.create!(user: @user, decision: :ng)
    patch project_post_path(@project, record), params: { post: { title: "Title", body: "Body", images: [ upload ] } }
    assert_response :redirect
    assert_empty record.post_reviews.reload
  end

  test "counts existing images when adding more" do
    record = @project.posts.create!(author: @user, title: "Title", body: "Body")
    record.images.attach(io: StringIO.new(PNG), filename: "original.png", content_type: "image/png")

    patch project_post_path(@project, record), params: { post: { title: "Title", body: "Body", images: Array.new(4) { upload } } }
    assert_response :unprocessable_entity
    assert_equal 1, record.reload.images.count
  end

  private

  def upload(content = PNG, type = "image/png")
    Rack::Test::UploadedFile.new(StringIO.new(content), type, true, original_filename: "test.png")
  end
end
