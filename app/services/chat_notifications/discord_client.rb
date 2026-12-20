require "json"
require "net/http"
require "openssl"
require "uri"

module ChatNotifications
  class DiscordClient
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 10

    NETWORK_ERRORS = [
      SocketError,
      EOFError,
      SystemCallError,
      IOError,
      OpenSSL::SSL::SSLError,
      Net::OpenTimeout,
      Net::ReadTimeout,
      Timeout::Error
    ].freeze

    def deliver!(webhook_url:, message:, provider: "discord")
      unless ChatIntegration.valid_webhook_url?(provider, webhook_url)
        raise DeliveryError.new("Invalid Discord webhook URL")
      end

      uri = URI.parse(webhook_url)
      request = Net::HTTP::Post.new(uri.request_uri)
      request["Content-Type"] = "application/json"
      request["User-Agent"] = "tewaketter"
      request.body = JSON.generate(build_payload(message))

      response = Net::HTTP.start(
        uri.host,
        uri.port,
        use_ssl: true,
        open_timeout: OPEN_TIMEOUT,
        read_timeout: READ_TIMEOUT
      ) do |http|
        http.request(request)
      end

      return true if response.is_a?(Net::HTTPSuccess)

      status = response.code.to_i
      detail = extract_error_detail(response)
      if status == 429 || status >= 500
        raise RetryableDeliveryError.new("Discord webhook returned HTTP #{status}: #{detail}", status: status)
      end

      raise DeliveryError.new("Discord webhook returned HTTP #{status}: #{detail}", status: status)
    rescue *NETWORK_ERRORS => error
      raise RetryableDeliveryError.new("Discord webhook request failed: #{error.message}")
    end

    private

    def build_payload(message)
      embed = {
        title: message.title.to_s.truncate(256),
        description: message.body.to_s.truncate(4000),
        color: message.color,
        timestamp: message.timestamp.utc.iso8601
      }
      if message.fields.any?
        embed[:fields] = message.fields.map do |field|
          {
            name: field[:name].to_s.truncate(256),
            value: field[:value].to_s.truncate(1024),
            inline: field.fetch(:inline, true)
          }
        end
      end

      {
        username: "tewaketter",
        embeds: [ embed ]
      }
    end

    def extract_error_detail(response)
      parsed = JSON.parse(response.body.to_s)
      parsed["message"].presence || response.message.to_s
    rescue JSON::ParserError
      response.body.to_s.strip.truncate(200).presence || response.message.to_s
    end
  end
end
