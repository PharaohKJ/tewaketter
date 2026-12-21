require "test_helper"
require_relative "../support/album_image_test_helper"

class AlbumImageTest < ActiveSupport::TestCase
  include AlbumImageTestHelper

  setup do
    user = User.create!(x_uid: "mock:album-model", username: "album-model", name: "Album")
    @project = Project.create!(name: "Album", creator: user)
  end

  test "requires a title and an image" do
    image = @project.album_images.new
    assert_not image.valid?
    assert image.errors[:title].any?
    assert image.errors[:image].any?
  end

  test "checks image bytes and the five megabyte boundary" do
    image = @project.album_images.new(title: "Image")
    image.image = { io: StringIO.new("not an image"), filename: "fake.png", content_type: "image/png", identify: false }
    assert_not image.valid?
    assert image.errors[:image].any?

    image.image = { io: StringIO.new(png_bytes + "x" * (5.megabytes - png_bytes.bytesize)), filename: "image.png", content_type: "image/png" }
    assert image.valid?, image.errors.full_messages.inspect

    image.image = { io: StringIO.new(png_bytes + "x" * (5.megabytes - png_bytes.bytesize + 1)), filename: "image.png", content_type: "image/png" }
    assert_not image.valid?
    assert image.errors[:image].any?
  end

  test "does not purge blobs shared by posts on replacement or destruction" do
    image = create_album_image(@project)
    post = @project.posts.create!(author: @project.creator, title: "Title", body: "Body")
    original = image.image.blob
    post.images.attach(original)
    image.update!(image: { io: StringIO.new(png_bytes), filename: "new.png", content_type: "image/png" })
    assert_equal png_bytes, post.reload.images.first.blob.download

    second = image.image.blob
    post.images.attach(second)
    image.destroy!
    assert_equal [ original.id, second.id ], post.reload.images.map(&:blob_id)
    assert_equal png_bytes, post.images.last.blob.download
  end
end
