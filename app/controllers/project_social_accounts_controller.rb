class ProjectSocialAccountsController < ApplicationController
  before_action :set_project
  before_action :ensure_member
  before_action :ensure_admin

  def destroy
    social_account = @project.social_account
    ActiveRecord::Base.transaction do
      @project.update!(social_account: nil)
      social_account.destroy! if social_account && social_account.projects.reload.none?
    end

    redirect_to project_path(@project), notice: t("social_accounts.destroy.success"), status: :see_other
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
end
