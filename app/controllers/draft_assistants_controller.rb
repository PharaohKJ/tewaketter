class DraftAssistantsController < ApplicationController
  before_action :set_project
  before_action :ensure_member

  def generate
    result = assistant.generate(generate_params)
    render json: { ok: true, result: result }
  rescue DraftMessageAssistant::ValidationError => error
    render json: { ok: false, error: error.message }, status: :unprocessable_entity
  rescue MessageApi::Error => error
    render_api_error(error)
  end

  def proofread
    result = assistant.proofread(proofread_params)
    render json: { ok: true, result: result }
  rescue DraftMessageAssistant::ValidationError => error
    render json: { ok: false, error: error.message }, status: :unprocessable_entity
  rescue MessageApi::Error => error
    render_api_error(error)
  end

  def regenerate
    result = assistant.regenerate(regenerate_params)
    render json: { ok: true, result: result }
  rescue DraftMessageAssistant::ValidationError => error
    render json: { ok: false, error: error.message }, status: :unprocessable_entity
  rescue MessageApi::Error => error
    render_api_error(error)
  end

  private

  def require_authentication
    return if current_user

    render json: { ok: false, error: t("authentication.login_required") }, status: :unauthorized
  end

  def set_project
    @project = Project.find(params[:project_id])
  end

  def ensure_member
    return if @project.member?(current_user)

    render json: { ok: false, error: t("posts.errors.not_member") }, status: :forbidden
  end

  def assistant
    DraftMessageAssistant.new(
      project: @project,
      user: current_user,
      correlation_id: correlation_id
    )
  end

  def correlation_id
    suffix = request.request_id.to_s.gsub(/[^A-Za-z0-9\-_]/, "").first(24)
    [ "tewaketter", "p#{@project.id}", "u#{current_user.id}", suffix.presence ].compact.join("-")
  end

  def generate_params
    assistant_params = params.fetch(:assistant, ActionController::Parameters.new)
    bullet_rule = assistant_params[:bullet_points].is_a?(Array) ? { bullet_points: [] } : :bullet_points
    assistant_params.permit(
      :generation_mode,
      :event_id,
      :announcement_instruction,
      :hashtag_mode,
      :use_project_event_info,
      :candidate_count,
      :style_preset_id,
      :style_instruction,
      bullet_rule,
      style_parameters: %i[tone writing_style length emoji_amount hashtag_count output_language]
    )
  end

  def proofread_params
    params.fetch(:assistant, ActionController::Parameters.new).permit(
      :draft_message,
      :proofread_level,
      :event_id,
      :use_project_event_info,
      :style_preset_id,
      :style_instruction,
      style_parameters: %i[tone writing_style length emoji_amount hashtag_count output_language]
    )
  end

  def regenerate_params
    params.fetch(:assistant, ActionController::Parameters.new).permit(
      :job_id,
      :candidate_id,
      :generation_mode,
      :event_id,
      :use_project_event_info,
      :hashtag_mode,
      :source_hashtag_mode,
      :style_preset_id,
      :additional_instruction,
      :candidate_count,
      style_parameters: %i[tone writing_style length emoji_amount hashtag_count output_language]
    )
  end

  def render_api_error(error)
    Rails.logger.warn(
      "[DraftAssistantsController] MessageApi error status=#{error.status} code=#{error.error_code} job_id=#{error.job_id} retryable=#{error.retryable?}"
    )
    message, http_status = DraftMessageAssistant.format_api_error(error)
    render json: { ok: false, error: message, error_code: error.error_code }, status: http_status
  end
end
