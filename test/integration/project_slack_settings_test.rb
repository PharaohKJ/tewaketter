require "test_helper"

class ProjectSlackSettingsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  VALID_SLACK_URL = [ "https://hooks.slack.com", "services", "T123", "B456", "DummyToken1234" ].join("/")
  UPDATED_SLACK_URL = [ "https://hooks.slack.com", "services", "T789", "B012", "UpdatedToken5678" ].join("/")
  VALID_DISCORD_URL = "https://discord.com/api/webhooks/123456789012345678/DiscordSecretToken1234"

  setup do
    @admin = User.create!(x_uid: "mock:slack_admin", username: "slack_admin", name: "Admin")
    @participant = User.create!(x_uid: "mock:slack_member", username: "slack_member", name: "Member")
    @project = Project.create!(name: "Slack Campaign", creator: @admin)
    @project.memberships.create!(user: @participant, role: :participant)
  end

  test "admin can view dedicated Slack settings guide, save, update, test, and disconnect per project" do
    post session_path, params: { username: "slack_admin" }

    # Project page admin menu links to dedicated Slack setting screen
    get project_path(@project, locale: :ja)
    assert_response :success
    assert_select "a[href='#{project_slack_setting_path(@project)}']", text: "Slack連携設定"

    # Dedicated page shows prerequisites and step-by-step setup guide
    get project_slack_setting_path(@project, locale: :ja)
    assert_response :success
    assert_select "h1", text: "Slack 連携設定"
    assert_select "[data-chat-integration-status]", text: /未連携/
    assert_select "[data-chat-setup-guide]" do
      assert_select "h3", text: "事前に必要なもの"
      assert_select "li", text: /アプリ作成・インストール権限/
      assert_select "li", text: /https:\/\/hooks\.slack\.com\/services\//
      assert_select "h3", text: "Webhook URL の取得・設定手順"
      assert_select "ol li", count: 6
    end

    # Invalid URL is rejected with 422
    patch project_slack_setting_path(@project, locale: :ja), params: {
      chat_integration: { webhook_url: "https://example.com/not-slack", enabled: "1" }
    }
    assert_response :unprocessable_entity
    assert_nil @project.reload.slack_integration

    # Valid URL saves encrypted integration and masks token in UI
    patch project_slack_setting_path(@project, locale: :ja), params: {
      chat_integration: {
        webhook_url: VALID_SLACK_URL,
        enabled: "1",
        notify_on_post_created: "1",
        notify_on_post_scheduled: "1",
        notify_on_post_published: "1",
        notify_on_post_failed: "1",
        notify_on_review_ng: "1",
        notify_on_review_expired: "0"
      }
    }
    assert_redirected_to project_slack_setting_path(@project)
    follow_redirect!
    assert_select "[data-chat-integration-status]", text: /連携中（有効）/
    assert_select "code", text: "https://hooks.slack.com/services/T123/B456/••••••••1234"
    assert_no_match(/DummyToken1234/, response.body)

    integration = @project.reload.slack_integration
    assert_equal VALID_SLACK_URL, integration.webhook_url
    assert_not integration.notify_on_review_expired?

    # Updating toggles with blank webhook_url keeps existing URL
    patch project_slack_setting_path(@project, locale: :ja), params: {
      chat_integration: {
        webhook_url: "",
        enabled: "0",
        notify_on_post_created: "1",
        notify_on_post_scheduled: "1",
        notify_on_post_published: "1",
        notify_on_post_failed: "1",
        notify_on_review_ng: "1",
        notify_on_review_expired: "1"
      }
    }
    assert_redirected_to project_slack_setting_path(@project)
    assert_equal VALID_SLACK_URL, integration.reload.webhook_url
    assert_not integration.enabled?
    assert integration.notify_on_review_expired?

    # Replacing webhook_url updates it
    patch project_slack_setting_path(@project, locale: :ja), params: {
      chat_integration: { webhook_url: UPDATED_SLACK_URL, enabled: "1" }
    }
    assert_redirected_to project_slack_setting_path(@project)
    assert_equal UPDATED_SLACK_URL, integration.reload.webhook_url

    # Sending test notification delivers via client and records last_tested_at
    post test_project_slack_setting_path(@project, locale: :ja)
    assert_redirected_to project_slack_setting_path(@project)
    assert_equal 1, ChatNotifications::MockClient.instance.deliveries.size
    delivery = ChatNotifications::MockClient.instance.deliveries.first
    assert_equal "slack", delivery[:provider]
    assert_equal UPDATED_SLACK_URL, delivery[:webhook_url]
    assert_includes delivery[:message].title, "Slack Campaign"
    assert_not_nil integration.reload.last_tested_at
    assert_nil integration.last_error_message

    # Failed test notification displays error alert and records last_error_message
    ChatNotifications::MockClient.instance.stub_error = ChatNotifications::DeliveryError.new("no_service", status: 404)
    post test_project_slack_setting_path(@project, locale: :ja)
    assert_redirected_to project_slack_setting_path(@project)
    follow_redirect!
    assert_select "[data-chat-integration-status]", text: /no_service/
    assert_includes integration.reload.last_error_message, "no_service"
    ChatNotifications::MockClient.instance.stub_error = nil

    # English locale renders properly
    get project_slack_setting_path(@project, locale: :en)
    assert_response :success
    assert_select "h1", text: "Slack Integration Settings"

    # Disconnecting removes integration
    delete project_slack_setting_path(@project, locale: :ja)
    assert_redirected_to project_slack_setting_path(@project)
    assert_nil @project.reload.slack_integration
  end

  test "non-admin member and outsider cannot access Slack settings" do
    post session_path, params: { username: "slack_member" }
    get project_path(@project, locale: :ja)
    assert_select "a[href='#{project_slack_setting_path(@project)}']", count: 0

    get project_slack_setting_path(@project)
    assert_redirected_to project_path(@project)

    patch project_slack_setting_path(@project), params: { chat_integration: { webhook_url: VALID_SLACK_URL } }
    assert_redirected_to project_path(@project)
    assert_nil @project.reload.slack_integration

    post session_path, params: { username: "outsider" }
    get project_slack_setting_path(@project)
    assert_redirected_to projects_path
  end

  test "Slack and Discord integrations can coexist per project and both receive lifecycle notifications" do
    @project.chat_integrations.create!(provider: :slack, webhook_url: VALID_SLACK_URL, enabled: true)
    @project.chat_integrations.create!(provider: :discord, webhook_url: VALID_DISCORD_URL, enabled: true)

    post session_path, params: { username: "slack_admin" }

    perform_enqueued_jobs(only: SendChatNotificationJob) do
      post project_posts_path(@project), params: { post: { title: "Multi-chat Post", body: "Notify both", creation_mode: "draft" } }
    end

    providers = ChatNotifications::MockClient.instance.deliveries.map { |d| d[:provider] }.sort
    assert_equal %w[discord slack], providers
    assert_equal [ "post_created", "post_created" ], ChatNotifications::MockClient.instance.deliveries.map { |d| d[:message].event }
  end
end
