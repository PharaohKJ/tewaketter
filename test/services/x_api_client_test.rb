require "test_helper"

class XApiClientTest < ActiveSupport::TestCase
  test "XApi uses MockClient by default in test environment and Client in development/production" do
    assert XApi.mock_mode?
    assert_instance_of XApi::MockClient, XApi.client

    custom = Object.new
    XApi.client = custom
    assert_same custom, XApi.client
    XApi.client = nil

    previous_env = Rails.env
    previous_mock = ENV["X_API_MOCK_ENABLED"]
    begin
      Rails.env = "development"
      ENV["X_API_MOCK_ENABLED"] = nil
      assert_not XApi.mock_mode?
      assert_instance_of XApi::Client, XApi.client

      ENV["X_API_MOCK_ENABLED"] = "true"
      assert XApi.mock_mode?
      assert_instance_of XApi::MockClient, XApi.client

      Rails.env = "production"
      ENV["X_API_MOCK_ENABLED"] = "true"
      assert_not XApi.mock_mode?
      assert_instance_of XApi::Client, XApi.client
    ensure
      Rails.env = previous_env
      ENV["X_API_MOCK_ENABLED"] = previous_mock
    end
  end

  test "create_post sends POST /2/tweets with Bearer token and returns TweetResult" do
    stub = stub_request(:post, "https://api.x.com/2/tweets")
      .with(
        headers: {
          "Authorization" => "Bearer user-access-token",
          "Content-Type" => "application/json",
          "Accept" => "application/json"
        },
        body: { text: "Hello from tewaketter" }.to_json
      )
      .to_return(
        status: 201,
        headers: { "Content-Type" => "application/json" },
        body: { data: { id: "1890000000000000001", text: "Hello from tewaketter" } }.to_json
      )

    client = XApi::Client.new(client_id: "cid", client_secret: "csecret")
    result = client.create_post(access_token: "user-access-token", text: "Hello from tewaketter")

    assert_requested stub, times: 1
    assert_equal "1890000000000000001", result.id
    assert_equal "Hello from tewaketter", result.text
  end

  test "create_post classifies HTTP and network errors" do
    client = XApi::Client.new(client_id: "cid", client_secret: "csecret")

    stub_request(:post, "https://api.x.com/2/tweets")
      .to_return(status: 401, body: { title: "Unauthorized", detail: "Invalid token" }.to_json)
    err = assert_raises(XApi::UnauthorizedError) { client.create_post(access_token: "tok", text: "hi") }
    assert_equal "unauthorized", err.code

    stub_request(:post, "https://api.x.com/2/tweets")
      .to_return(status: 403, body: { detail: "You are not allowed to create a Tweet with duplicate content." }.to_json)
    err = assert_raises(XApi::ForbiddenError) { client.create_post(access_token: "tok", text: "hi") }
    assert_equal "duplicate", err.code

    stub_request(:post, "https://api.x.com/2/tweets")
      .to_return(status: 403, body: { detail: "Not permitted to perform this action." }.to_json)
    err = assert_raises(XApi::ForbiddenError) { client.create_post(access_token: "tok", text: "hi") }
    assert_equal "forbidden", err.code

    stub_request(:post, "https://api.x.com/2/tweets")
      .to_return(status: 400, body: { detail: "text is too long" }.to_json)
    err = assert_raises(XApi::InvalidRequestError) { client.create_post(access_token: "tok", text: "hi") }
    assert_equal "invalid", err.code

    reset_epoch = 1_800_000_000
    stub_request(:post, "https://api.x.com/2/tweets")
      .to_return(status: 429, headers: { "x-rate-limit-reset" => reset_epoch.to_s }, body: { title: "Too Many Requests" }.to_json)
    err = assert_raises(XApi::RateLimitError) { client.create_post(access_token: "tok", text: "hi") }
    assert_equal "rate_limited", err.code
    assert_equal Time.zone.at(reset_epoch), err.reset_at
    assert_instance_of ActiveSupport::TimeWithZone, err.reset_at
    assert_equal "JST", err.reset_at.zone

    stub_request(:post, "https://api.x.com/2/tweets").to_timeout
    err = assert_raises(XApi::ServerError) { client.create_post(access_token: "tok", text: "hi") }
    assert_equal "unknown", err.code
  end

  test "refresh_access_token exchanges refresh token using Basic auth" do
    stub = stub_request(:post, "https://api.x.com/2/oauth2/token")
      .with(
        headers: {
          "Authorization" => "Basic #{Base64.strict_encode64('cid:csecret')}",
          "Content-Type" => "application/x-www-form-urlencoded"
        },
        body: { "grant_type" => "refresh_token", "refresh_token" => "old-refresh" }
      )
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          access_token: "new-access",
          refresh_token: "new-refresh",
          expires_in: 7200,
          scope: "tweet.read tweet.write users.read offline.access"
        }.to_json
      )

    client = XApi::Client.new(client_id: "cid", client_secret: "csecret")
    result = client.refresh_access_token(refresh_token: "old-refresh")

    assert_requested stub, times: 1
    assert_equal "new-access", result.access_token
    assert_equal "new-refresh", result.refresh_token
    assert_equal 7200, result.expires_in
  end

  test "refresh_access_token raises UnauthorizedError on 400 or 401" do
    stub_request(:post, "https://api.x.com/2/oauth2/token")
      .to_return(status: 400, body: { error: "invalid_grant", error_description: "Refresh token expired" }.to_json)

    client = XApi::Client.new(client_id: "cid", client_secret: "csecret")
    err = assert_raises(XApi::UnauthorizedError) { client.refresh_access_token(refresh_token: "expired-refresh") }
    assert_equal "unauthorized", err.code
  end
end
