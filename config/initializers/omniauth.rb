client_id = ENV["X_CLIENT_ID"].presence || Rails.application.credentials.dig(:x, :client_id).presence
client_secret = ENV["X_CLIENT_SECRET"].presence || Rails.application.credentials.dig(:x, :client_secret).presence
callback_url = ENV["X_OAUTH_CALLBACK_URL"].presence || ("http://127.0.0.1:3000/auth/twitter2/callback" if Rails.env.development?)
login_scope = "tweet.read users.read"
posting_scope = "tweet.read tweet.write users.read offline.access media.write"

if callback_url
  uri = URI.parse(callback_url)
  valid_scheme = uri.scheme == "https" || (!Rails.env.production? && uri.scheme == "http" && uri.host == "127.0.0.1")
  unless valid_scheme && uri.host.present? && uri.userinfo.nil? && uri.query.nil? && uri.fragment.nil? && uri.path == "/auth/twitter2/callback"
    raise ArgumentError, "X_OAUTH_CALLBACK_URL must be an HTTPS URL ending in /auth/twitter2/callback (HTTP on 127.0.0.1 is allowed outside production)"
  end
  OmniAuth.config.full_host = "#{uri.scheme}://#{uri.authority}"
end

Rails.configuration.x.x_login_configured = [ client_id, client_secret, callback_url ].all?(&:present?)

Rails.application.config.middleware.use OmniAuth::Builder do
  provider :twitter2, Rails.configuration.x.x_login_configured ? client_id : nil, client_secret,
    scope: login_scope,
    callback_url: callback_url,
    setup: ->(env) {
      strategy = env["omniauth.strategy"]
      request = Rack::Request.new(env)
      connect_token = request.params["connect_token"].presence
      strategy.options[:scope] = SocialAccountConnectionToken.valid?(connect_token) ? posting_scope : login_scope
    }
end
