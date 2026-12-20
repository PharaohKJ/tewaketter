require "test_helper"

class ChatIntegrationTest < ActiveSupport::TestCase
  VALID_DISCORD_URL = "https://discord.com/api/webhooks/123456789012345678/AbCdEfGhIjKlMnOpQrStUvWxYz123456"

  setup do
    @user = User.create!(x_uid: "x-chat-user", username: "chat_user", name: "Chat User")
    @project = Project.create!(name: "Chat Project", creator: @user)
  end

  test "accepts valid Discord webhook URLs including optional thread_id and encrypts at rest" do
    valid_urls = [
      VALID_DISCORD_URL,
      "https://discordapp.com/api/webhooks/123456/token_abc-123.xyz",
      "https://ptb.discord.com/api/webhooks/987654/token1234",
      "https://canary.discord.com/api/webhooks/987654/token1234?thread_id=555666777"
    ]

    valid_urls.each do |url|
      integration = @project.chat_integrations.new(provider: :discord, webhook_url: url)
      assert integration.valid?, "Expected #{url} to be valid, got errors: #{integration.errors.full_messages}"
    end

    integration = @project.chat_integrations.create!(provider: :discord, webhook_url: VALID_DISCORD_URL)
    raw_value = ActiveRecord::Base.connection.select_value(
      "SELECT webhook_url FROM chat_integrations WHERE id = #{integration.id}"
    )
    assert_not_includes raw_value.to_s, "AbCdEfGhIjKlMnOpQrStUvWxYz123456"
    assert_equal "https://discord.com/api/webhooks/123456789012345678/••••••••3456", integration.masked_webhook_url
  end

  test "rejects invalid or unsafe Discord webhook URLs" do
    invalid_urls = [
      "",
      "http://discord.com/api/webhooks/123/token",
      "https://example.com/api/webhooks/123/token",
      "https://discord.com.evil.example/api/webhooks/123/token",
      "https://127.0.0.1/api/webhooks/123/token",
      "https://discord.com/api/webhooks/not-numeric/token",
      "https://discord.com/api/webhooks/123/",
      "https://discord.com/api/webhooks/123/token?foo=bar",
      "https://user:pass@discord.com/api/webhooks/123/token",
      "https://discord.com:8443/api/webhooks/123/token",
      "https://discord.com/api/webhooks/123/token#frag"
    ]

    invalid_urls.each do |url|
      integration = @project.chat_integrations.new(provider: :discord, webhook_url: url)
      assert_not integration.valid?, "Expected #{url.inspect} to be invalid"
      assert_includes integration.errors.attribute_names, :webhook_url
    end
  end

  test "enforces one Discord integration per project while allowing separate webhooks per project" do
    other_project = Project.create!(name: "Other Project", creator: @user)
    @project.chat_integrations.create!(provider: :discord, webhook_url: VALID_DISCORD_URL)

    duplicate = @project.chat_integrations.new(provider: :discord, webhook_url: VALID_DISCORD_URL)
    assert_not duplicate.valid?

    other_integration = other_project.chat_integrations.create!(
      provider: :discord,
      webhook_url: "https://discord.com/api/webhooks/999999999999999999/OtherProjectToken9999"
    )
    assert other_integration.persisted?
  end

  test "subscribes_to? respects enabled flag and event toggles" do
    integration = @project.chat_integrations.create!(
      provider: :discord,
      webhook_url: VALID_DISCORD_URL,
      enabled: true,
      notify_on_post_created: true,
      notify_on_review_ng: false
    )

    assert integration.subscribes_to?("post_created")
    assert_not integration.subscribes_to?("review_ng")
    assert_not integration.subscribes_to?("unknown_event")

    integration.update!(enabled: false)
    assert_not integration.subscribes_to?("post_created")
  end
end
