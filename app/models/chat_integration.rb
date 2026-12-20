require "uri"

class ChatIntegration < ApplicationRecord
  MAX_WEBHOOK_URL_LENGTH = 500
  MAX_ERROR_MESSAGE_LENGTH = 500

  DISCORD_HOSTS = %w[discord.com discordapp.com ptb.discord.com canary.discord.com].freeze
  DISCORD_PATH_PATTERN = /\A\/api\/webhooks\/\d+\/[A-Za-z0-9._-]+\z/
  DISCORD_QUERY_PATTERN = /\Athread_id=\d+\z/

  SLACK_HOSTS = %w[hooks.slack.com hooks.slack-gov.com].freeze
  SLACK_PATH_PATTERN = /\A\/services\/[A-Za-z0-9]+\/[A-Za-z0-9]+\/[A-Za-z0-9]+\z/

  EVENT_COLUMNS = {
    "post_created" => :notify_on_post_created,
    "post_scheduled" => :notify_on_post_scheduled,
    "post_published" => :notify_on_post_published,
    "post_failed" => :notify_on_post_failed,
    "review_ng" => :notify_on_review_ng,
    "review_expired" => :notify_on_review_expired
  }.freeze

  belongs_to :project

  enum :provider, { discord: 0, slack: 1 }, validate: true

  encrypts :webhook_url

  normalizes :webhook_url, with: ->(url) { url.to_s.strip.presence }

  validates :provider, presence: true, uniqueness: { scope: :project_id }
  validates :webhook_url, presence: true, length: { maximum: MAX_WEBHOOK_URL_LENGTH }
  validate :webhook_url_matches_provider

  scope :active, -> { where(enabled: true) }

  def self.valid_webhook_url?(provider, url)
    return false if url.blank? || url.to_s.length > MAX_WEBHOOK_URL_LENGTH

    uri = URI.parse(url.to_s.strip)
    return false unless uri.is_a?(URI::HTTPS)
    return false if uri.userinfo.present? || uri.fragment.present?
    return false unless uri.port == 443

    case provider.to_s
    when "discord"
      DISCORD_HOSTS.include?(uri.host&.downcase) &&
        DISCORD_PATH_PATTERN.match?(uri.path.to_s) &&
        (uri.query.blank? || DISCORD_QUERY_PATTERN.match?(uri.query.to_s))
    when "slack"
      SLACK_HOSTS.include?(uri.host&.downcase) &&
        SLACK_PATH_PATTERN.match?(uri.path.to_s) &&
        uri.query.blank?
    else
      false
    end
  rescue URI::InvalidURIError
    false
  end

  def subscribes_to?(event)
    return false unless enabled?

    column = EVENT_COLUMNS[event.to_s]
    return false unless column

    public_send(column) == true
  end

  def masked_webhook_url
    return nil if webhook_url.blank?

    uri = URI.parse(webhook_url)
    segments = uri.path.to_s.split("/")
    if discord? && segments.size >= 5
      token = segments[4]
      masked_token = token.length > 4 ? "••••••••#{token[-4..]}" : "••••••••"
      "#{uri.scheme}://#{uri.host}/api/webhooks/#{segments[3]}/#{masked_token}"
    elsif slack? && segments.size >= 5
      token = segments[4]
      masked_token = token.length > 4 ? "••••••••#{token[-4..]}" : "••••••••"
      "#{uri.scheme}://#{uri.host}/services/#{segments[2]}/#{segments[3]}/#{masked_token}"
    else
      "#{uri.scheme}://#{uri.host}/••••••••"
    end
  rescue URI::InvalidURIError
    "••••••••"
  end

  def record_delivery_success!(tested: false)
    now = Time.current
    attrs = { last_error_message: nil, updated_at: now }
    attrs[:last_tested_at] = now if tested
    attrs[:last_notified_at] = now unless tested
    update_columns(attrs)
  end

  def record_delivery_failure!(message, tested: false)
    now = Time.current
    attrs = {
      last_error_message: message.to_s.truncate(MAX_ERROR_MESSAGE_LENGTH),
      updated_at: now
    }
    attrs[:last_tested_at] = now if tested
    update_columns(attrs)
  end

  private

  def webhook_url_matches_provider
    return if webhook_url.blank? || provider.blank?
    return if self.class.valid_webhook_url?(provider, webhook_url)

    errors.add(:webhook_url, :"invalid_#{provider}_webhook")
  end
end
