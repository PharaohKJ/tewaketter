module ChatNotifications
  class Error < StandardError; end

  class DeliveryError < Error
    attr_reader :status

    def initialize(message = nil, status: nil)
      super(message)
      @status = status
    end
  end

  class RetryableDeliveryError < DeliveryError; end

  Message = Data.define(:event, :title, :body, :color, :fields, :timestamp)

  class << self
    def mock_mode?
      return false if Rails.env.production?

      Rails.env.test? || ENV["CHAT_NOTIFICATIONS_MOCK_ENABLED"] == "true"
    end

    def client=(custom_client)
      @client = custom_client
    end

    def client_for(provider)
      return @client if defined?(@client) && @client
      return MockClient.instance if mock_mode?

      case provider.to_s
      when "discord"
        DiscordClient.new
      when "slack"
        SlackClient.new
      else
        raise Error, "Unsupported chat notification provider: #{provider}"
      end
    end
  end
end
