class ProofreadingsController < ApplicationController
  before_action :set_post
  before_action :ensure_member

  def create
    @proofreading = @post.proofreadings.new(
      requester: current_user,
      source_body: @post.body,
      mode: proofreading_params[:mode],
      instruction: proofreading_params[:instruction]
    )
    if @proofreading.save
      ProofreadJob.perform_later(@proofreading)
      redirect_to project_post_path(@project, @post), notice: t("proofreadings.create.success")
    else
      redirect_to project_post_path(@project, @post), alert: @proofreading.errors.full_messages.to_sentence
    end
  end

  def apply
    @proofreading = @post.proofreadings.find(params[:proofreading_id])
    @proofreading.apply!
    redirect_to project_post_path(@project, @post), notice: t("proofreadings.apply.success")
  rescue ActiveRecord::RecordInvalid => error
    redirect_to project_post_path(@project, @post), alert: error.record.errors.full_messages.to_sentence
  end

  private

  def set_post
    @project = Project.find(params[:project_id])
    @post = @project.posts.find(params[:post_id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: t("proofreadings.errors.not_member")
  end

  def proofreading_params
    params.require(:proofreading).permit(:mode, :instruction)
  end
end
