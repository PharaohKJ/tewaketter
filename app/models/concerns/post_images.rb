module PostImages
  extend ActiveSupport::Concern

  IMAGE_CONTENT_TYPES = %w[image/png image/jpeg image/webp image/gif].freeze
  MAX_IMAGE_BYTE_SIZE = 5.megabytes
  MAX_IMAGES = 4

  included do
    has_many_attached :images
    validate :images_format_and_size
  end

  private

  def images_format_and_size
    blobs = images.blobs
    errors.add(:images, I18n.t("posts.images.too_many")) if blobs.size > MAX_IMAGES
    errors.add(:images, I18n.t("posts.images.too_large")) if blobs.any? { |blob| blob.byte_size > MAX_IMAGE_BYTE_SIZE }

    invalid_type = blobs.any? { |blob| !IMAGE_CONTENT_TYPES.include?(blob.content_type) }
    change = attachment_changes["images"]
    if change.respond_to?(:attachables)
      invalid_type ||= change.attachables.any? { |attachable| invalid_image_upload?(attachable) }
    end
    errors.add(:images, I18n.t("posts.images.invalid_type")) if invalid_type
  end

  def invalid_image_upload?(attachable)
    io = if attachable.is_a?(Hash)
      attachable[:io]
    elsif attachable.respond_to?(:tempfile)
      attachable.tempfile
    elsif attachable.respond_to?(:read) && attachable.respond_to?(:rewind)
      attachable
    end
    return false unless io

    position = io.pos
    io.rewind
    !IMAGE_CONTENT_TYPES.include?(Marcel::MimeType.for(io))
  ensure
    io.seek(position) if io && position
  end
end
