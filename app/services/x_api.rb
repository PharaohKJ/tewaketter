module XApi
  TweetResult = Data.define(:id, :text)
  TokenResult = Data.define(:access_token, :refresh_token, :expires_in, :scope)

  class Error < StandardError
    attr_reader :code, :status, :reset_at

    def initialize(message = nil, code: "unknown", status: nil, reset_at: nil)
      super(message)
      @code = code
      @status = status
      @reset_at = reset_at
    end
  end

  class UnauthorizedError < Error
    def initialize(message = "Unauthorized", status: 401)
      super(message, code: "unauthorized", status: status)
    end
  end

  class ForbiddenError < Error
    def initialize(message = "Forbidden", code: "forbidden", status: 403)
      super(message, code: code, status: status)
    end
  end

  class InvalidRequestError < Error
    def initialize(message = "Invalid request", status: 400)
      super(message, code: "invalid", status: status)
    end
  end

  class RateLimitError < Error
    def initialize(message = "Rate limit exceeded", status: 429, reset_at: nil)
      super(message, code: "rate_limited", status: status, reset_at: reset_at)
    end
  end

  class ServerError < Error
    def initialize(message = "X API request failed", status: nil)
      super(message, code: "unknown", status: status)
    end
  end

  class << self
    def mock_mode?
      return false if Rails.env.production?

      Rails.env.test? || ENV["X_API_MOCK_ENABLED"] == "true"
    end

    def client
      return @client if defined?(@client) && @client

      mock_mode? ? MockClient.instance : Client.new
    end

    def client=(custom_client)
      @client = custom_client
    end

    def client_id
      ENV["X_CLIENT_ID"].presence || Rails.application.credentials.dig(:x, :client_id).presence
    end

    def client_secret
      ENV["X_CLIENT_SECRET"].presence || Rails.application.credentials.dig(:x, :client_secret).presence
    end
  end
end
