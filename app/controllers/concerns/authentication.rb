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
    Current.session = Session.includes(:user).find_by(id: cookies.signed[:session_id])
    Current.user = Current.session&.user
  end

  def require_authentication
    return if current_user

    session[:return_to] = request.fullpath if request.get? && !request.path.start_with?("/login", "/auth")
    redirect_to login_path, alert: I18n.t("authentication.login_required")
  end
end
