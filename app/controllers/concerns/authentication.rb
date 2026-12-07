module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :set_current_user
    before_action :require_authentication
    helper_method :current_user, :logged_in?
  end

  def current_user = Current.user
  def logged_in? = current_user.present?

  private

  def set_current_user
    session_id = cookies.signed[:session_id]
    if session_id.present?
      login_session = Session.active.includes(:user).find_by(id: session_id)
      if login_session
        refresh_session_if_needed(login_session)
        Current.session = login_session
        Current.user = login_session.user
        return
      end

      cookies.delete(:session_id)
    end

    Current.session = nil
    Current.user = nil
  end

  def start_session_for(user)
    login_session = user.sessions.create!(ip_address: request.remote_ip, user_agent: request.user_agent)
    write_session_cookie(login_session)
    Current.session = login_session
    Current.user = user
  end

  def refresh_session_if_needed(login_session)
    return unless login_session.refresh_due?

    login_session.touch
    write_session_cookie(login_session)
  end

  def write_session_cookie(login_session)
    cookies.signed[:session_id] = {
      value: login_session.id,
      expires: Session::TTL.from_now,
      httponly: true,
      same_site: :lax,
      secure: Rails.env.production?
    }
  end

  def require_authentication
    return if current_user

    session[:return_to] = request.fullpath if request.get? && !request.path.start_with?("/login", "/auth")
    redirect_to login_path, alert: I18n.t("authentication.login_required")
  end
end
