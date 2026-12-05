class PostsController < ApplicationController
  before_action :set_project
  before_action :ensure_member
  before_action :set_post, only: %i[show update destroy publish schedule cancel_schedule]

  def create
    @post = @project.posts.new(post_params.merge(author: current_user))
    if @post.save
      redirect_to project_path(@project), notice: t("posts.create.success")
    else
      @posts = @project.posts.includes(:tags, :author).order(created_at: :desc)
      @memberships = @project.memberships.includes(:user).order(:created_at)
      @tags = @project.tags.order(:name)
      @invitation = @project.invitations.new
      render "projects/show", status: :unprocessable_entity
    end
  end

  def show
    @proofreadings = @post.proofreadings.order(created_at: :desc)
  end

  def update
    if @post.update(post_params)
      redirect_to project_post_path(@project, @post), notice: t("posts.update.success")
    else
      @proofreadings = @post.proofreadings.order(created_at: :desc)
      render :show, status: :unprocessable_entity
    end
  end

  def destroy
    @post.destroy!
    redirect_to project_path(@project), notice: t("posts.destroy.success"), status: :see_other
  end

  def publish
    unless @project.social_account
      return redirect_to project_post_path(@project, @post), alert: t("posts.publish.errors.unlinked")
    end

    return redirect_to project_post_path(@project, @post), alert: t("posts.publish.failed") unless @post.claim_for_publishing!

    @post.reload
    @post.update!(publisher: current_user)
    if PostPublisher.new(@post).call
      redirect_to project_post_path(@project, @post), notice: t("posts.publish.success", username: @project.social_account.username)
    else
      redirect_to project_post_path(@project, @post), alert: @post.reload.error_message.presence || t("posts.publish.failed")
    end
  end

  def schedule
    @post.schedule!(at: post_params[:scheduled_at], by: current_user)
    PublishPostJob.set(wait_until: @post.scheduled_at).perform_later(@post, scheduled_at: @post.scheduled_at)
    redirect_to project_post_path(@project, @post), notice: t("posts.schedule.success")
  rescue ActiveRecord::RecordInvalid => error
    @proofreadings = @post.proofreadings.order(created_at: :desc)
    flash.now[:alert] = error.record.errors.full_messages.to_sentence
    render :show, status: :unprocessable_entity
  end

  def cancel_schedule
    @post.cancel_schedule!
    redirect_to project_post_path(@project, @post), notice: t("posts.schedule.cancel_success")
  end

  private

  def set_project
    @project = Project.find(params[:project_id])
  end

  def set_post
    @post = @project.posts.find(params[:id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: t("posts.errors.not_member")
  end

  def post_params
    params.fetch(:post, ActionController::Parameters.new).permit(:title, :body, :assignee_id, :scheduled_at, :tag_list)
  end
end
