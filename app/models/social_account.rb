class SocialAccount < ApplicationRecord
  TOKEN_REFRESH_MARGIN = 5.minutes

  belongs_to :connected_by, class_name: "User", optional: true
  has_many :projects, dependent: :nullify

  enum :provider, { x: 0 }, default: :x, validate: true

  encrypts :access_token, :refresh_token

  validates :external_uid, presence: true, uniqueness: { scope: :provider }
  validates :username, :access_token, presence: true
  normalizes :username, with: ->(username) { username.to_s.strip.delete_prefix("@").downcase }

  def token_expiring_soon?
    token_expires_at.present? && token_expires_at <= TOKEN_REFRESH_MARGIN.from_now
  end

  def fresh_access_token!(force_refresh: false, failed_access_token: nil, client: XApi.client)
    with_lock do
      return access_token if force_refresh && failed_access_token.present? && access_token != failed_access_token
      return access_token unless force_refresh || token_expiring_soon?

      if refresh_token.blank?
        if force_refresh || (token_expires_at.present? && token_expires_at <= Time.current)
          raise XApi::UnauthorizedError, "Refresh token is unavailable; reconnect the X account"
        end

        return access_token
      end

      refreshed = client.refresh_access_token(refresh_token: refresh_token)
      attributes = { access_token: refreshed.access_token }
      attributes[:refresh_token] = refreshed.refresh_token if refreshed.refresh_token.present?
      attributes[:token_expires_at] = refreshed.expires_in.to_i.seconds.from_now if refreshed.expires_in.to_i.positive?
      update!(attributes)
      access_token
    end
  end

  def status_url(tweet_id)
    "https://x.com/#{username}/status/#{tweet_id}"
  end
end
