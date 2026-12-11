require "base64"
require "json"
require "net/http"
require "uri"

module XApi
  class Client
    include ImageArguments
    API_BASE_URL = "https://api.x.com"
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 15

    def initialize(client_id: XApi.client_id, client_secret: XApi.client_secret, base_url: API_BASE_URL)
      @client_id = client_id
      @client_secret = client_secret
      @base_url = base_url
    end

    def create_post(access_token:, text:, media_ids: nil)
      raise UnauthorizedError, "Access token is missing" if access_token.blank?
      validate_media_ids!(media_ids)

      uri = URI.join(@base_url, "/2/tweets")
      request = Net::HTTP::Post.new(uri)
      request["Authorization"] = "Bearer #{access_token}"
      request["Content-Type"] = "application/json"
      request["Accept"] = "application/json"
      body = { text: text }
      body[:media] = { media_ids: media_ids } if media_ids.present?
      request.body = JSON.generate(body)

      response = perform_request(uri, request)
      handle_create_post_response(response)
    end

    def upload_image(access_token:, media:)
      raise UnauthorizedError, "Access token is missing" if access_token.blank?
      validate_image!(media)

      uri = URI.join(@base_url, "/2/media/upload")
      request = Net::HTTP::Post.new(uri)
      request["Authorization"] = "Bearer #{access_token}"
      request["Content-Type"] = "application/json"
      request["Accept"] = "application/json"
      request.body = JSON.generate(media: Base64.strict_encode64(media), media_category: "tweet_image")

      response = perform_request(uri, request)
      status = response.code.to_i
      payload = parse_json(response.body)
      raise InvalidRequestError.new(extract_error_message(payload, "Invalid image"), status: status) if status == 413
      handle_api_error(response, payload, "Invalid image") unless [ 200, 201 ].include?(status)

      data = payload["data"]
      id = data["id"] if data.is_a?(Hash)
      unless id.is_a?(String) && id.present?
        raise ServerError.new("X API returned an unexpected response without media ID", status: status)
      end

      processing = data["processing_info"]
      if processing && (!processing.is_a?(Hash) || processing["state"] != "succeeded")
        raise ServerError.new("X API image processing has not succeeded", status: status)
      end
      id
    end

    def refresh_access_token(refresh_token:)
      raise UnauthorizedError, "Refresh token is missing" if refresh_token.blank?
      raise UnauthorizedError, "X OAuth client credentials are not configured" if @client_id.blank? || @client_secret.blank?

      uri = URI.join(@base_url, "/2/oauth2/token")
      request = Net::HTTP::Post.new(uri)
      request["Authorization"] = "Basic #{Base64.strict_encode64("#{@client_id}:#{@client_secret}")}"
      request["Content-Type"] = "application/x-www-form-urlencoded"
      request["Accept"] = "application/json"
      request.body = URI.encode_www_form(
        grant_type: "refresh_token",
        refresh_token: refresh_token
      )

      response = perform_request(uri, request)
      handle_refresh_token_response(response)
    end

    private

    def perform_request(uri, request)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      http.request(request)
    rescue Net::OpenTimeout, Net::ReadTimeout, Timeout::Error => error
      raise ServerError.new("X API request timed out: #{error.message}")
    rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError => error
      raise ServerError.new("X API connection error: #{error.message}")
    end

    def handle_create_post_response(response)
      status = response.code.to_i
      payload = parse_json(response.body)

      case status
      when 200, 201
        tweet_id = payload.dig("data", "id").presence
        raise ServerError.new("X API returned an unexpected response without post ID", status: status) unless tweet_id

        TweetResult.new(id: tweet_id.to_s, text: payload.dig("data", "text").to_s)
      else
        handle_api_error(response, payload, "Invalid post content", check_duplicate: true)
      end
    end

    def handle_api_error(response, payload, invalid_message, check_duplicate: false)
      status = response.code.to_i
      case status
      when 401
        raise UnauthorizedError.new(extract_error_message(payload, "Unauthorized"), status: status)
      when 403
        message = extract_error_message(payload, "Forbidden")
        code = check_duplicate && duplicate_error?(message) ? "duplicate" : "forbidden"
        raise ForbiddenError.new(message, code: code, status: status)
      when 400, 422
        raise InvalidRequestError.new(extract_error_message(payload, invalid_message), status: status)
      when 429
        raise RateLimitError.new(
          extract_error_message(payload, "Rate limit exceeded"),
          status: status,
          reset_at: parse_reset_at(response["x-rate-limit-reset"])
        )
      else
        raise ServerError.new(extract_error_message(payload, "X API returned HTTP #{status}"), status: status)
      end
    end

    def handle_refresh_token_response(response)
      status = response.code.to_i
      payload = parse_json(response.body)

      case status
      when 200
        access_token = payload["access_token"].presence
        raise ServerError.new("X OAuth token refresh response did not include access_token", status: status) unless access_token

        TokenResult.new(
          access_token: access_token,
          refresh_token: payload["refresh_token"].presence,
          expires_in: payload["expires_in"]&.to_i,
          scope: payload["scope"]
        )
      when 400, 401
        raise UnauthorizedError.new(extract_error_message(payload, "Token refresh rejected"), status: status)
      else
        raise ServerError.new(extract_error_message(payload, "X OAuth token refresh failed with HTTP #{status}"), status: status)
      end
    end

    def parse_json(body)
      return {} if body.blank?

      parsed = JSON.parse(body)
      parsed.is_a?(Hash) ? parsed : {}
    rescue JSON::ParserError
      {}
    end

    def extract_error_message(payload, fallback)
      details = []
      details << payload["detail"] if payload["detail"].is_a?(String)
      details << payload["error_description"] if payload["error_description"].is_a?(String)
      details << payload["title"] if payload["title"].is_a?(String)
      details << payload["error"] if payload["error"].is_a?(String)
      if payload["errors"].is_a?(Array)
        payload["errors"].each do |entry|
          next unless entry.is_a?(Hash)

          details << entry["message"] if entry["message"].is_a?(String)
          details << entry["detail"] if entry["detail"].is_a?(String)
        end
      end

      details.map(&:strip).reject(&:blank?).uniq.first.presence || fallback
    end

    def duplicate_error?(message)
      message.to_s.downcase.include?("duplicate")
    end

    def parse_reset_at(header_value)
      return nil if header_value.blank?

      epoch = Integer(header_value, 10)
      Time.zone ? Time.zone.at(epoch) : Time.at(epoch).utc
    rescue ArgumentError
      nil
    end
  end
end
