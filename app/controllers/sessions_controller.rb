class SessionsController < ApplicationController
  skip_before_action :require_authentication
  before_action :ensure_mock_login_enabled, only: :create
  helper_method :mock_login_enabled?

  def new
    session[:return_to] = url_from(params[:return_to]) if params[:return_to].present?
  end

  def create
    username = params[:username].to_s.strip.delete_prefix("@").downcase
    unless username.match?(/\A[a-z0-9_]{1,15}\z/)
      return redirect_to login_path, alert: t("sessions.create.username_invalid")
    end

    user = User.find_or_initialize_by(x_uid: "mock:#{username}")
    user.username = username
    user.name = params[:name].to_s.strip.presence || user.name.presence || username
    user.save!
    login(user)
    return_to = session.delete(:return_to).presence || params[:return_to].presence
    redirect_to url_from(return_to) || projects_path, notice: t("sessions.create.success_mock", username: user.username)
  rescue ActiveRecord::RecordInvalid => error
    redirect_to login_path, alert: error.record.errors.full_messages.to_sentence
  end

  def callback
    connect_token = request.env.dig("omniauth.params", "connect_token").presence
    return connect_social_account(connect_token) if connect_token.present?

    auth = request.env["omniauth.auth"]
    uid = auth&.uid.to_s
    info = auth&.info
    unless auth&.provider == "twitter2" && uid.match?(/\A[0-9]+\z/) && info&.nickname.to_s.match?(/\A[A-Za-z0-9_]{1,15}\z/) && info&.name.present?
      return redirect_to login_path, alert: t("sessions.failure.alert")
    end

    user = User.find_or_initialize_by(x_uid: uid)
    user.assign_attributes(username: info.nickname, name: info.name, avatar_url: info.image)
    user.save!

    return_to = session[:return_to]
    locale = session[:locale]
    reset_session
    session[:locale] = locale
    login(user)
    redirect_to url_from(return_to) || projects_path, notice: t("sessions.create.success")
  rescue ActiveRecord::RecordInvalid
    redirect_to login_path, alert: t("sessions.failure.alert")
  end

  def failure
    origin = url_from(params[:origin])
    origin_path = URI.parse(origin).path if origin.present?
    if logged_in? && origin_path&.start_with?("/projects/")
      redirect_to origin, alert: t("social_accounts.connect.failure")
    else
      redirect_to login_path, alert: t("sessions.failure.alert")
    end
  rescue URI::InvalidURIError
    redirect_to login_path, alert: t("sessions.failure.alert")
  end

  def destroy
    Current.session&.destroy
    cookies.delete(:session_id)
    Current.reset
    redirect_to login_path, notice: t("sessions.destroy.success")
  end

  private

  def login(user)
    login_session = user.sessions.create!(ip_address: request.remote_ip, user_agent: request.user_agent)
    cookies.signed[:session_id] = {
      value: login_session.id,
      httponly: true,
      same_site: :lax,
      secure: Rails.env.production?
    }
    Current.session = login_session
    Current.user = user
  end

  def ensure_mock_login_enabled
    return if mock_login_enabled?

    head :not_found
  end

  def mock_login_enabled?
    Rails.env.development? || Rails.env.test? || ENV["X_LOGIN_MOCK_ENABLED"] == "true"
  end

  def connect_social_account(connect_token)
    payload = SocialAccountConnectionToken.verify(connect_token)
    project = Project.find_by(id: payload[:project_id]) if payload

    unless payload && current_user && current_user.id == payload[:user_id] && project&.admin?(current_user)
      return redirect_after_connection_error(project)
    end

    auth = request.env["omniauth.auth"]
    uid = auth&.uid.to_s
    info = auth&.info
    credentials = auth&.credentials
    access_token = credentials&.token.presence
    unless auth&.provider == "twitter2" && uid.match?(/\A[0-9]+\z/) && info&.nickname.to_s.match?(/\A[A-Za-z0-9_]{1,15}\z/) && access_token
      return redirect_to project_path(project), alert: t("social_accounts.connect.failure")
    end

    social_account = upsert_social_account(uid: uid, info: info, credentials: credentials, access_token: access_token)
    project.update!(social_account: social_account)
    redirect_to project_path(project), notice: t("social_accounts.connect.success", username: social_account.username)
  rescue ActiveRecord::RecordInvalid
    redirect_to(project ? project_path(project) : projects_path, alert: t("social_accounts.connect.failure"))
  end

  def upsert_social_account(uid:, info:, credentials:, access_token:)
    social_account = SocialAccount.find_or_initialize_by(provider: :x, external_uid: uid)
    attributes = {
      username: info.nickname,
      name: info.name.presence || info.nickname,
      avatar_url: info.image,
      access_token: access_token,
      token_expires_at: extract_token_expires_at(credentials),
      connected_by: current_user
    }
    attributes[:refresh_token] = credentials.refresh_token if credentials&.refresh_token.present?

    if social_account.persisted?
      social_account.with_lock { social_account.update!(attributes) }
    else
      social_account.assign_attributes(attributes)
      social_account.save!
    end
    social_account
  end

  def extract_token_expires_at(credentials)
    expires_at = credentials&.expires_at
    return nil if expires_at.blank?

    Time.zone.at(Integer(expires_at))
  rescue ArgumentError, TypeError
    nil
  end

  def redirect_after_connection_error(project)
    if current_user && project&.member?(current_user)
      redirect_to project_path(project), alert: t("projects.errors.admin_required")
    elsif current_user
      redirect_to projects_path, alert: t("social_accounts.connect.failure")
    else
      redirect_to login_path, alert: t("authentication.login_required")
    end
  end
end
