ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"

WebMock.disable_net_connect!(allow_localhost: true)

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    setup do
      XApi::MockClient.instance.reset!
      XApi.client = nil
      MessageApi::MockClient.instance.reset!
      MessageApi.client = nil
      ChatNotifications::MockClient.instance.reset!
      ChatNotifications.client = nil
    end

    teardown do
      XApi::MockClient.instance.reset!
      XApi.client = nil
      MessageApi::MockClient.instance.reset!
      MessageApi.client = nil
      ChatNotifications::MockClient.instance.reset!
      ChatNotifications.client = nil
    end
  end
end
