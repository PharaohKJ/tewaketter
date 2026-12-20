require "singleton"

module ChatNotifications
  class MockClient
    include Singleton

    attr_reader :deliveries
    attr_accessor :stub_error

    def initialize
      reset!
    end

    def reset!
      @deliveries = []
      @stub_error = nil
    end

    def deliver!(webhook_url:, message:, provider: nil)
      raise @stub_error if @stub_error

      @deliveries << {
        provider: provider.to_s,
        webhook_url: webhook_url,
        message: message
      }
      true
    end
  end
end
