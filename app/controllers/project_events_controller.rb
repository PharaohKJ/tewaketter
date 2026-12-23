class ProjectEventsController < ApplicationController
  before_action :set_project
  before_action :ensure_member
  before_action :set_event, only: %i[edit update destroy]

  def index
    @events = @project.events.ordered
  end

  def new
    @event = @project.events.new
  end

  def create
    @event = @project.events.new(event_params)
    if @event.save
      redirect_to project_path(@project), notice: t("project_events.create.success")
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @event.update(event_params)
      redirect_to project_path(@project), notice: t("project_events.update.success")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @event.destroy!
    redirect_to project_path(@project), notice: t("project_events.destroy.success"), status: :see_other
  end

  private

  def set_project
    @project = Project.find(params[:project_id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: t("projects.errors.not_member")
  end

  def set_event
    @event = @project.events.find(params[:id])
  end

  def event_params
    params.require(:project_event).permit(
      :name,
      :description,
      :starts_at,
      :ends_at,
      :schedule_tentative,
      :venue,
      :organizer,
      :audience,
      :url,
      :hashtags
    )
  end
end
