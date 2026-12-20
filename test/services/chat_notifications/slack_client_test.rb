require "test_helper"

module ChatNotifications
  class SlackClientTest < ActiveSupport::TestCase
    WEBHOOK_URL = [ "https://hooks.slack.com", "services", "T123", "B456", "DummyToken9876" ].join("/")

    setup do
      @client = ChatNotifications::SlackClient.new
      @message = ChatNotifications::Message.new(
        event: "post_published",
        title: "[Campaign] X に投稿されました",
        body: "タイトル: Launch\n\nHello Slack!",
        color: 0x16A34A,
        fields: [
          { name: "プロジェクト", value: "Campaign", inline: true },
          { name: "操作ユーザー", value: "Alice (@alice)", inline: true }
        ],
        timestamp: Time.utc(2026, 12, 20, 12, 0, 0)
      )
    end

    test "delivers JSON attachment payload to Slack webhook on 200 OK" do
      request_stub = stub_request(:post, WEBHOOK_URL)
        .with(
          headers: { "Content-Type" => "application/json", "User-Agent" => "tewaketter" }
        ) do |req|
          payload = JSON.parse(req.body)
          attachment = payload.fetch("attachments").first
          payload["text"] == "[Campaign] X に投稿されました" &&
            attachment["color"] == "#16A34A" &&
            attachment["title"] == "[Campaign] X に投稿されました" &&
            attachment["text"] == "タイトル: Launch\n\nHello Slack!" &&
            attachment["footer"] == "tewaketter" &&
            attachment["fields"].size == 2
        end
        .to_return(status: 200, body: "ok")

      assert @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      assert_requested request_stub
    end

    test "raises retryable error on 429, 500, and network timeout" do
      stub_request(:post, WEBHOOK_URL).to_return(status: 429, body: "rate_limited")
      assert_raises(ChatNotifications::RetryableDeliveryError) do
        @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      end

      stub_request(:post, WEBHOOK_URL).to_return(status: 500, body: "internal_error")
      assert_raises(ChatNotifications::RetryableDeliveryError) do
        @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      end

      stub_request(:post, WEBHOOK_URL).to_timeout
      assert_raises(ChatNotifications::RetryableDeliveryError) do
        @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      end
    end

    test "raises non-retryable error on 404 or invalid URL without hitting non-Slack hosts" do
      stub_request(:post, WEBHOOK_URL).to_return(status: 404, body: "no_service")
      error = assert_raises(ChatNotifications::DeliveryError) do
        @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      end
      assert_not_instance_of ChatNotifications::RetryableDeliveryError, error
      assert_includes error.message, "no_service"

      assert_raises(ChatNotifications::DeliveryError) do
        @client.deliver!(webhook_url: "https://example.com/services/T1/B2/TOKEN", message: @message)
      end
    end
  end
end
