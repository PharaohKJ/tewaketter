require "test_helper"

class SocialAccountTest < ActiveSupport::TestCase
  setup do
    @admin = User.create!(x_uid: "x-admin", username: "admin", name: "Admin")
  end

  test "encrypts access_token and refresh_token at rest" do
    account = SocialAccount.create!(
      external_uid: "1001",
      username: "@TeamAccount",
      name: "Team Account",
      access_token: "plain-access-token",
      refresh_token: "plain-refresh-token",
      connected_by: @admin
    )

    assert_equal "teamaccount", account.username
    assert_equal "plain-access-token", account.reload.access_token
    assert_equal "plain-refresh-token", account.refresh_token

    raw_row = SocialAccount.connection.select_one(
      "SELECT access_token, refresh_token FROM social_accounts WHERE id = #{account.id}"
    )
    assert_not_equal "plain-access-token", raw_row["access_token"]
    assert_not_equal "plain-refresh-token", raw_row["refresh_token"]
    assert_not_includes raw_row["access_token"], "plain-access-token"
    assert_not_includes raw_row["refresh_token"], "plain-refresh-token"
  end

  test "validates presence and uniqueness per provider" do
    SocialAccount.create!(
      external_uid: "2001",
      username: "brand",
      access_token: "token-1",
      connected_by: @admin
    )

    duplicate = SocialAccount.new(
      external_uid: "2001",
      username: "brand2",
      access_token: "token-2",
      connected_by: @admin
    )
    assert_not duplicate.valid?
    assert_includes duplicate.errors.attribute_names, :external_uid

    missing_token = SocialAccount.new(external_uid: "2002", username: "brand3", access_token: "")
    assert_not missing_token.valid?
    assert_includes missing_token.errors.attribute_names, :access_token
  end

  test "fresh_access_token! keeps valid tokens and refreshes expiring tokens" do
    account = SocialAccount.create!(
      external_uid: "3001",
      username: "brand",
      access_token: "current-token",
      refresh_token: "refresh-1",
      token_expires_at: 1.hour.from_now,
      connected_by: @admin
    )

    assert_equal "current-token", account.fresh_access_token!
    assert_empty XApi::MockClient.instance.refreshed_tokens

    account.update!(token_expires_at: 2.minutes.from_now)
    refreshed = account.fresh_access_token!

    assert_match(/\Amock-refreshed-access-token-/, refreshed)
    assert_equal [ "refresh-1" ], XApi::MockClient.instance.refreshed_tokens
    assert_equal refreshed, account.reload.access_token
    assert_match(/\Amock-refreshed-refresh-token-/, account.refresh_token)
    assert account.token_expires_at > 1.hour.from_now
  end

  test "fresh_access_token! skips redundant forced refresh if another worker already rotated the token" do
    account = SocialAccount.create!(
      external_uid: "3002",
      username: "brand",
      access_token: "already-rotated-token",
      refresh_token: "refresh-2",
      token_expires_at: 2.hours.from_now,
      connected_by: @admin
    )

    token = account.fresh_access_token!(force_refresh: true, failed_access_token: "stale-token")
    assert_equal "already-rotated-token", token
    assert_empty XApi::MockClient.instance.refreshed_tokens
  end

  test "fresh_access_token! raises UnauthorizedError when refresh token is missing and refresh is required" do
    account = SocialAccount.create!(
      external_uid: "3003",
      username: "brand",
      access_token: "expired-token",
      refresh_token: nil,
      token_expires_at: 1.minute.ago,
      connected_by: @admin
    )

    assert_raises(XApi::UnauthorizedError) do
      account.fresh_access_token!
    end
  end
end
