require "uri"

class DraftMessageAssistant
  class ValidationError < StandardError; end

  MAX_EVENT_NAME_LENGTH = 200
  MAX_VENUE_LENGTH = 500
  MAX_SUMMARY_LENGTH = 5000
  MAX_URL_LENGTH = 2048
  MAX_AUDIENCE_LENGTH = 500
  MAX_ORGANIZER_LENGTH = 200
  MAX_BULLET_COUNT = 20
  MAX_BULLET_LENGTH = 200
  MAX_DRAFT_MESSAGE_LENGTH = 5000
  MAX_STYLE_INSTRUCTION_LENGTH = 500
  MAX_ADDITIONAL_INSTRUCTION_LENGTH = 500
  CANDIDATE_COUNT_RANGE = (1..5)
  STYLE_PRESETS_CACHE_KEY = "message_api/style_presets/v1"
  STYLE_PRESETS_CACHE_TTL = 10.minutes

  class << self
    def style_presets(client: MessageApi.client)
      return MessageApi::DEFAULT_STYLE_PRESETS unless MessageApi.configured?
      return client.style_presets if MessageApi.mock_mode? || client != MessageApi.client

      Rails.cache.fetch(STYLE_PRESETS_CACHE_KEY, expires_in: STYLE_PRESETS_CACHE_TTL) do
        client.style_presets
      end
    rescue MessageApi::Error => error
      Rails.logger.warn("[DraftMessageAssistant] Failed to fetch style presets: #{error.error_code} #{error.message}")
      MessageApi::DEFAULT_STYLE_PRESETS
    end

    def format_api_error(error)
      case error
      when MessageApi::ConfigurationError
        [ I18n.t("draft_assistant.errors.not_configured"), :service_unavailable ]
      when MessageApi::QuotaExceededError
        message = if error.quota_reset_at
          reset_text = error.quota_reset_at.in_time_zone.strftime("%m/%d %H:%M")
          I18n.t("draft_assistant.errors.quota_exceeded_with_reset", reset_at: reset_text)
        else
          I18n.t("draft_assistant.errors.quota_exceeded")
        end
        [ message, :too_many_requests ]
      when MessageApi::RateLimitError
        [ I18n.t("draft_assistant.errors.rate_limited"), :too_many_requests ]
      when MessageApi::AuthenticationError, MessageApi::ForbiddenError
        [ I18n.t("draft_assistant.errors.auth_failed"), :bad_gateway ]
      when MessageApi::UnprocessableEntityError
        key = case error.error_code
        when "length_limit_unmet" then "draft_assistant.errors.length_limit_unmet"
        when "no_new_candidate" then "draft_assistant.errors.no_new_candidate"
        else "draft_assistant.errors.unprocessable"
        end
        [ I18n.t(key, detail: error.message), :unprocessable_entity ]
      when MessageApi::InvalidRequestError
        detail = format_field_errors(error)
        [ I18n.t("draft_assistant.errors.invalid_request", detail: detail), :unprocessable_entity ]
      when MessageApi::PayloadTooLargeError
        [ I18n.t("draft_assistant.errors.request_too_large"), :unprocessable_entity ]
      when MessageApi::NotFoundError
        [ I18n.t("draft_assistant.errors.not_found"), :not_found ]
      when MessageApi::ConflictError
        [ I18n.t("draft_assistant.errors.conflict", detail: error.message), :conflict ]
      when MessageApi::TimeoutError
        [ I18n.t("draft_assistant.errors.timeout"), :gateway_timeout ]
      else
        [ I18n.t("draft_assistant.errors.server_error"), :bad_gateway ]
      end
    end

    private

    def format_field_errors(error)
      entries = Array(error.errors).filter_map do |item|
        next unless item.is_a?(Hash)

        field = item["field"].presence
        reason = item["reason"].presence
        [ field, reason ].compact.join(": ").presence
      end
      entries.any? ? entries.join(" / ") : error.message
    end
  end

  def initialize(project:, user:, client: MessageApi.client, correlation_id: nil)
    @project = project
    @user = user
    @client = client
    @correlation_id = correlation_id.presence || "tewaketter-p#{project.id}-u#{user.id}"
  end

  def generate(params)
    mode = params[:generation_mode].to_s.presence || "generate"
    case mode
    when "generate"
      generate_from_event(params)
    when "from_bullets"
      generate_from_bullets(params)
    else
      raise ValidationError, I18n.t("draft_assistant.errors.invalid_generation_mode")
    end
  end

  def proofread(params)
    draft_message = params[:draft_message].to_s.strip
    raise ValidationError, I18n.t("draft_assistant.errors.draft_message_required") if draft_message.blank?
    if draft_message.length > MAX_DRAFT_MESSAGE_LENGTH
      raise ValidationError, I18n.t("draft_assistant.errors.draft_message_too_long", max: MAX_DRAFT_MESSAGE_LENGTH)
    end

    level = params[:proofread_level].to_s.presence || "standard"
    unless MessageApi::PROOFREAD_LEVELS.include?(level)
      raise ValidationError, I18n.t("draft_assistant.errors.invalid_proofread_level")
    end

    event_info = if ActiveModel::Type::Boolean.new.cast(params[:use_project_event_info])
      project_event_info
    end

    result = @client.proofread(
      owner_id: owner_id,
      platform: MessageApi::DEFAULT_PLATFORM,
      draft_message: draft_message,
      proofread_level: level,
      event_info: event_info,
      style_preset_id: extract_style_preset_id(params),
      style_parameters: extract_style_parameters(params),
      style_instruction: extract_style_instruction(params),
      correlation_id: @correlation_id
    )

    serialize_result(result)
  end

  def regenerate(params)
    job_id = params[:job_id].to_s.strip
    raise ValidationError, I18n.t("draft_assistant.errors.job_id_required") if job_id.blank?

    instruction = params[:additional_instruction].to_s.strip
    raise ValidationError, I18n.t("draft_assistant.errors.additional_instruction_required") if instruction.blank?
    if instruction.length > MAX_ADDITIONAL_INSTRUCTION_LENGTH
      raise ValidationError, I18n.t("draft_assistant.errors.additional_instruction_too_long", max: MAX_ADDITIONAL_INSTRUCTION_LENGTH)
    end

    candidate_id = params[:candidate_id].to_s.strip.presence
    candidate_count = extract_candidate_count(params[:candidate_count], default: 2)

    result = @client.regenerate(
      job_id: job_id,
      owner_id: owner_id,
      additional_instruction: instruction,
      candidate_id: candidate_id,
      candidate_count: candidate_count,
      style_parameters: extract_style_parameters(params),
      correlation_id: @correlation_id
    )

    serialize_result(result)
  end

  private

  def owner_id
    "tewaketter-project-#{@project.id}"
  end

  def event_ref
    "project-#{@project.id}"
  end

  def generate_from_event(params)
    event_info = build_event_info(params)
    candidate_count = extract_candidate_count(params[:candidate_count], default: 3)

    result = @client.generate(
      owner_id: owner_id,
      platform: MessageApi::DEFAULT_PLATFORM,
      event_info: event_info,
      candidate_count: candidate_count,
      style_preset_id: extract_style_preset_id(params),
      style_parameters: extract_style_parameters(params),
      style_instruction: extract_style_instruction(params),
      correlation_id: @correlation_id
    )

    serialize_result(result)
  end

  def generate_from_bullets(params)
    bullets = extract_bullet_points(params[:bullet_points])
    candidate_count = extract_candidate_count(params[:candidate_count], default: 3)
    event_info = ActiveModel::Type::Boolean.new.cast(params[:use_project_event_info]) ? project_event_info : {
      event_ref: event_ref,
      event_name: @project.name.to_s.truncate(MAX_EVENT_NAME_LENGTH, omission: "")
    }

    result = @client.generate_from_bullets(
      owner_id: owner_id,
      platform: MessageApi::DEFAULT_PLATFORM,
      bullet_points: bullets,
      event_info: event_info,
      candidate_count: candidate_count,
      style_preset_id: extract_style_preset_id(params),
      style_parameters: extract_style_parameters(params),
      style_instruction: extract_style_instruction(params),
      correlation_id: @correlation_id
    )

    serialize_result(result, bullet_points: bullets)
  end

  def build_event_info(params)
    event_name = params[:event_name].to_s.strip
    raise ValidationError, I18n.t("draft_assistant.errors.event_name_required") if event_name.blank?
    validate_max_length!(event_name, MAX_EVENT_NAME_LENGTH, :event_name)

    starts_at = parse_datetime_iso8601(params[:starts_at], :starts_at)
    ends_at = parse_datetime_iso8601(params[:ends_at], :ends_at)
    if starts_at && ends_at && Time.iso8601(ends_at) < Time.iso8601(starts_at)
      raise ValidationError, I18n.t("draft_assistant.errors.ends_at_before_starts_at")
    end

    venue = params[:venue].to_s.strip.presence
    validate_max_length!(venue, MAX_VENUE_LENGTH, :venue) if venue

    summary = params[:summary].to_s.strip.presence
    validate_max_length!(summary, MAX_SUMMARY_LENGTH, :summary) if summary

    url = params[:url].to_s.strip.presence
    validate_url!(url) if url

    audience = params[:audience].to_s.strip.presence
    validate_max_length!(audience, MAX_AUDIENCE_LENGTH, :audience) if audience

    organizer = params[:organizer].to_s.strip.presence
    validate_max_length!(organizer, MAX_ORGANIZER_LENGTH, :organizer) if organizer

    {
      event_ref: event_ref,
      event_name: event_name,
      starts_at: starts_at,
      ends_at: ends_at,
      venue: venue,
      summary: summary,
      url: url,
      audience: audience,
      organizer: organizer
    }.compact
  end

  def project_event_info
    summary = [ @project.summary, @project.description ].map(&:presence).compact.join("\n").presence
    {
      event_ref: event_ref,
      event_name: @project.name.to_s.truncate(MAX_EVENT_NAME_LENGTH, omission: ""),
      summary: summary&.truncate(MAX_SUMMARY_LENGTH, omission: ""),
      url: @project.related_url.presence
    }.compact
  end

  def extract_bullet_points(raw)
    lines = case raw
    when Array
      raw.map(&:to_s)
    else
      raw.to_s.lines
    end

    bullets = lines.map { |line| line.strip.sub(/\A[・•\-\*]\s*/, "") }.reject(&:blank?)
    raise ValidationError, I18n.t("draft_assistant.errors.bullet_points_required") if bullets.empty?
    if bullets.size > MAX_BULLET_COUNT
      raise ValidationError, I18n.t("draft_assistant.errors.too_many_bullet_points", max: MAX_BULLET_COUNT)
    end

    if bullets.any? { |item| item.length > MAX_BULLET_LENGTH }
      raise ValidationError, I18n.t("draft_assistant.errors.bullet_point_too_long", max: MAX_BULLET_LENGTH)
    end

    bullets
  end

  def extract_candidate_count(raw, default:)
    return default if raw.blank?

    count = Integer(raw.to_s.strip, 10)
    unless CANDIDATE_COUNT_RANGE.cover?(count)
      raise ValidationError, I18n.t("draft_assistant.errors.invalid_candidate_count")
    end

    count
  rescue ArgumentError
    raise ValidationError, I18n.t("draft_assistant.errors.invalid_candidate_count")
  end

  def extract_style_preset_id(params)
    params[:style_preset_id].to_s.strip.presence
  end

  def extract_style_instruction(params)
    instruction = params[:style_instruction].to_s.strip.presence
    if instruction && instruction.length > MAX_STYLE_INSTRUCTION_LENGTH
      raise ValidationError, I18n.t("draft_assistant.errors.style_instruction_too_long", max: MAX_STYLE_INSTRUCTION_LENGTH)
    end

    instruction
  end

  def extract_style_parameters(params)
    raw = params[:style_parameters]
    return nil unless raw.is_a?(Hash) || raw.is_a?(ActionController::Parameters)

    result = {}
    tone = raw[:tone].to_s.strip.presence
    writing_style = raw[:writing_style].to_s.strip.presence
    length = raw[:length].to_s.strip.presence
    emoji_amount = raw[:emoji_amount].to_s.strip.presence
    output_language = raw[:output_language].to_s.strip.presence
    hashtag_count = raw[:hashtag_count].to_s.strip.presence

    result[:tone] = validate_inclusion!(tone, MessageApi::TONES, :tone) if tone
    result[:writing_style] = validate_inclusion!(writing_style, MessageApi::WRITING_STYLES, :writing_style) if writing_style
    result[:length] = validate_inclusion!(length, MessageApi::LENGTHS, :length) if length
    result[:emoji_amount] = validate_inclusion!(emoji_amount, MessageApi::EMOJI_AMOUNTS, :emoji_amount) if emoji_amount
    result[:output_language] = validate_inclusion!(output_language, MessageApi::OUTPUT_LANGUAGES, :output_language) if output_language

    if hashtag_count
      parsed_count = Integer(hashtag_count, 10)
      raise ValidationError, I18n.t("draft_assistant.errors.invalid_hashtag_count") if parsed_count.negative?

      result[:hashtag_count] = parsed_count
    end

    result.empty? ? nil : result
  rescue ArgumentError
    raise ValidationError, I18n.t("draft_assistant.errors.invalid_hashtag_count")
  end

  def validate_inclusion!(value, allowed, field)
    return value if allowed.include?(value)

    raise ValidationError, I18n.t("draft_assistant.errors.invalid_style_option", field: field)
  end

  def validate_max_length!(value, max, field)
    return if value.length <= max

    raise ValidationError, I18n.t("draft_assistant.errors.field_too_long", field: I18n.t("draft_assistant.fields.#{field}"), max: max)
  end

  def validate_url!(url)
    validate_max_length!(url, MAX_URL_LENGTH, :url)
    uri = URI.parse(url)
    unless (uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)) && uri.host.present?
      raise ValidationError, I18n.t("draft_assistant.errors.invalid_url")
    end
  rescue URI::InvalidURIError
    raise ValidationError, I18n.t("draft_assistant.errors.invalid_url")
  end

  def parse_datetime_iso8601(raw, field)
    text = raw.to_s.strip
    return nil if text.blank?

    parsed = Time.zone.parse(text)
    raise ValidationError, I18n.t("draft_assistant.errors.invalid_datetime", field: I18n.t("draft_assistant.fields.#{field}")) unless parsed

    parsed.in_time_zone.iso8601
  rescue ArgumentError
    raise ValidationError, I18n.t("draft_assistant.errors.invalid_datetime", field: I18n.t("draft_assistant.fields.#{field}"))
  end

  def serialize_result(result, bullet_points: nil)
    {
      job_id: result.job_id,
      parent_job_id: result.parent_job_id,
      status: result.status,
      generation_mode: result.generation_mode,
      platform: result.platform,
      proofread_level: result.proofread_level,
      style_parameters: result.style_parameters,
      warnings: serialize_warnings(result.warnings),
      candidates: result.candidates.map do |candidate|
        {
          candidate_id: candidate.candidate_id,
          body: candidate.body,
          hashtags: candidate.hashtags,
          length: candidate.length,
          warnings: serialize_warnings(candidate.warnings),
          bullet_reflections: serialize_bullet_reflections(candidate.bullet_reflections, bullet_points),
          changes: serialize_changes(candidate.changes)
        }
      end
    }
  end

  def serialize_warnings(warnings)
    Array(warnings).map do |warning|
      {
        kind: warning.kind,
        message: warning.message,
        details: warning.details,
        consistency: warning.consistency && {
          kind: warning.consistency.kind,
          event_field: warning.consistency.event_field,
          event_values: warning.consistency.event_values,
          value_type: warning.consistency.value_type,
          matched_text: warning.consistency.matched_text
        }
      }
    end
  end

  def serialize_bullet_reflections(reflections, bullet_points)
    return nil if reflections.nil?

    reflections.map do |reflection|
      {
        index: reflection.index,
        status: reflection.status,
        text: bullet_points ? bullet_points[reflection.index - 1] : nil
      }
    end
  end

  def serialize_changes(changes)
    return nil if changes.nil?

    changes.map do |change|
      {
        before: change.before,
        after: change.after,
        start: change.start,
        end: change.end,
        kind: change.kind,
        reason: change.reason
      }
    end
  end
end
