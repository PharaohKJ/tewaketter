class PostsController < ApplicationController
  before_action :set_project
  before_action :ensure_member
  before_action :set_post, only: %i[show update destroy publish schedule cancel_schedule]

  def create
    @post = @project.posts.new(author: current_user)
    if save_post
      enqueue_schedule if @post.scheduled?
      ChatNotifications::Notifier.notify(
        project: @project,
        event: @post.scheduled? ? "post_scheduled" : "post_created",
        post: @post,
        actor: current_user
      )
      redirect_to project_path(@project), notice: t("posts.create.success")
    else
      @posts = @project.posts.includes(:tags, :author, post_reviews: :user).with_attached_images.order(created_at: :desc)
      @memberships = @project.memberships.includes(:user).order(:created_at)
      @tags = @project.tags.order(:name)
      @events = @project.events.ordered
      @invitation = @project.invitations.new
      @message_style_presets = DraftMessageAssistant.style_presets
      render "projects/show", status: :unprocessable_entity
    end
  end

  def show
    @proofreadings = @post.proofreadings.order(created_at: :desc)
    @message_style_presets = DraftMessageAssistant.style_presets
  end

  def update
    saved = @post.with_review_lock do
      @post.reload
      save_post
    end
    if saved
      if post_params[:creation_mode].present? && @post.scheduled?
        enqueue_schedule
        ChatNotifications::Notifier.notify(project: @project, event: "post_scheduled", post: @post, actor: current_user)
      end
      redirect_to project_post_path(@project, @post), notice: t("posts.update.success")
    else
      @proofreadings = @post.proofreadings.order(created_at: :desc)
      @message_style_presets = DraftMessageAssistant.style_presets
      render :show, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordInvalid
    @proofreadings = @post.proofreadings.order(created_at: :desc)
    @message_style_presets = DraftMessageAssistant.style_presets
    @post.errors.add(:base, t("posts.errors.not_editable")) if @post.errors.empty?
    render :show, status: :unprocessable_entity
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
    @post.with_review_lock do
      @post.reload
      @post.schedule!(at: post_params[:scheduled_at], by: current_user)
    end
    PublishPostJob.set(wait_until: @post.scheduled_at).perform_later(@post, scheduled_at: @post.scheduled_at)
    ChatNotifications::Notifier.notify(project: @project, event: "post_scheduled", post: @post, actor: current_user)
    redirect_to project_post_path(@project, @post), notice: t("posts.schedule.success")
  rescue ActiveRecord::RecordInvalid => error
    @proofreadings = @post.proofreadings.order(created_at: :desc)
    @message_style_presets = DraftMessageAssistant.style_presets
    flash.now[:alert] = error.record.errors.full_messages.to_sentence
    render :show, status: :unprocessable_entity
  end

  def cancel_schedule
    @post.with_review_lock do
      @post.reload
      @post.cancel_schedule!
    end
    redirect_to project_post_path(@project, @post), notice: t("posts.schedule.cancel_success")
  rescue ActiveRecord::RecordInvalid
    redirect_to project_post_path(@project, @post), alert: t("posts.errors.not_editable")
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
    params.fetch(:post, ActionController::Parameters.new).permit(:title, :body, :assignee_id, :scheduled_at, :tag_list, :creation_mode, :requires_review, :album_selection_present, images: [], remove_image_ids: [], album_image_ids: [])
  end

  def save_post
    attributes = post_params
    mode = attributes.delete(:creation_mode)
    requires_review_param = attributes.delete(:requires_review)
    images = Array(attributes.delete(:images)).reject(&:blank?)
    remove_ids = Array(attributes.delete(:remove_image_ids)).reject(&:blank?).map(&:to_s).uniq
    album_selection_present = attributes.delete(:album_selection_present).present?
    selected_ids = Array(attributes.delete(:album_image_ids)).reject(&:blank?).map(&:to_s).uniq
    attributes.delete(:scheduled_at) if mode.blank? || mode == "draft"

    existing = @post.images.attachments.to_a
    raise ActiveRecord::RecordNotFound unless (remove_ids - existing.map { |attachment| attachment.id.to_s }).empty?
    raise ActionController::BadRequest unless images.all? { |image| image.is_a?(ActionDispatch::Http::UploadedFile) }

    @post.assign_attributes(attributes)
    case mode
    when nil, ""
      # Existing clients update content without changing the schedule.
    when "draft"
      @post.assign_attributes(status: :draft, scheduled_at: nil, requires_review: false, publisher: nil, publishing_path: nil)
    when "scheduled"
      requires_review = ActiveModel::Type::Boolean.new.cast(requires_review_param) || false
      @post.assign_attributes(status: :scheduled, requires_review: requires_review, publisher: current_user, publishing_path: :scheduled)
    when "review_scheduled"
      @post.assign_attributes(status: :scheduled, requires_review: true, publisher: current_user, publishing_path: :scheduled)
    else
      @post.errors.add(:base, t("posts.errors.invalid_mode"))
      return false
    end

    retained = existing.reject { |attachment| remove_ids.include?(attachment.id.to_s) }.map(&:blob)
    if album_selection_present
      album_images = @project.album_images.with_attached_image.to_a
      selections = album_images.filter_map do |image|
        [ "#{image.id}:#{image.image.blob.id}", image.image.blob ] if image.image.attached?
      end.to_h
      unless (selected_ids - selections.keys).empty?
        @post.errors.add(:images, t("posts.images.album_changed"))
        return false
      end

      album_blob_ids = selections.values.map(&:id)
      selected_blobs = selected_ids.map { |id| selections.fetch(id) }
      retained.reject! { |blob| album_blob_ids.include?(blob.id) && selected_blobs.none? { |selected| selected.id == blob.id } }
      selected_blobs.each { |blob| retained << blob unless retained.any? { |current| current.id == blob.id } }
    end

    images_changed = images.any? || retained.map(&:id) != existing.map(&:blob_id)
    if images_changed
      @post.images = retained + images
    end

    return false unless @post.save

    @post.clear_reviews! if images_changed && @post.persisted?
    true
  end

  def enqueue_schedule
    PublishPostJob.set(wait_until: @post.scheduled_at).perform_later(@post, scheduled_at: @post.scheduled_at)
  end
end
