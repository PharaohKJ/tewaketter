require "test_helper"

class ProjectDiscordSettingsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  VALID_DISCORD_URL = "https://discord.com/api/webhooks/123456789012345678/DiscordSecretToken1234"
  UPDATED_DISCORD_URL = "https://discord.com/api/webhooks/987654321098765432/NewDiscordToken5678"

  setup do
    @admin = User.create!(x_uid: "mock:disc_admin", username: "disc_admin", name: "Admin")
    @participant = User.create!(x_uid: "mock:disc_member", username: "disc_member", name: "Member")
    @project = Project.create!(name: "Discord Campaign", creator: @admin)
    @project.memberships.create!(user: @participant, role: :participant)
  end

  test "admin can view dedicated Discord settings guide, save, update, test, and disconnect per project" do
    post session_path, params: { username: "disc_admin" }

    # Project page admin menu links to dedicated Discord setting screen
    get project_path(@project, locale: :ja)
    assert_response :success
    assert_select "a[href='#{project_discord_setting_path(@project)}']", text: "Discord連携設定"

    # Dedicated page shows prerequisites and step-by-step setup guide
    get project_discord_setting_path(@project, locale: :ja)
    assert_response :success
    assert_select "h1", text: "Discord 連携設定"
    assert_select "[data-chat-integration-status]", text: /未連携/
    assert_select "[data-chat-setup-guide]" do
      assert_select "h3", text: "事前に必要なもの"
      assert_select "li", text: /ウェブフックの管理/
      assert_select "li", text: /https:\/\/discord\.com\/api\/webhooks\//
      assert_select "h3", text: "Webhook URL の取得・設定手順"
      assert_select "ol li", count: 5
    end

    # Invalid URL is rejected with 422
    patch project_discord_setting_path(@project, locale: :ja), params: {
      chat_integration: { webhook_url: "https://example.com/not-discord", enabled: "1" }
    }
    assert_response :unprocessable_entity
    assert_nil @project.reload.discord_integration

    # Valid URL saves encrypted integration and masks token in UI
    patch project_discord_setting_path(@project, locale: :ja), params: {
      chat_integration: {
        webhook_url: VALID_DISCORD_URL,
        enabled: "1",
        notify_on_post_created: "1",
        notify_on_post_scheduled: "1",
        notify_on_post_published: "1",
        notify_on_post_failed: "1",
        notify_on_review_ng: "1",
        notify_on_review_expired: "0"
      }
    }
    assert_redirected_to project_discord_setting_path(@project)
    follow_redirect!
    assert_select "[data-chat-integration-status]", text: /連携中（有効）/
    assert_select "code", text: "https://discord.com/api/webhooks/123456789012345678/••••••••1234"
    assert_no_match(/DiscordSecretToken1234/, response.body)

    integration = @project.reload.discord_integration
    assert_equal VALID_DISCORD_URL, integration.webhook_url
    assert_not integration.notify_on_review_expired?

    # Updating toggles with blank webhook_url keeps existing URL
    patch project_discord_setting_path(@project, locale: :ja), params: {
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
    assert_redirected_to project_discord_setting_path(@project)
    assert_equal VALID_DISCORD_URL, integration.reload.webhook_url
    assert_not integration.enabled?
    assert integration.notify_on_review_expired?

    # Replacing webhook_url updates it
    patch project_discord_setting_path(@project, locale: :ja), params: {
      chat_integration: { webhook_url: UPDATED_DISCORD_URL, enabled: "1" }
    }
    assert_redirected_to project_discord_setting_path(@project)
    assert_equal UPDATED_DISCORD_URL, integration.reload.webhook_url

    # Sending test notification delivers via client and records last_tested_at
    post test_project_discord_setting_path(@project, locale: :ja)
    assert_redirected_to project_discord_setting_path(@project)
    assert_equal 1, ChatNotifications::MockClient.instance.deliveries.size
    delivery = ChatNotifications::MockClient.instance.deliveries.first
    assert_equal "discord", delivery[:provider]
    assert_equal UPDATED_DISCORD_URL, delivery[:webhook_url]
    assert_includes delivery[:message].title, "Discord Campaign"
    assert_not_nil integration.reload.last_tested_at
    assert_nil integration.last_error_message

    # Failed test notification displays error alert and records last_error_message
    ChatNotifications::MockClient.instance.stub_error = ChatNotifications::DeliveryError.new("Unknown Webhook", status: 404)
    post test_project_discord_setting_path(@project, locale: :ja)
    assert_redirected_to project_discord_setting_path(@project)
    follow_redirect!
    assert_select "[data-chat-integration-status]", text: /Unknown Webhook/
    assert_includes integration.reload.last_error_message, "Unknown Webhook"
    ChatNotifications::MockClient.instance.stub_error = nil

    # English locale renders properly
    get project_discord_setting_path(@project, locale: :en)
    assert_response :success
    assert_select "h1", text: "Discord Integration Settings"

    # Disconnecting removes integration
    delete project_discord_setting_path(@project, locale: :ja)
    assert_redirected_to project_discord_setting_path(@project)
    assert_nil @project.reload.discord_integration
  end

  test "non-admin member and outsider cannot access Discord settings" do
    post session_path, params: { username: "disc_member" }
    get project_path(@project, locale: :ja)
    assert_select "a[href='#{project_discord_setting_path(@project)}']", count: 0

    get project_discord_setting_path(@project)
    assert_redirected_to project_path(@project)

    patch project_discord_setting_path(@project), params: { chat_integration: { webhook_url: VALID_DISCORD_URL } }
    assert_redirected_to project_path(@project)
    assert_nil @project.reload.discord_integration

    post session_path, params: { username: "outsider" }
    get project_discord_setting_path(@project)
    assert_redirected_to projects_path
  end

  test "project lifecycle events deliver Discord notifications according to per-project configuration" do
    @project.chat_integrations.create!(
      provider: :discord,
      webhook_url: VALID_DISCORD_URL,
      enabled: true
    )
    account = SocialAccount.create!(
      external_uid: "disc-x-1",
      username: "discord_pr",
      access_token: "tok",
      connected_by: @admin
    )
    @project.update!(social_account: account)

    post session_path, params: { username: "disc_admin" }

    perform_enqueued_jobs(only: SendChatNotificationJob) do
      post project_posts_path(@project), params: { post: { title: "Launch Draft", body: "Hello Discord", creation_mode: "draft" } }
    end
    assert_equal 1, ChatNotifications::MockClient.instance.deliveries.size
    assert_equal "post_created", ChatNotifications::MockClient.instance.deliveries.last[:message].event

    created_post = @project.posts.last
    perform_enqueued_jobs(only: SendChatNotificationJob) do
      post project_post_review_path(@project, created_post), params: { decision: "ng", from: "project" }
    end
    assert_equal 2, ChatNotifications::MockClient.instance.deliveries.size
    assert_equal "review_ng", ChatNotifications::MockClient.instance.deliveries.last[:message].event

    # OK review does NOT trigger review_ng notification
    perform_enqueued_jobs(only: SendChatNotificationJob) do
      post project_post_review_path(@project, created_post), params: { decision: "ok", from: "project" }
    end
    assert_equal 2, ChatNotifications::MockClient.instance.deliveries.size

    perform_enqueued_jobs(only: SendChatNotificationJob) do
      post publish_project_post_path(@project, created_post)
    end
    assert_equal 3, ChatNotifications::MockClient.instance.deliveries.size
    assert_equal "post_published", ChatNotifications::MockClient.instance.deliveries.last[:message].event

    # Review-gated expiration notifies review_expired
    run_at = 1.hour.from_now.change(usec: 0)
    gated = @project.posts.create!(
      author: @admin,
      title: "Gated Post",
      body: "Check review",
      status: :scheduled,
      scheduled_at: run_at,
      requires_review: true
    )
    gated.post_reviews.create!(user: @admin, decision: :ng)
    perform_enqueued_jobs(only: SendChatNotificationJob) do
      travel_to(run_at + 1.minute) do
        PublishPostJob.perform_now(gated, scheduled_at: run_at)
      end
    end
    assert_equal 4, ChatNotifications::MockClient.instance.deliveries.size
    assert_equal "review_expired", ChatNotifications::MockClient.instance.deliveries.last[:message].event
  end
end
