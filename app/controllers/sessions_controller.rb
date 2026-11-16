class SessionsController < ApplicationController
  skip_before_action :require_authentication
  before_action :ensure_mock_login_enabled

  def new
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
    enabled = Rails.env.development? || Rails.env.test? || ENV["X_LOGIN_MOCK_ENABLED"] == "true"
    return if enabled

    head :not_found
  end
end
