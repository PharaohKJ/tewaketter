require "test_helper"

module ChatNotifications
  class DiscordClientTest < ActiveSupport::TestCase
    WEBHOOK_URL = "https://discord.com/api/webhooks/123456789012345678/SecretTokenValue9876"

    setup do
      @client = ChatNotifications::DiscordClient.new
      @message = ChatNotifications::Message.new(
        event: "post_published",
        title: "[Campaign] X に投稿されました",
        body: "タイトル: Launch\n\nHello X!",
        color: 0x16A34A,
        fields: [
          { name: "プロジェクト", value: "Campaign", inline: true },
          { name: "操作ユーザー", value: "Alice (@alice)", inline: true }
        ],
        timestamp: Time.utc(2026, 12, 20, 12, 0, 0)
      )
    end

    test "delivers JSON embed payload to Discord webhook on 204 No Content" do
      request_stub = stub_request(:post, WEBHOOK_URL)
        .with(
          headers: { "Content-Type" => "application/json", "User-Agent" => "tewaketter" }
        ) do |req|
          payload = JSON.parse(req.body)
          embed = payload.fetch("embeds").first
          payload["username"] == "tewaketter" &&
            embed["title"] == "[Campaign] X に投稿されました" &&
            embed["description"] == "タイトル: Launch\n\nHello X!" &&
            embed["color"] == 0x16A34A &&
            embed["fields"].size == 2
        end
        .to_return(status: 204, body: "")

      assert @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      assert_requested request_stub
    end

    test "raises retryable error on 429, 500, and network timeout" do
      stub_request(:post, WEBHOOK_URL).to_return(status: 429, body: { message: "rate limited" }.to_json)
      assert_raises(ChatNotifications::RetryableDeliveryError) do
        @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      end

      stub_request(:post, WEBHOOK_URL).to_return(status: 503, body: "Service Unavailable")
      assert_raises(ChatNotifications::RetryableDeliveryError) do
        @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      end

      stub_request(:post, WEBHOOK_URL).to_timeout
      assert_raises(ChatNotifications::RetryableDeliveryError) do
        @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      end
    end

    test "raises non-retryable error on 404 or invalid URL without hitting non-Discord hosts" do
      stub_request(:post, WEBHOOK_URL).to_return(status: 404, body: { message: "Unknown Webhook" }.to_json)
      error = assert_raises(ChatNotifications::DeliveryError) do
        @client.deliver!(webhook_url: WEBHOOK_URL, message: @message)
      end
      assert_not_instance_of ChatNotifications::RetryableDeliveryError, error
      assert_includes error.message, "Unknown Webhook"

      assert_raises(ChatNotifications::DeliveryError) do
        @client.deliver!(webhook_url: "https://example.com/hook", message: @message)
      end
    end
  end
end
