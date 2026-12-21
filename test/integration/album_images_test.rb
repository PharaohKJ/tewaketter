require "test_helper"
require_relative "../support/album_image_test_helper"

class AlbumImagesTest < ActionDispatch::IntegrationTest
  include AlbumImageTestHelper
  include ActionCable::TestHelper

  setup do
    @user = User.create!(x_uid: "mock:album_mgmt", username: "album_mgmt", name: "Album")
    @project = Project.create!(name: "Album", creator: @user)
    post session_path, params: { username: @user.username }
  end

  test "members can upload, edit and delete images" do
    get project_album_images_path(@project)
    assert_response :success
    assert_select "turbo-cable-stream-source[signed-stream-name]"
    assert_select "form[enctype='multipart/form-data'] input[type=file]"

    assert_difference("AlbumImage.count", 1) do
      post project_album_images_path(@project), params: { album_image: { title: "First", image: album_upload } }
    end
    assert_redirected_to project_album_images_path(@project)
    image = @project.album_images.last

    get project_album_images_path(@project)
    assert_select "#thumbnail_album_image_#{image.id}[data-blob-id='#{image.image.blob.id}']"
    get edit_project_album_image_path(@project, image)
    assert_response :success
    assert_select "form[enctype='multipart/form-data'] input[type=file]"

    patch project_album_image_path(@project, image), params: { album_image: { title: "Renamed", image: album_upload } }
    assert_response :redirect
    assert_equal "Renamed", image.reload.title
    assert_difference("AlbumImage.count", -1) { delete project_album_image_path(@project, image) }
    assert_response :see_other
  end

  test "rejects bad uploads and preserves an existing image on an invalid update" do
    assert_no_difference("AlbumImage.count") do
      post project_album_images_path(@project), params: { album_image: { title: "Bad", image: album_upload("bad data") } }
    end
    assert_response :unprocessable_entity

    image = create_album_image(@project)
    blob_id = image.image.blob.id
    patch project_album_image_path(@project, image), params: { album_image: { title: "Changed", image: album_upload("bad data") } }
    assert_response :unprocessable_entity
    assert_equal "Image", image.reload.title
    assert_equal blob_id, image.image.blob.id
  end

  test "nonmembers cannot access or change the album" do
    image = create_album_image(@project)
    outsider = User.create!(x_uid: "mock:album_outsider", username: "album_outsider", name: "Outsider")
    post session_path, params: { username: outsider.username }

    get project_album_images_path(@project)
    assert_redirected_to projects_path
    assert_no_difference("AlbumImage.count") do
      post project_album_images_path(@project), params: { album_image: { title: "Bad", image: album_upload } }
    end
    assert_redirected_to projects_path
    get edit_project_album_image_path(@project, image)
    assert_redirected_to projects_path
    patch project_album_image_path(@project, image), params: { album_image: { title: "Bad" } }
    assert_redirected_to projects_path
    delete project_album_image_path(@project, image)
    assert_redirected_to projects_path
    assert_equal "Image", image.reload.title
  end

  test "cannot edit images through a different project" do
    other = Project.create!(name: "Other", creator: @user)
    image = create_album_image(other)
    patch project_album_image_path(@project, image), params: { album_image: { title: "Bad" } }
    assert_response :not_found
    assert_equal "Image", image.reload.title
  end

  test "broadcasts picker and management additions and only replaces the thumbnail on update" do
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @project, :album ])
    image = nil
    messages = capture_broadcasts(stream) { image = create_album_image(@project) }
    assert_equal 2, messages.size
    assert_includes messages.join, 'target="album_image_picker_list"'
    assert_includes messages.join, 'target="album_image_management_list"'
    assert_includes messages.join, "#{image.id}:#{image.image.blob.id}"

    previous_blob_id = image.image.blob.id
    messages = capture_broadcasts(stream) do
      image.update!(title: "Changed", image: { io: StringIO.new(png_bytes), filename: "new.png", content_type: "image/png" })
    end
    image.reload
    assert_not_equal previous_blob_id, image.image.blob.id
    assert_equal 1, messages.size
    assert_includes messages.first, "target=\"thumbnail_album_image_#{image.id}\""
    assert_includes messages.first, "data-blob-id=\"#{image.image.blob.id}\""
    assert_not_includes messages.first, "type=\"checkbox\""

    messages = capture_broadcasts(stream) { image.destroy! }
    assert_equal 2, messages.size
    assert_includes messages.join, "target=\"picker_album_image_#{image.id}\""
    assert_includes messages.join, "target=\"management_album_image_#{image.id}\""
  end
end
