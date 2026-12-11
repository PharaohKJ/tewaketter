class PostReviewsController < ApplicationController
  before_action :set_post
  before_action :ensure_member

  def create
    @post.with_review_lock do
      @post.reload
      review = @post.post_reviews.find_or_initialize_by(user: current_user)
      review.update!(decision: params[:decision])
    end
    redirect_to project_post_path(@project, @post), notice: t("posts.reviews.saved")
  rescue ActiveRecord::RecordInvalid, ArgumentError
    redirect_to project_post_path(@project, @post), alert: t("posts.reviews.invalid")
  end

  private

  def set_post
    @project = Project.find(params[:project_id])
    @post = @project.posts.find(params[:post_id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: t("posts.errors.not_member")
  end
end