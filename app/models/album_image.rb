class AlbumImage < ApplicationRecord
  IMAGE_CONTENT_TYPES = %w[image/png image/jpeg image/webp image/gif].freeze
  MAX_IMAGE_BYTE_SIZE = 5.megabytes

  belongs_to :project
  has_one_attached :image do |attachable|
    attachable.variant :thumb, resize_to_limit: [ 160, 160 ]
  end

  validates :title, presence: true, length: { maximum: 100 }
  validate :image_format_and_size

  before_save :reset_thumbnail, if: -> { attachment_changes["image"].present? }
  after_create_commit :publish_created
  after_update_commit :publish_updated
  after_destroy_commit :publish_destroyed

  def broadcast_thumbnail
    broadcast_replace_to project, :album, target: ActionView::RecordIdentifier.dom_id(self, :thumbnail),
      partial: "album_images/thumbnail", locals: { album_image: self }
  end

  private

  def image_format_and_size
    unless image.attached?
      errors.add(:image, :blank)
      return
    end

    blob = image.blob
    errors.add(:image, I18n.t("posts.images.too_large")) if blob.byte_size > MAX_IMAGE_BYTE_SIZE
    return if blob.byte_size > MAX_IMAGE_BYTE_SIZE

    actual_type = uploaded_content_type
    unless IMAGE_CONTENT_TYPES.include?(blob.content_type) && actual_type == blob.content_type
      errors.add(:image, I18n.t("posts.images.invalid_type"))
    end
  end

  def uploaded_content_type
    change = attachment_changes["image"]
    attachable = change.attachable if change.respond_to?(:attachable)
    io = if attachable.is_a?(Hash)
      attachable[:io]
    elsif attachable.respond_to?(:tempfile)
      attachable.tempfile
    elsif attachable.respond_to?(:read) && attachable.respond_to?(:rewind)
      attachable
    end
    return image.blob.open { |file| Marcel::MimeType.for(file) } unless io

    position = io.pos
    io.rewind
    Marcel::MimeType.for(io)
  ensure
    io.seek(position) if io && position
  end

  def reset_thumbnail
    self.thumbnail_status = "pending"
    self.thumbnail_generation = SecureRandom.uuid
  end

  def publish_created
    broadcast_append_to project, :album, target: "album_image_picker_list",
      partial: "posts/album_image_picker_item", locals: { album_image: self }
    broadcast_append_to project, :album, target: "album_image_management_list",
      partial: "album_images/item", locals: { album_image: self }
  ensure
    AlbumImageThumbnailJob.perform_later(id, thumbnail_generation)
  end

  def publish_updated
    generation_changed = saved_change_to_thumbnail_generation?
    broadcast_thumbnail if generation_changed || saved_change_to_title?
  ensure
    AlbumImageThumbnailJob.perform_later(id, thumbnail_generation) if generation_changed
  end

  def publish_destroyed
    broadcast_remove_to project, :album, target: ActionView::RecordIdentifier.dom_id(self, :picker)
    broadcast_remove_to project, :album, target: ActionView::RecordIdentifier.dom_id(self, :management)
  end
end
