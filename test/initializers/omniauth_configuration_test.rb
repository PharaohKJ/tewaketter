require "test_helper"

class OmniauthConfigurationTest < ActiveSupport::TestCase
  test "credentials configure X login when environment variables are absent or blank" do
    provider, configured = load_configuration(
      { "X_CLIENT_ID" => "", "X_CLIENT_SECRET" => nil },
      { x: { client_id: "stored-id", client_secret: "stored-secret" } }
    )

    assert configured
    assert_equal [ :twitter2, "stored-id", "stored-secret" ], provider.first(3)
  end

  test "nonblank environment variables take precedence over credentials" do
    provider, configured = load_configuration(
      { "X_CLIENT_ID" => "env-id", "X_CLIENT_SECRET" => "env-secret" },
      { x: { client_id: "stored-id", client_secret: "stored-secret" } }
    )

    assert configured
    assert_equal [ :twitter2, "env-id", "env-secret" ], provider.first(3)
  end

  test "X login remains disabled when credentials or callback are missing" do
    _, configured = load_configuration({ "X_CLIENT_ID" => nil, "X_CLIENT_SECRET" => nil }, {})
    assert_not configured

    _, configured = load_configuration(
      { "X_CLIENT_ID" => nil, "X_CLIENT_SECRET" => nil, "X_OAUTH_CALLBACK_URL" => nil },
      { x: { client_id: "stored-id", client_secret: "stored-secret" } }
    )
    assert_not configured
  end

  test "development defaults callback URL when X_OAUTH_CALLBACK_URL is absent or blank" do
    [ nil, "" ].each do |blank_value|
      provider, configured, full_host = load_configuration(
        { "X_CLIENT_ID" => nil, "X_CLIENT_SECRET" => nil, "X_OAUTH_CALLBACK_URL" => blank_value },
        { x: { client_id: "stored-id", client_secret: "stored-secret" } },
        rails_env: "development"
      )

      assert configured
      assert_equal "http://127.0.0.1:3000/auth/twitter2/callback", provider.last[:callback_url]
      assert_equal "http://127.0.0.1:3000", full_host
    end
  end

  test "development prefers explicit X_OAUTH_CALLBACK_URL over the default" do
    provider, configured, full_host = load_configuration(
      { "X_CLIENT_ID" => nil, "X_CLIENT_SECRET" => nil, "X_OAUTH_CALLBACK_URL" => "http://127.0.0.1:4000/auth/twitter2/callback" },
      { x: { client_id: "stored-id", client_secret: "stored-secret" } },
      rails_env: "development"
    )

    assert configured
    assert_equal "http://127.0.0.1:4000/auth/twitter2/callback", provider.last[:callback_url]
    assert_equal "http://127.0.0.1:4000", full_host
  end

  test "production does not fall back to the development callback URL" do
    provider, configured, full_host = load_configuration(
      { "X_CLIENT_ID" => nil, "X_CLIENT_SECRET" => nil, "X_OAUTH_CALLBACK_URL" => nil },
      { x: { client_id: "stored-id", client_secret: "stored-secret" } },
      rails_env: "production"
    )

    assert_not configured
    assert_nil provider.last[:callback_url]
    assert_nil full_host
  end

  test "production requires an HTTPS callback URL" do
    assert_raises(ArgumentError) do
      load_configuration(
        { "X_CLIENT_ID" => "id", "X_CLIENT_SECRET" => "secret", "X_OAUTH_CALLBACK_URL" => "http://127.0.0.1:3000/auth/twitter2/callback" },
        {},
        rails_env: "production"
      )
    end

    provider, configured, full_host = load_configuration(
      { "X_CLIENT_ID" => "id", "X_CLIENT_SECRET" => "secret", "X_OAUTH_CALLBACK_URL" => "https://example.com/auth/twitter2/callback" },
      {},
      rails_env: "production"
    )

    assert configured
    assert_equal "https://example.com/auth/twitter2/callback", provider.last[:callback_url]
    assert_equal "https://example.com", full_host
  end

  private

  def load_configuration(environment, credentials, rails_env: Rails.env)
    keys = %w[X_CLIENT_ID X_CLIENT_SECRET X_OAUTH_CALLBACK_URL]
    previous_environment = ENV.to_h.slice(*keys)
    previous_configured = Rails.configuration.x.x_login_configured
    previous_full_host = OmniAuth.config.full_host
    previous_rails_env = Rails.env
    environment = { "X_OAUTH_CALLBACK_URL" => "http://127.0.0.1:3000/auth/twitter2/callback" }.merge(environment)
    keys.each { |key| ENV[key] = environment[key] }

    provider = nil
    builder = Object.new
    builder.define_singleton_method(:provider) { |*args, **options| provider = [ *args, options ] }
    middleware = Rails.application.config.middleware
    original_use = middleware.method(:use)
    original_credentials = Rails.application.method(:credentials)
    middleware.define_singleton_method(:use) { |*_args, &block| builder.instance_exec(&block) }
    Rails.application.define_singleton_method(:credentials) { credentials }
    Rails.env = rails_env
    OmniAuth.config.full_host = nil
    load Rails.root.join("config/initializers/omniauth.rb")
    [ provider, Rails.configuration.x.x_login_configured, OmniAuth.config.full_host ]
  ensure
    middleware.define_singleton_method(:use, original_use) if original_use
    Rails.application.define_singleton_method(:credentials, original_credentials) if original_credentials
    Rails.env = previous_rails_env if previous_rails_env
    keys.each { |key| ENV[key] = previous_environment[key] }
    Rails.configuration.x.x_login_configured = previous_configured
    OmniAuth.config.full_host = previous_full_host
  end
end
