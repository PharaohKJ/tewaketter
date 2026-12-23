require "uri"

class ProjectEvent < ApplicationRecord
  MAX_NAME_LENGTH = 200
  MAX_DESCRIPTION_LENGTH = 2000
  MAX_VENUE_LENGTH = 500
  MAX_ORGANIZER_LENGTH = 200
  MAX_AUDIENCE_LENGTH = 500
  MAX_URL_LENGTH = 2000
  MAX_HASHTAGS_LENGTH = 200

  belongs_to :project, inverse_of: :events

  normalizes :name, :venue, :organizer, :audience, :url, with: ->(value) { value.to_s.strip }

  validates :name, presence: true, length: { maximum: MAX_NAME_LENGTH }
  validates :description, length: { maximum: MAX_DESCRIPTION_LENGTH }, allow_blank: true
  validates :venue, length: { maximum: MAX_VENUE_LENGTH }, allow_blank: true
  validates :organizer, length: { maximum: MAX_ORGANIZER_LENGTH }, allow_blank: true
  validates :audience, length: { maximum: MAX_AUDIENCE_LENGTH }, allow_blank: true
  validates :url, length: { maximum: MAX_URL_LENGTH }, allow_blank: true
  validates :hashtags, length: { maximum: MAX_HASHTAGS_LENGTH }, allow_blank: true
  validate :url_format
  validate :ends_at_not_before_starts_at

  scope :ordered, -> { order(Arel.sql("starts_at IS NULL ASC"), :starts_at, :id) }

  def hashtag_list
    hashtags.to_s.split(/[,\s]+/).map { |tag| tag.start_with?("#") ? tag : "##{tag}" }.reject { |tag| tag == "#" }.uniq
  end

  private

  def ends_at_not_before_starts_at
    return if starts_at.blank? || ends_at.blank?
    return if ends_at >= starts_at

    errors.add(:ends_at, :before_starts_at)
  end

  def url_format
    return if url.blank?

    uri = URI.parse(url)
    valid = (uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)) && uri.host.present?
    errors.add(:url, :invalid_url) unless valid
  rescue URI::InvalidURIError
    errors.add(:url, :invalid_url)
  end
end
