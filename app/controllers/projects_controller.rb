class ProjectsController < ApplicationController
  before_action :set_project, only: :show
  before_action :ensure_member, only: :show

  def index
    @projects = current_user.projects.active.order(:name)
  end

  def new
    @project = Project.new
  end

  def create
    @project = Project.new(project_params.merge(creator: current_user))
    if @project.save
      redirect_to project_path(@project), notice: "プロジェクトを作成しました。"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @posts = @project.posts.includes(:tags, :author).order(created_at: :desc)
    if params[:tag].present?
      @posts = @posts.joins(:tags).where(tags: { name: params[:tag] })
    end
    if params[:status].present? && Post.statuses.key?(params[:status])
      @posts = @posts.where(status: params[:status])
    end
    @post = @project.posts.new
    @memberships = @project.memberships.includes(:user).order(:created_at)
    @tags = @project.tags.order(:name)
  end

  private

  def set_project
    @project = Project.find(params[:id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: "このプロジェクトのメンバーではありません。"
  end

  def project_params
    params.require(:project).permit(:name, :description)
  end
end
