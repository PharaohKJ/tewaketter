class InvitationsController < ApplicationController
  skip_before_action :require_authentication, only: :show
  before_action :set_project, only: %i[new create destroy]
  before_action :ensure_member, only: %i[new create destroy]
  before_action :ensure_admin, only: %i[new create destroy]

  def new
    @invitation = @project.invitations.new
    @pending_invitations = @project.invitations.pending.order(created_at: :desc)
  end

  def create
    submitted = params.require(:invitation)
    @invitation = @project.invitations.new(invitation_params(submitted).merge(inviter: current_user))
    @invitation.role = submitted[:role] if submitted.key?(:role)
    if @invitation.save
      redirect_to new_project_invitation_path(@project), notice: t("invitations.create.success")
    else
      @pending_invitations = @project.invitations.pending.order(created_at: :desc)
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @invitation = Invitation.includes(:project).find_by!(token: params[:token])
  end

  def accept
    @invitation = Invitation.find_by!(token: params[:token])
    if @invitation.project.member?(current_user)
      return redirect_to project_path(@invitation.project), notice: t("invitations.accept.already_member")
    end

    @invitation.accept!(current_user)
    redirect_to project_path(@invitation.project), notice: t("invitations.accept.success")
  rescue ActiveRecord::RecordInvalid => error
    redirect_to invite_path(params[:token]), alert: error.record.errors.full_messages.to_sentence
  end

  def destroy
    @invitation = @project.invitations.find(params[:id])
    @invitation.revoke!
    redirect_to new_project_invitation_path(@project), notice: t("invitations.destroy.success"), status: :see_other
  end

  private

  def set_project
    @project = Project.find(params[:project_id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: t("invitations.errors.not_member")
  end

  def ensure_admin
    return if @project.admin?(current_user)

    redirect_to project_path(@project), alert: t("invitations.errors.admin_required")
  end

  def invitation_params(submitted)
    attributes = submitted.permit(:invitee_username, :recipient_handle, :expires_at)
    attributes[:invitee_username] = attributes.delete(:recipient_handle) if attributes.key?(:recipient_handle)
    attributes
  end
end
