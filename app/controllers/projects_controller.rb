class ProjectsController < ApplicationController
  before_action :set_project, only: %i[show edit update]
  before_action :ensure_member, only: :show
  before_action :ensure_admin, only: %i[edit update]

  def index
    @projects = current_user.projects.active.with_attached_image.includes(:social_account).order(:name)
  end

  def new
    @project = Project.new
    @project.related_urls.build
  end

  def create
    @project = Project.new(project_params.merge(creator: current_user))
    if @project.save
      redirect_to project_path(@project), notice: t("projects.create.success")
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @posts = @project.posts.includes(:tags, :author, post_reviews: :user).with_attached_images.order(created_at: :desc)
    if params[:tag].present?
      @posts = @posts.joins(:tags).where(tags: { name: params[:tag] })
    end
    if params[:status].present? && Post.statuses.key?(params[:status])
      @posts = @posts.where(status: params[:status])
    end
    @post = @project.posts.new
    @memberships = @project.memberships.includes(:user).order(:created_at)
    @tags = @project.tags.order(:name)
    @message_style_presets = DraftMessageAssistant.style_presets
  end

  def edit
    @project.related_urls.build if @project.related_urls.empty?
  end

  def update
    if @project.update(project_params)
      redirect_to project_path(@project), notice: t("projects.update.success")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private

  def set_project
    @project = Project.find(params[:id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: t("projects.errors.not_member")
  end

  def ensure_admin
    return if @project.admin?(current_user)

    redirect_to project_path(@project), alert: t("projects.errors.admin_required")
  end

  def project_params
    params.require(:project).permit(
      :name,
      :description,
      :summary,
      :hashtags,
      :starts_at,
      :ends_at,
      :venue,
      :organizer,
      :audience,
      :image,
      :remove_image,
      related_urls_attributes: %i[id label url position _destroy]
    )
  end
end
