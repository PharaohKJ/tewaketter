class ProjectDiscordSettingsController < ApplicationController
  before_action :set_project
  before_action :ensure_member
  before_action :ensure_admin

  def show
    @integration = @project.discord_integration || @project.chat_integrations.new(provider: :discord)
  end

  def update
    @integration = @project.discord_integration || @project.chat_integrations.new(provider: :discord)
    attributes = integration_params.to_h
    if @integration.persisted? && attributes["webhook_url"].blank?
      attributes.delete("webhook_url")
    end

    if @integration.update(attributes)
      redirect_to project_discord_setting_path(@project), notice: t("chat_integrations.discord.update.success")
    else
      render :show, status: :unprocessable_entity
    end
  end

  def test
    @integration = @project.discord_integration
    unless @integration
      return redirect_to project_discord_setting_path(@project), alert: t("chat_integrations.discord.test.not_configured")
    end

    ChatNotifications::Notifier.send_test!(@integration, actor: current_user)
    redirect_to project_discord_setting_path(@project), notice: t("chat_integrations.discord.test.success")
  rescue ChatNotifications::Error => error
    redirect_to project_discord_setting_path(@project), alert: t("chat_integrations.discord.test.failure", detail: error.message)
  end

  def destroy
    @project.discord_integration&.destroy!
    redirect_to project_discord_setting_path(@project), notice: t("chat_integrations.discord.destroy.success"), status: :see_other
  end

  private

  def set_project
    @project = Project.find(params[:project_id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: t("projects.errors.not_member")
  end

  def ensure_admin
    return if @project.admin?(current_user)

    redirect_to project_path(@project), alert: t("projects.errors.admin_required")
  end

  def integration_params
    params.require(:chat_integration).permit(
      :webhook_url,
      :enabled,
      :notify_on_post_created,
      :notify_on_post_scheduled,
      :notify_on_post_published,
      :notify_on_post_failed,
      :notify_on_review_ng,
      :notify_on_review_expired
    )
  end
end
