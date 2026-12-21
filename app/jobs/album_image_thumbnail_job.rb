class AlbumImageThumbnailJob < ApplicationJob
  queue_as :ai

  def perform(album_image_id, generation)
    album_image = AlbumImage.find_by(id: album_image_id, thumbnail_generation: generation)
    return unless album_image

    begin
      album_image.image_attachment.variant(:thumb).processed
      status = "ready"
    rescue StandardError => error
      Rails.logger.warn("Album image thumbnail failed (#{album_image_id}): #{error.class}: #{error.message}")
      status = "failed"
    end

    changed = AlbumImage.where(id: album_image_id, thumbnail_generation: generation).update_all(thumbnail_status: status, updated_at: Time.current)
    album_image.reload.broadcast_thumbnail if changed == 1
  rescue ActiveRecord::RecordNotFound
    nil
  end
end
