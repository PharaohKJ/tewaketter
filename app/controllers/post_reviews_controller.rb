class PostReviewsController < ApplicationController
  before_action :set_post
  before_action :ensure_member

  def create
    saved_review = nil
    @post.with_review_lock do
      @post.reload
      review = @post.post_reviews.find_or_initialize_by(user: current_user)
      review.update!(decision: params[:decision])
      saved_review = review
    end
    if saved_review&.ng?
      ChatNotifications::Notifier.notify(project: @project, event: "review_ng", post: @post, actor: current_user)
    end
    redirect_to redirect_destination, notice: t("posts.reviews.saved")
  rescue ActiveRecord::RecordInvalid, ArgumentError
    redirect_to redirect_destination, alert: t("posts.reviews.invalid")
  end

  private

  def redirect_destination
    if params[:from] == "project"
      filter_params = {}
      filter_params[:tag] = params[:tag] if params[:tag].present?
      filter_params[:status] = params[:status] if params[:status].present?
      project_path(@project, filter_params)
    else
      project_post_path(@project, @post)
    end
  end

  def set_post
    @project = Project.find(params[:project_id])
    @post = @project.posts.find(params[:post_id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: t("posts.errors.not_member")
  end
end
