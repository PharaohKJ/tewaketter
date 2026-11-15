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
      redirect_to project_post_path(@project, @post), notice: "モックAI校正を開始しました。"
    else
      redirect_to project_post_path(@project, @post), alert: @proofreading.errors.full_messages.to_sentence
    end
  end

  def apply
    @proofreading = @post.proofreadings.find(params[:proofreading_id])
    @proofreading.apply!
    redirect_to project_post_path(@project, @post), notice: "校正案を反映しました。"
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

    redirect_to projects_path, alert: "このプロジェクトのメンバーではありません。"
  end

  def proofreading_params
    params.require(:proofreading).permit(:mode, :instruction)
  end
end
