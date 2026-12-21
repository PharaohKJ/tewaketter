require "test_helper"
require "base64"

class AlbumPostSelectionTest < ActionDispatch::IntegrationTest
  PNG = Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aWQAAAAASUVORK5CYII=")

  setup do
    @user = User.create!(x_uid: "mock:album_post", username: "album_post", name: "Album")
    @project = Project.create!(name: "Album", creator: @user)
    post session_path, params: { username: "album_post" }
  end

  test "creates a post from album images and preserves them after album deletion" do
    images = Array.new(4) { album_image(@project) }
    post project_posts_path(@project), params: { post: { title: "Title", body: "Body", album_selection_present: "1", album_image_ids: images.map { |image| selection(image) } } }
    assert_response :redirect
    record = @project.posts.last
    assert_equal images.map { |image| image.image.blob.id }, record.images.map(&:blob_id)
    images.first.destroy!
    assert record.reload.images.first.blob.download.present?
  end

  test "rejects selections from another project, stale images and more than four images" do
    other = Project.create!(name: "Other", creator: @user)
    foreign = album_image(other)
    five = Array.new(5) { album_image(@project) }
    [ [ selection(foreign) ], [ "#{five.first.id}:0" ], five.map { |image| selection(image) } ].each do |ids|
      assert_no_difference("Post.count") do
        post project_posts_path(@project), params: { post: { title: "Title", body: "Body", album_selection_present: "1", album_image_ids: ids } }
      end
      assert_response :unprocessable_entity
    end
  end

  test "editing selection updates images and clears reviews only for actual changes" do
    first, second = Array.new(2) { album_image(@project) }
    record = @project.posts.create!(author: @user, title: "Title", body: "Body")
    record.images.attach(first.image.blob)
    record.post_reviews.create!(user: @user, decision: :ng)
    patch project_post_path(@project, record), params: { post: { title: "Title", body: "Body", album_selection_present: "1", album_image_ids: [ selection(first) ] } }
    assert_response :redirect
    assert_equal 1, record.post_reviews.count

    patch project_post_path(@project, record), params: { post: { title: "Title", body: "Body", album_selection_present: "1", album_image_ids: [ selection(second) ] } }
    assert_response :redirect
    assert_equal [ second.image.blob.id ], record.reload.images.map(&:blob_id)
    assert_empty record.post_reviews
  end

  private

  def album_image(project)
    image = project.album_images.new(title: "Image")
    image.image.attach(io: StringIO.new(PNG), filename: "image.png", content_type: "image/png")
    image.save!
    image
  end

  def selection(image)
    "#{image.id}:#{image.image.blob.id}"
  end
end
