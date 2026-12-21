require "test_helper"
require_relative "../support/album_image_test_helper"

class AlbumImageThumbnailJobTest < ActiveJob::TestCase
  include AlbumImageTestHelper
  include ActionCable::TestHelper

  setup do
    user = User.create!(x_uid: "mock:album-job", username: "album-job", name: "Album")
    @project = Project.create!(name: "Album", creator: user)
  end

  test "enqueues on creation and replacement but not title changes" do
    assert_enqueued_with(job: AlbumImageThumbnailJob, queue: "ai") do
      @image = create_album_image(@project)
    end
    assert_equal "pending", @image.reload.thumbnail_status
    assert_no_enqueued_jobs(only: AlbumImageThumbnailJob) { @image.update!(title: "Renamed") }
    old_generation = @image.thumbnail_generation
    assert_enqueued_with(job: AlbumImageThumbnailJob, queue: "ai") do
      @image.update!(image: { io: StringIO.new(png_bytes), filename: "new.png", content_type: "image/png" })
    end
    assert_not_equal old_generation, @image.reload.thumbnail_generation
    assert_equal "pending", @image.thumbnail_status
  end

  test "processes the variant and marks it ready" do
    image = create_album_image(@project)
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @project, :album ])
    messages = capture_broadcasts(stream) { AlbumImageThumbnailJob.perform_now(image.id, image.thumbnail_generation) }
    assert_equal "ready", image.reload.thumbnail_status
    assert image.image.variant(:thumb).processed
    assert_equal 1, messages.size
    assert_includes messages.first, "target=\"thumbnail_album_image_#{image.id}\""
    assert_includes messages.first, "data-blob-id=\"#{image.image.blob.id}\""
  end

  test "marks failed processing as failed" do
    image = create_album_image(@project, "\x89PNG\r\n\x1a\n".b + "invalid image data")
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @project, :album ])
    messages = capture_broadcasts(stream) { AlbumImageThumbnailJob.perform_now(image.id, image.thumbnail_generation) }
    assert_equal "failed", image.reload.thumbnail_status
    assert_equal 1, messages.size
    assert_includes messages.first, "target=\"thumbnail_album_image_#{image.id}\""
  end

  test "ignores deleted and superseded images" do
    image = create_album_image(@project)
    old_generation = image.thumbnail_generation
    image.update!(image: { io: StringIO.new(png_bytes), filename: "new.png", content_type: "image/png" })
    AlbumImageThumbnailJob.perform_now(image.id, old_generation)
    assert_equal "pending", image.reload.thumbnail_status
    image.destroy!
    assert_nothing_raised { AlbumImageThumbnailJob.perform_now(image.id, old_generation) }
  end

  test "purges unused album blobs on a running queue while keeping post attachments" do
    image = create_album_image(@project)
    original = image.image.blob
    post = @project.posts.create!(author: @project.creator, title: "Title", body: "Body")
    post.images.attach(original)
    perform_enqueued_jobs(only: ActiveStorage::PurgeJob) do
      image.update!(image: { io: StringIO.new(png_bytes), filename: "new.png", content_type: "image/png" })
    end
    assert ActiveStorage::Blob.exists?(original.id)
    unused = image.reload.image.blob
    assert_enqueued_with(job: ActiveStorage::PurgeJob, queue: "ai") { image.destroy! }
    perform_enqueued_jobs(only: ActiveStorage::PurgeJob)
    assert_not ActiveStorage::Blob.exists?(unused.id)
    assert_equal original.id, post.reload.images.first.blob_id
  end

  test "a job finishing after replacement cannot change the new status" do
    image = create_album_image(@project)
    generation = image.thumbnail_generation
    replace_during_processing = ->(*) {
      replacement = AlbumImage.find(image.id)
      replacement.update!(image: { io: StringIO.new(png_bytes), filename: "new.png", content_type: "image/png" })
    }
    ActiveSupport::Notifications.subscribed(replace_during_processing, "transform.active_storage") do
      AlbumImageThumbnailJob.perform_now(image.id, generation)
    end
    assert_equal "pending", image.reload.thumbnail_status
    assert_not_equal generation, image.thumbnail_generation
  end
end
