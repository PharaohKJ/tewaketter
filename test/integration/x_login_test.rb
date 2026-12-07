require "test_helper"
require "webmock/minitest"

class XLoginTest < ActionDispatch::IntegrationTest
  setup do
    host! URI.parse(ENV.fetch("X_OAUTH_CALLBACK_URL")).authority
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:twitter2] = OmniAuth::AuthHash.new(
      provider: "twitter2", uid: "12345",
      info: { nickname: "Example", name: "Example User", image: "https://example.com/avatar.png" },
      credentials: { token: "secret-token", refresh_token: "secret-refresh" }
    )
  end

  teardown do
    OmniAuth.config.test_mode = false
    OmniAuth.config.mock_auth[:twitter2] = nil
  end

  test "X login creates a user and session without storing tokens" do
    assert_difference [ "User.count", "Session.count" ], 1 do
      post "/auth/twitter2"
      follow_redirect!
    end

    assert_redirected_to projects_path
    user = User.find_by!(x_uid: "12345")
    assert_equal "example", user.username
    assert_equal "Example User", user.name
    assert_equal "https://example.com/avatar.png", user.avatar_url
    assert_equal user, Session.last.user
    assert_not_includes user.attributes.values, "secret-token"
    assert_not_includes user.attributes.values, "secret-refresh"
  end

  test "subsequent login updates the profile by X id" do
    user = User.create!(x_uid: "12345", username: "old", name: "Old", avatar_url: "old")
    assert_no_difference "User.count" do
      post "/auth/twitter2"
      follow_redirect!
    end
    assert_equal [ "example", "Example User", "https://example.com/avatar.png" ], user.reload.attributes.values_at("username", "name", "avatar_url")
  end

  test "invited user returns to the invitation after X login" do
    admin = User.create!(x_uid: "mock:owner", username: "owner", name: "Owner")
    project = Project.create!(name: "Project", creator: admin)
    invitation = project.invitations.create!(inviter: admin)
    get invite_path(invitation.token)
    get login_path(return_to: invite_path(invitation.token))
    post "/auth/twitter2"
    follow_redirect!
    assert_redirected_to invite_path(invitation.token)
  end

  test "external return URL is rejected" do
    get login_path(return_to: "https://evil.example/steal")
    post "/auth/twitter2"
    follow_redirect!
    assert_redirected_to projects_path
  end

  test "failed X authorization does not create a session" do
    OmniAuth.config.mock_auth[:twitter2] = :access_denied
    assert_no_difference [ "User.count", "Session.count" ] do
      post "/auth/twitter2"
      follow_redirect!
      follow_redirect!
    end
    assert_redirected_to login_path
  end

  test "incomplete X identity does not create a user or session" do
    OmniAuth.config.mock_auth[:twitter2] = OmniAuth::AuthHash.new(provider: "twitter2", uid: "", info: { nickname: "example", name: "Example" })
    assert_no_difference [ "User.count", "Session.count" ] do
      post "/auth/twitter2"
      follow_redirect!
    end
    assert_redirected_to login_path
  end

  test "OAuth request uses PKCE and rejects an incorrect state" do
    OmniAuth.config.test_mode = false
    post "/auth/twitter2"
    assert_response :redirect
    uri = URI.parse(response.location)
    query = URI.decode_www_form(uri.query).to_h
    assert_equal "https://x.com/i/oauth2/authorize", "#{uri.scheme}://#{uri.host}#{uri.path}"
    assert_equal "tweet.read users.read", query["scope"]
    assert_equal "S256", query["code_challenge_method"]
    assert_match(/\A[A-Za-z0-9_-]{43}\z/, query["code_challenge"])
    assert_match(/\A[0-9a-f]{48}\z/, query["state"])
    assert_equal ENV["X_OAUTH_CALLBACK_URL"], query["redirect_uri"]

    assert_no_difference [ "User.count", "Session.count" ] do
      get "/auth/twitter2/callback", params: { code: "fake", state: "wrong" }
    end
    assert_match(%r{/auth/failure\?}, response.location)
  end

  test "OAuth exchanges the code with PKCE and retrieves the X user" do
    OmniAuth.config.test_mode = false
    post "/auth/twitter2"
    query = URI.decode_www_form(URI.parse(response.location).query).to_h
    token_request = stub_request(:post, "https://api.x.com/2/oauth2/token").with { |request|
      body = URI.decode_www_form(request.body).to_h
      challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(body.fetch("code_verifier")), padding: false)
      challenge == query["code_challenge"] && body["code"] == "authorization-code" &&
        body["redirect_uri"] == ENV["X_OAUTH_CALLBACK_URL"] &&
        request.headers["Authorization"] == "Basic #{Base64.strict_encode64('test-client-id:test-client-secret')}"
    }.to_return(status: 200, headers: { "Content-Type" => "application/json" }, body: { access_token: "test-access-token", token_type: "bearer", expires_in: 7200 }.to_json)
    user_request = stub_request(:get, %r{\Ahttps://api\.x\.com/2/users/me\?}).with(headers: { "Authorization" => "Bearer test-access-token" })
      .to_return(status: 200, headers: { "Content-Type" => "application/json" }, body: { data: { id: "98765", username: "real_flow", name: "Real Flow", profile_image_url: "https://example.com/image.png" } }.to_json)

    assert_difference [ "User.count", "Session.count" ], 1 do
      get "/auth/twitter2/callback", params: { code: "authorization-code", state: query.fetch("state") }
    end
    assert_redirected_to projects_path
    assert_equal "real_flow", User.find_by!(x_uid: "98765").username
    assert_requested token_request, times: 1
    assert_requested user_request, times: 1

    assert_no_difference [ "User.count", "Session.count" ] do
      get "/auth/twitter2/callback", params: { code: "authorization-code", state: query.fetch("state") }
    end
    assert_match(%r{/auth/failure\?}, response.location)
    assert_requested token_request, times: 1
  end

  test "token exchange failure does not create an account or session" do
    OmniAuth.config.test_mode = false
    post "/auth/twitter2"
    query = URI.decode_www_form(URI.parse(response.location).query).to_h
    stub_request(:post, "https://api.x.com/2/oauth2/token")
      .to_return(status: 400, headers: { "Content-Type" => "application/json" }, body: { error: "invalid_grant" }.to_json)
    assert_no_difference [ "User.count", "Session.count" ] do
      get "/auth/twitter2/callback", params: { code: "invalid", state: query.fetch("state") }
    end
    assert_match(%r{/auth/failure\?}, response.location)
  end

  test "logout removes the X login session" do
    post "/auth/twitter2"
    follow_redirect!
    assert_difference "Session.count", -1 do
      delete session_path
    end
    assert_redirected_to login_path
    get projects_path
    assert_redirected_to login_path
  end

  test "OAuth initiation requires a valid Rails authenticity token" do
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    get login_path
    assert_select "form[action='/auth/twitter2'][method='post']" do
      assert_select "input[name=authenticity_token]"
    end
    token = css_select("form[action='/auth/twitter2'] input[name=authenticity_token]").first["value"]
    post "/auth/twitter2", params: { authenticity_token: "invalid" }
    assert_response :redirect
    assert_match(%r{/auth/failure\?}, response.location)
    post "/auth/twitter2", params: { authenticity_token: token }
    assert_match(%r{/auth/twitter2/callback}, response.location)
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end

  test "direct callback without OmniAuth identity cannot log in" do
    OmniAuth.config.test_mode = false
    assert_no_difference [ "User.count", "Session.count" ] do
      get "/auth/twitter2/callback"
    end
    assert_match(%r{/auth/failure\?}, response.location)
  end

  test "logged-in user is redirected from root and login page without re-authenticating" do
    post "/auth/twitter2"
    follow_redirect!
    assert_redirected_to projects_path

    # Persistent cookie has an expiration (~30 days)
    set_cookie_header = Array(response.headers["Set-Cookie"]).join("\n")
    assert_match(/session_id=.*expires=/i, set_cookie_header)

    get root_path
    assert_redirected_to projects_path

    get login_path
    assert_redirected_to projects_path

    admin = User.find_by!(x_uid: "12345")
    project = Project.create!(name: "Persistent Project", creator: admin)
    get login_path(return_to: project_path(project))
    assert_redirected_to project_path(project)

    # External return_to is still rejected even when already logged in
    get login_path(return_to: "https://evil.example/steal")
    assert_redirected_to projects_path

    # After logout, login page renders normally again
    delete session_path
    get root_path
    assert_response :success
    assert_select "h1", text: "tewaketter"
  end

  test "active session slides expiration after refresh interval and expired session requires login" do
    travel_to Time.zone.local(2026, 12, 6, 12, 0, 0) do
      post "/auth/twitter2"
      follow_redirect!
      login_session = Session.last
      initial_updated_at = login_session.updated_at

      # After 2 days (within 30-day TTL, past 1-day refresh interval), session remains valid and refreshes
      travel 2.days
      get root_path
      assert_redirected_to projects_path
      assert_operator login_session.reload.updated_at, :>, initial_updated_at

      # After 31 days of inactivity, session expires and login is required
      travel 31.days
      get projects_path
      assert_redirected_to login_path

      get login_path
      assert_response :success
    end
  end
end
