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

  test "upload_image sends base64 image bytes and returns the media ID" do
    bytes = "\x89PNG\x00\xff".b
    stub = stub_request(:post, "https://api.x.com/2/media/upload")
      .with(
        headers: { "Authorization" => "Bearer user-access-token", "Content-Type" => "application/json" },
        body: { media: Base64.strict_encode64(bytes), media_category: "tweet_image" }.to_json
      )
      .to_return(status: 200, body: { data: { id: "1890000000000000002" } }.to_json)

    assert_equal "1890000000000000002", XApi::Client.new.upload_image(access_token: "user-access-token", media: bytes)
    assert_requested stub, times: 1
  end

  test "create_post attaches media IDs in order" do
    stub = stub_request(:post, "https://api.x.com/2/tweets")
      .with(body: { text: "hello", media: { media_ids: [ "123", "456" ] } }.to_json)
      .to_return(status: 201, body: { data: { id: "789", text: "hello" } }.to_json)

    result = XApi::Client.new.create_post(access_token: "tok", text: "hello", media_ids: [ "123", "456" ])
    assert_equal "789", result.id
    assert_requested stub, times: 1
  end

  test "upload_image classifies API errors and rejects malformed success responses" do
    client = XApi::Client.new
    endpoint = "https://api.x.com/2/media/upload"
    [ [ 400, XApi::InvalidRequestError ], [ 401, XApi::UnauthorizedError ],
      [ 403, XApi::ForbiddenError ], [ 413, XApi::InvalidRequestError ], [ 422, XApi::InvalidRequestError ],
      [ 429, XApi::RateLimitError ], [ 500, XApi::ServerError ] ].each do |status, error_class|
      stub_request(:post, endpoint).to_return(status: status, headers: { "x-rate-limit-reset" => "1800000000" }, body: { detail: "failure" }.to_json)
      error = assert_raises(error_class) { client.upload_image(access_token: "tok", media: "bytes") }
      assert_equal status, error.status
      assert_equal "failure", error.message
      assert_equal Time.zone.at(1_800_000_000), error.reset_at if status == 429
    end

    [ "invalid JSON", "[]", { data: {} }.to_json, { data: "unexpected" }.to_json,
      { data: { id: "123", processing_info: { state: "pending" } } }.to_json,
      { data: { id: "123", processing_info: { state: "failed" } } }.to_json ].each do |body|
      stub_request(:post, endpoint).to_return(status: 200, body: body)
      assert_raises(XApi::ServerError) { client.upload_image(access_token: "tok", media: "bytes") }
    end
    stub_request(:post, endpoint).to_timeout
    assert_raises(XApi::ServerError) { client.upload_image(access_token: "tok", media: "bytes") }
  end

  test "upload_image accepts completed processing and create_post omits empty media" do
    stub_request(:post, "https://api.x.com/2/media/upload")
      .to_return(status: 201, body: { data: { id: "123", processing_info: { state: "succeeded" } } }.to_json)
    assert_equal "123", XApi::Client.new.upload_image(access_token: "tok", media: "bytes")

    stub = stub_request(:post, "https://api.x.com/2/tweets")
      .with(body: { text: "hello" }.to_json)
      .to_return(status: 201, body: { data: { id: "789", text: "hello" } }.to_json)
    XApi::Client.new.create_post(access_token: "tok", text: "hello", media_ids: [])
    assert_requested stub
  end

  test "image API validates tokens and media arguments in real and mock clients" do
    [ XApi::Client.new, XApi::MockClient.instance ].each do |client|
      assert_raises(XApi::UnauthorizedError) { client.upload_image(access_token: "", media: "bytes") }
      [ nil, "", 42 ].each do |media|
        assert_raises(XApi::InvalidRequestError) { client.upload_image(access_token: "tok", media: media) }
      end
      [ "123", [ "" ], [ "1", "2", "3", "4", "5" ] ].each do |ids|
        assert_raises(XApi::InvalidRequestError) { client.create_post(access_token: "tok", text: "hi", media_ids: ids) }
      end
    end
  end

  test "mock client records uploaded images and attached media and can simulate upload errors" do
    client = XApi::MockClient.instance
    error = XApi::RateLimitError.new("limited")
    client.enqueue_upload_error(error)
    assert_same error, assert_raises(XApi::RateLimitError) { client.upload_image(access_token: "tok", media: "data") }
    media_id = client.upload_image(access_token: "tok", media: "data")
    assert_equal({ id: media_id, access_token: "tok", media: "data" }, client.uploaded_images.first)
    client.create_post(access_token: "tok", text: "hi", media_ids: [ media_id ])
    assert_equal [ media_id ], client.published_posts.first[:media_ids]
    client.reset!
    assert_empty client.uploaded_images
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
