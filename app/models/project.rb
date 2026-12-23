class Project < ApplicationRecord
  IMAGE_CONTENT_TYPES = %w[image/png image/jpeg image/webp image/gif].freeze
  MAX_IMAGE_BYTE_SIZE = 10.megabytes
  CARD_IMAGE_SIZE = [ 640, 360 ].freeze
  THUMB_IMAGE_SIZE = [ 160, 160 ].freeze
  MAX_DESCRIPTION_LENGTH = 2000
  MAX_VENUE_LENGTH = 500
  MAX_ORGANIZER_LENGTH = 200
  MAX_AUDIENCE_LENGTH = 500
  MAX_RELATED_URLS_COUNT = 20

  belongs_to :creator, class_name: "User", inverse_of: :created_projects
  belongs_to :social_account, optional: true

  has_one_attached :image do |attachable|
    attachable.variant :card, resize_to_fill: CARD_IMAGE_SIZE
    attachable.variant :thumb, resize_to_fill: THUMB_IMAGE_SIZE
  end

  has_many :memberships, dependent: :destroy
  has_many :members, through: :memberships, source: :user
  has_many :invitations, dependent: :destroy
  has_many :posts, dependent: :destroy
  has_many :album_images, dependent: :destroy
  has_many :tags, dependent: :destroy
  has_many :related_urls, -> { order(:position, :id) }, class_name: "ProjectRelatedUrl", dependent: :destroy, inverse_of: :project
  has_many :chat_integrations, dependent: :destroy
  has_one :discord_integration, -> { where(provider: :discord) }, class_name: "ChatIntegration", inverse_of: :project
  has_one :slack_integration, -> { where(provider: :slack) }, class_name: "ChatIntegration", inverse_of: :project

  attr_accessor :remove_image

  accepts_nested_attributes_for :related_urls,
                                allow_destroy: true,
                                reject_if: ->(attrs) { attrs["id"].blank? && attrs["label"].blank? && attrs["url"].blank? }

  validates :name, presence: true, length: { maximum: 100 }
  validates :description, length: { maximum: MAX_DESCRIPTION_LENGTH }, allow_blank: true
  validates :hashtags, length: { maximum: 200 }, allow_blank: true
  validates :venue, length: { maximum: MAX_VENUE_LENGTH }, allow_blank: true
  validates :organizer, length: { maximum: MAX_ORGANIZER_LENGTH }, allow_blank: true
  validates :audience, length: { maximum: MAX_AUDIENCE_LENGTH }, allow_blank: true
  validate :related_urls_count_within_limit
  validate :ends_at_not_before_starts_at
  validate :image_format_and_size

  scope :active, -> { where(archived_at: nil) }

  before_validation :assign_related_url_positions
  before_save :record_image_purge_request
  after_create :add_creator_as_admin
  after_save :purge_image_if_requested

  def archived? = archived_at.present?
  def admin?(user) = memberships.admin.exists?(user:)
  def member?(user) = memberships.exists?(user:)

  def displayable_image?
    image.attached? && image.blob&.persisted? && image.variable? && errors[:image].blank?
  end

  def hashtag_list
    hashtags.to_s.split(/[,\s]+/).map { |tag| tag.start_with?("#") ? tag : "##{tag}" }.reject { |tag| tag == "#" }.uniq
  end

  def assistant_summary
    description.to_s.strip.presence
  end

  def event_details_present?
    starts_at.present? || ends_at.present? || venue.present? || organizer.present? || audience.present?
  end

  def primary_related_url
    related_urls.first&.url
  end

  private

  def assign_related_url_positions
    related_urls.reject(&:marked_for_destruction?).each_with_index do |item, index|
      item.position = index
    end
  end

  def related_urls_count_within_limit
    active_count = related_urls.reject(&:marked_for_destruction?).size
    return if active_count <= MAX_RELATED_URLS_COUNT

    errors.add(:related_urls, :too_many, count: MAX_RELATED_URLS_COUNT)
  end

  def ends_at_not_before_starts_at
    return if starts_at.blank? || ends_at.blank?
    return if ends_at >= starts_at

    errors.add(:ends_at, :before_starts_at)
  end

  def image_format_and_size
    return unless image.attached?

    blob = image.blob
    if !IMAGE_CONTENT_TYPES.include?(blob.content_type) || !valid_upload_magic_bytes?
      errors.add(:image, :invalid_content_type)
    end

    if blob.byte_size > MAX_IMAGE_BYTE_SIZE
      errors.add(:image, :file_size_too_large)
    end
  end

  def valid_upload_magic_bytes?
    change = attachment_changes["image"]
    return true unless change.respond_to?(:attachable)

    io = extract_upload_io(change.attachable)
    return true unless io

    IMAGE_CONTENT_TYPES.include?(detect_magic_content_type(io))
  end

  def extract_upload_io(attachable)
    case attachable
    when Hash
      attachable[:io]
    when ActionDispatch::Http::UploadedFile
      attachable.tempfile
    else
      if attachable.respond_to?(:tempfile)
        attachable.tempfile
      elsif attachable.respond_to?(:read) && attachable.respond_to?(:rewind)
        attachable
      end
    end
  end

  def detect_magic_content_type(io)
    position = io.pos if io.respond_to?(:pos)
    io.rewind
    Marcel::MimeType.for(io)
  ensure
    if io.respond_to?(:seek) && position
      io.seek(position)
    elsif io.respond_to?(:rewind)
      io.rewind
    end
  end

  def record_image_purge_request
    @purge_image_requested = ActiveModel::Type::Boolean.new.cast(remove_image) &&
      attachment_changes["image"].blank? &&
      image.attached?
  end

  def purge_image_if_requested
    return unless @purge_image_requested

    @purge_image_requested = false
    image.purge
  end

  def add_creator_as_admin
    memberships.create!(user: creator, role: :admin)
  end
end
