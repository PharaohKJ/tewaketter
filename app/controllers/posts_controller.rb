class PostsController < ApplicationController
  before_action :set_project
  before_action :ensure_member
  before_action :set_post, only: %i[show update destroy publish schedule cancel_schedule]

  def create
    @post = @project.posts.new(post_params.merge(author: current_user))
    if @post.save
      redirect_to project_path(@project), notice: "下書きを作成しました。"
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
      redirect_to project_post_path(@project, @post), notice: "下書きを更新しました。"
    else
      @proofreadings = @post.proofreadings.order(created_at: :desc)
      render :show, status: :unprocessable_entity
    end
  end

  def destroy
    @post.destroy!
    redirect_to project_path(@project), notice: "投稿を削除しました。", status: :see_other
  end

  def publish
    return redirect_to project_post_path(@project, @post), alert: "この投稿は公開できません。" unless @post.claim_for_publishing!

    @post.reload
    body = @post.body
    @post.update!(publisher: current_user)
    @post.mark_published!
    redirect_to "https://x.com/intent/post?text=#{ERB::Util.url_encode(body)}", allow_other_host: true
  end

  def schedule
    @post.schedule!(at: post_params[:scheduled_at], by: current_user)
    PublishPostJob.set(wait_until: @post.scheduled_at).perform_later(@post, scheduled_at: @post.scheduled_at)
    redirect_to project_post_path(@project, @post), notice: "予約しました。実際のX投稿ではなく、時刻にモック処理されます。"
  rescue ActiveRecord::RecordInvalid => error
    @proofreadings = @post.proofreadings.order(created_at: :desc)
    flash.now[:alert] = error.record.errors.full_messages.to_sentence
    render :show, status: :unprocessable_entity
  end

  def cancel_schedule
    @post.cancel_schedule!
    redirect_to project_post_path(@project, @post), notice: "予約を取り消しました。"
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

    redirect_to projects_path, alert: "このプロジェクトのメンバーではありません。"
  end

  def post_params
    params.fetch(:post, ActionController::Parameters.new).permit(:title, :body, :assignee_id, :scheduled_at, :tag_list)
  end
end
