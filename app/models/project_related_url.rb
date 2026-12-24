require "uri"

class ProjectRelatedUrl < ApplicationRecord
  MAX_LABEL_LENGTH = 100
  MAX_URL_LENGTH = 2000

  belongs_to :project, inverse_of: :related_urls

  normalizes :label, with: ->(value) { value.to_s.strip }
  normalizes :url, with: ->(value) { value.to_s.strip }

  validates :label, presence: true, length: { maximum: MAX_LABEL_LENGTH }
  validates :url, presence: true, length: { maximum: MAX_URL_LENGTH }
  validate :url_format

  private

  def url_format
    return if url.blank?

    uri = URI.parse(url)
    valid = (uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)) && uri.host.present?
    errors.add(:url, :invalid_url) unless valid
  rescue URI::InvalidURIError
    errors.add(:url, :invalid_url)
  end
end
