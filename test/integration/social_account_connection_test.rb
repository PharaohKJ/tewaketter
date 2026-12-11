require "test_helper"

class SocialAccountConnectionTest < ActionDispatch::IntegrationTest
  setup do
    host! URI.parse(ENV.fetch("X_OAUTH_CALLBACK_URL")).authority
    @admin = User.create!(x_uid: "mock:admin_user", username: "admin_user", name: "Admin User")
    @participant = User.create!(x_uid: "mock:member_user", username: "member_user", name: "Member User")
    @project = Project.create!(name: "Team Campaign", creator: @admin)
    @project.memberships.create!(user: @participant, role: :participant)

    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:twitter2] = OmniAuth::AuthHash.new(
      provider: "twitter2",
      uid: "999001",
      info: {
        nickname: "TeamOfficial",
        name: "Team Official",
        image: "https://example.com/team.png"
      },
      credentials: {
        token: "posting-access-token",
        refresh_token: "posting-refresh-token",
        expires_at: 2.hours.from_now.to_i,
        expires: true
      }
    )
  end

  teardown do
    OmniAuth.config.test_mode = false
    OmniAuth.config.mock_auth[:twitter2] = nil
  end

  test "admin connects a destination X account to a project while preserving their login session" do
    post session_path, params: { username: "admin_user" }

    get project_path(@project)
    assert_response :success
    assert_select "form[action='/auth/twitter2'] input[name='connect_token']"
    connect_token = css_select("form[action='/auth/twitter2'] input[name='connect_token']").first["value"]

    assert_difference "SocialAccount.count", 1 do
      post "/auth/twitter2", params: { connect_token: connect_token, origin: project_path(@project) }
      follow_redirect!
    end

    assert_redirected_to project_path(@project)
    @project.reload
    account = @project.social_account
    assert_not_nil account
    assert_equal "999001", account.external_uid
    assert_equal "teamofficial", account.username
    assert_equal "Team Official", account.name
    assert_equal "posting-access-token", account.access_token
    assert_equal "posting-refresh-token", account.refresh_token
    assert_equal @admin, account.connected_by

    # Login session remains the admin user, not replaced by the connected destination account
    get project_path(@project)
    assert_response :success
    assert_select "p", text: /@teamofficial/
    assert_select "nav", text: /@admin_user/
  end

  test "OAuth request for social account connection requests posting and offline.access scopes with PKCE" do
    OmniAuth.config.test_mode = false
    post session_path, params: { username: "admin_oauth" }
    admin_user = User.find_by!(username: "admin_oauth")
    project = Project.create!(name: "OAuth Project", creator: admin_user)
    connect_token = SocialAccountConnectionToken.generate(project: project, user: admin_user)

    post "/auth/twitter2", params: { connect_token: connect_token, origin: project_path(project) }
    assert_response :redirect

    uri = URI.parse(response.location)
    query = URI.decode_www_form(uri.query).to_h
    assert_equal "https://x.com/i/oauth2/authorize", "#{uri.scheme}://#{uri.host}#{uri.path}"
    assert_equal "tweet.read tweet.write users.read offline.access media.write", query["scope"]
    assert_equal "S256", query["code_challenge_method"]

    token_stub = stub_request(:post, "https://api.x.com/2/oauth2/token").to_return(
      status: 200,
      headers: { "Content-Type" => "application/json" },
      body: {
        access_token: "live-posting-token",
        refresh_token: "live-refresh-token",
        token_type: "bearer",
        expires_in: 7200
      }.to_json
    )
    user_stub = stub_request(:get, %r{\Ahttps://api\.x\.com/2/users/me\?}).to_return(
      status: 200,
      headers: { "Content-Type" => "application/json" },
      body: {
        data: {
          id: "888001",
          username: "official_brand",
          name: "Official Brand",
          profile_image_url: "https://example.com/brand.png"
        }
      }.to_json
    )

    assert_difference "SocialAccount.count", 1 do
      get "/auth/twitter2/callback", params: { code: "auth-code", state: query.fetch("state") }
    end

    assert_redirected_to project_path(project)
    assert_requested token_stub, times: 1
    assert_requested user_stub, times: 1
    account = project.reload.social_account
    assert_equal "888001", account.external_uid
    assert_equal "official_brand", account.username
    assert_equal "live-posting-token", account.access_token
    assert_equal "live-refresh-token", account.refresh_token
    assert account.token_expires_at.present?
  end

  test "invalid connect_token does not grant posting scope or connect an account" do
    OmniAuth.config.test_mode = false
    post session_path, params: { username: "admin_invalid" }
    admin_user = User.find_by!(username: "admin_invalid")
    Project.create!(name: "Invalid Token Project", creator: admin_user)

    post "/auth/twitter2", params: { connect_token: "tampered-token" }
    uri = URI.parse(response.location)
    query = URI.decode_www_form(uri.query).to_h
    assert_equal "tweet.read users.read", query["scope"]

    OmniAuth.config.test_mode = true
    assert_no_difference "SocialAccount.count" do
      post "/auth/twitter2", params: { connect_token: "tampered-token" }
      follow_redirect!
    end
    assert_redirected_to projects_path
  end

  test "participant cannot connect or disconnect a project's destination X account" do
    post session_path, params: { username: "member_user" }

    get project_path(@project)
    assert_response :success
    assert_select "form[action='/auth/twitter2']", count: 0

    forged_token = SocialAccountConnectionToken.generate(project: @project, user: @participant)
    assert_no_difference "SocialAccount.count" do
      post "/auth/twitter2", params: { connect_token: forged_token }
      follow_redirect!
    end
    assert_redirected_to project_path(@project)
    assert_nil @project.reload.social_account

    account = SocialAccount.create!(external_uid: "777", username: "shared_x", access_token: "tok", connected_by: @admin)
    @project.update!(social_account: account)

    delete project_social_account_path(@project)
    assert_redirected_to project_path(@project)
    assert_equal account, @project.reload.social_account
  end

  test "same X account is shared across multiple projects and cleaned up only when no projects reference it" do
    post session_path, params: { username: "multi_admin" }
    admin_user = User.find_by!(username: "multi_admin")
    project_a = Project.create!(name: "Project A", creator: admin_user)
    project_b = Project.create!(name: "Project B", creator: admin_user)

    token_a = SocialAccountConnectionToken.generate(project: project_a, user: admin_user)
    token_b = SocialAccountConnectionToken.generate(project: project_b, user: admin_user)

    assert_difference "SocialAccount.count", 1 do
      post "/auth/twitter2", params: { connect_token: token_a }
      follow_redirect!
    end
    assert_no_difference "SocialAccount.count" do
      post "/auth/twitter2", params: { connect_token: token_b }
      follow_redirect!
    end

    assert_equal project_a.reload.social_account_id, project_b.reload.social_account_id

    # Disconnecting from project A keeps the shared SocialAccount for project B
    assert_no_difference "SocialAccount.count" do
      delete project_social_account_path(project_a)
    end
    assert_nil project_a.reload.social_account
    assert_not_nil project_b.reload.social_account

    # Disconnecting from project B removes the now-unreferenced SocialAccount
    assert_difference "SocialAccount.count", -1 do
      delete project_social_account_path(project_b)
    end
    assert_nil project_b.reload.social_account
  end

  test "OAuth failure during connection returns logged-in user to the project page" do
    post session_path, params: { username: "fail_admin" }
    admin_user = User.find_by!(username: "fail_admin")
    project = Project.create!(name: "Fail Project", creator: admin_user)
    token = SocialAccountConnectionToken.generate(project: project, user: admin_user)

    OmniAuth.config.mock_auth[:twitter2] = :access_denied
    post "/auth/twitter2", params: { connect_token: token, origin: project_path(project) }
    follow_redirect!
    follow_redirect!

    assert_redirected_to project_path(project)
    assert_nil project.reload.social_account
  end

  test "disconnect confirmation warns when scheduled posts exist and English locale renders without missing keys" do
    account = SocialAccount.create!(external_uid: "7001", username: "team_x", name: "Team X", access_token: "tok", connected_by: @admin)
    @project.update!(social_account: account)
    post_record = @project.posts.create!(author: @admin, title: "Future Post", body: "Scheduled body")
    post_record.schedule!(at: 1.hour.from_now, by: @admin)

    post session_path, params: { username: "admin_user" }
    get project_path(@project, locale: :ja)
    assert_response :success
    assert_select "button[data-turbo-confirm*='予約中の投稿']"

    get project_path(@project, locale: :en)
    assert_response :success
    assert_select "p", text: "Destination X Account"
    assert_select "button[data-turbo-confirm*='scheduled posts']"

    get project_post_path(@project, post_record, locale: :en)
    assert_response :success
    assert_select "button", text: "Post to X Now"
  end
end
