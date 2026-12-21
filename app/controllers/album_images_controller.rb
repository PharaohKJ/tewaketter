class AlbumImagesController < ApplicationController
  before_action :set_project
  before_action :ensure_member
  before_action :set_album_image, only: %i[edit update destroy]

  def index
    @album_image = @project.album_images.new
    load_album_images
  end

  def create
    @album_image = @project.album_images.new(album_image_params)
    if @album_image.save
      redirect_to project_album_images_path(@project), notice: t("album_images.created")
    else
      load_album_images
      render :index, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @album_image.update(album_image_params)
      redirect_to project_album_images_path(@project), notice: t("album_images.updated")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @album_image.destroy!
    redirect_to project_album_images_path(@project), notice: t("album_images.deleted"), status: :see_other
  end

  private

  def set_project
    @project = Project.find(params[:project_id])
  end

  def ensure_member
    return if @project.member?(current_user)

    redirect_to projects_path, alert: t("projects.errors.not_member")
  end

  def set_album_image
    @album_image = @project.album_images.find(params[:id])
  end

  def load_album_images
    @album_images = @project.album_images.with_attached_image.order(created_at: :desc)
  end

  def album_image_params
    permitted = params.require(:album_image).permit(:title, :image)
    if permitted[:image].present? && !permitted[:image].is_a?(ActionDispatch::Http::UploadedFile)
      raise ActionController::BadRequest, "Invalid image upload"
    end
    permitted.delete(:image) if permitted[:image].blank?
    permitted
  end
end
