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
  MAX_ANNOUNCEMENT_INSTRUCTION_LENGTH = 500
  MAX_ADDITIONAL_INSTRUCTION_LENGTH = 500
  MAX_EXTRA_FIELDS_COUNT = 20
  MAX_EXTRA_KEY_LENGTH = 100
  MAX_EXTRA_VALUE_LENGTH = 500
  X_MAX_LENGTH = 280
  X_URL_FIXED_LENGTH = 23
  HASHTAG_MODES = %w[registered_only none ai].freeze
  DEFAULT_HASHTAG_MODE = "registered_only"
  JAPANESE_WDAYS = %w[日 月 火 水 木 金 土].freeze
  X_WEIGHT_ONE_RANGES = [
    (0x0000..0x10FF),
    (0x2000..0x200D),
    (0x2010..0x201F),
    (0x2032..0x2037)
  ].freeze
  URL_PATTERN = %r{https?://[\x21-\x7e]*}i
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
      project_event_info(event: resolve_event(params[:event_id]), include_hashtags: true)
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
    event = resolve_event(params[:event_id])
    raw_style_parameters = extract_style_parameters(params)
    proofread_regen = params[:generation_mode].to_s == "proofread"
    hashtag_mode = proofread_regen ? "ai" : resolve_hashtag_mode(params, raw_style_parameters)
    effective_style_parameters = proofread_regen ? raw_style_parameters : effective_style_parameters_for_generation(raw_style_parameters, hashtag_mode)

    result = @client.regenerate(
      job_id: job_id,
      owner_id: owner_id,
      additional_instruction: instruction,
      candidate_id: candidate_id,
      candidate_count: candidate_count,
      style_parameters: effective_style_parameters,
      correlation_id: @correlation_id
    )

    append_hashtags = if result.generation_mode != "proofread" && hashtag_mode == "registered_only"
      registered_hashtags(event)
    else
      []
    end
    serialize_result(result, append_hashtags: append_hashtags)
  end

  private

  def owner_id
    "tewaketter-project-#{@project.id}"
  end

  def event_ref(event: nil)
    event ? "project-#{@project.id}-event-#{event.id}" : "project-#{@project.id}"
  end

  def resolve_event(raw_event_id)
    id = raw_event_id.to_s.strip.presence
    return nil unless id

    event = @project.events.find_by(id: id)
    raise ValidationError, I18n.t("draft_assistant.errors.invalid_event") unless event

    event
  end

  def generate_from_event(params)
    event = resolve_event(params[:event_id])
    announcement_instruction = extract_announcement_instruction(params)
    raw_style_parameters = extract_style_parameters(params)
    hashtag_mode = resolve_hashtag_mode(params, raw_style_parameters)
    event_info = project_event_info(
      event: event,
      include_hashtags: hashtag_mode == "ai",
      announcement_instruction: announcement_instruction
    )
    candidate_count = extract_candidate_count(params[:candidate_count], default: 3)

    result = @client.generate(
      owner_id: owner_id,
      platform: MessageApi::DEFAULT_PLATFORM,
      event_info: event_info,
      candidate_count: candidate_count,
      style_preset_id: extract_style_preset_id(params),
      style_parameters: effective_style_parameters_for_generation(raw_style_parameters, hashtag_mode),
      style_instruction: extract_style_instruction(params),
      correlation_id: @correlation_id
    )

    append_hashtags = hashtag_mode == "registered_only" ? registered_hashtags(event) : []
    serialize_result(result, append_hashtags: append_hashtags)
  end

  def generate_from_bullets(params)
    bullets = extract_bullet_points(params[:bullet_points])
    candidate_count = extract_candidate_count(params[:candidate_count], default: 3)
    raw_style_parameters = extract_style_parameters(params)
    hashtag_mode = resolve_hashtag_mode(params, raw_style_parameters)
    use_project_info = ActiveModel::Type::Boolean.new.cast(params[:use_project_event_info])
    event = resolve_event(params[:event_id]) if use_project_info || params[:event_id].present?
    event_info = if use_project_info
      project_event_info(event: event, include_hashtags: hashtag_mode == "ai")
    else
      {
        event_ref: event_ref(event: event),
        event_name: (event&.name || @project.name).to_s.truncate(MAX_EVENT_NAME_LENGTH, omission: "")
      }
    end

    result = @client.generate_from_bullets(
      owner_id: owner_id,
      platform: MessageApi::DEFAULT_PLATFORM,
      bullet_points: bullets,
      event_info: event_info,
      candidate_count: candidate_count,
      style_preset_id: extract_style_preset_id(params),
      style_parameters: effective_style_parameters_for_generation(raw_style_parameters, hashtag_mode),
      style_instruction: extract_style_instruction(params),
      correlation_id: @correlation_id
    )

    append_hashtags = hashtag_mode == "registered_only" ? registered_hashtags(event) : []
    serialize_result(result, bullet_points: bullets, append_hashtags: append_hashtags)
  end

  def project_event_info(event: nil, include_hashtags: true, announcement_instruction: nil)
    event_name = (event&.name || @project.name).to_s.strip
    raise ValidationError, I18n.t("draft_assistant.errors.event_name_required") if event_name.blank?

    if event&.starts_at.present? && event.ends_at.present? && event.ends_at < event.starts_at
      raise ValidationError, I18n.t("draft_assistant.errors.ends_at_before_starts_at")
    end

    valid_urls = project_valid_related_urls
    event_url = event ? valid_project_url(event.url) : nil
    summary_parts = []
    extra_fields = []

    if announcement_instruction.present?
      add_extra_field(
        extra_fields,
        I18n.t("draft_assistant.api_fields.announcement_instruction"),
        announcement_instruction
      )
    end

    if event
      event_description = event.description.to_s.strip.presence
      summary_parts << event_description if event_description

      formatted_schedule = format_event_schedule_with_weekday(event.starts_at, event.ends_at)
      if formatted_schedule.present?
        add_extra_field(
          extra_fields,
          I18n.t("draft_assistant.api_fields.schedule_with_weekday"),
          formatted_schedule
        )
      end

      if event.schedule_tentative?
        add_extra_field(
          extra_fields,
          I18n.t("draft_assistant.api_fields.schedule_status"),
          I18n.t("draft_assistant.fields.schedule_tentative_context")
        )
      end

      project_context_lines = [ "#{I18n.t("activerecord.models.project")}: #{@project.name.to_s.strip}" ]
      project_description = @project.assistant_summary.to_s.strip.presence
      project_context_lines << project_description if project_description
      summary_parts << project_context_lines.join("\n")
    else
      project_description = @project.assistant_summary.to_s.strip.presence
      summary_parts << project_description if project_description
    end

    valid_urls.each do |label, url|
      key = label.present? ? "#{I18n.t("draft_assistant.fields.url")}（#{label}）" : I18n.t("draft_assistant.fields.url")
      add_extra_field(extra_fields, key, url)
    end

    if include_hashtags
      tags = registered_hashtags(event)
      if tags.any?
        add_extra_field(extra_fields, I18n.t("draft_assistant.fields.hashtags"), tags.join(" "))
      end
    end

    summary = summary_parts.join("\n\n").presence
    venue = event&.venue.to_s.strip.presence
    organizer = event&.organizer.to_s.strip.presence
    audience = event&.audience.to_s.strip.presence

    {
      event_ref: event_ref(event: event),
      event_name: event_name.truncate(MAX_EVENT_NAME_LENGTH, omission: ""),
      starts_at: event&.starts_at&.in_time_zone&.iso8601,
      ends_at: event&.ends_at&.in_time_zone&.iso8601,
      venue: venue&.truncate(MAX_VENUE_LENGTH, omission: ""),
      summary: summary&.truncate(MAX_SUMMARY_LENGTH, omission: ""),
      url: event_url || valid_urls.first&.last,
      audience: audience&.truncate(MAX_AUDIENCE_LENGTH, omission: ""),
      organizer: organizer&.truncate(MAX_ORGANIZER_LENGTH, omission: ""),
      extra_fields: extra_fields.presence
    }.compact
  end

  def project_valid_related_urls
    @project.related_urls.filter_map do |entry|
      url = valid_project_url(entry.url)
      next unless url

      [ entry.label.to_s.strip.presence, url ]
    end
  end

  def valid_project_url(raw_url)
    url = raw_url.to_s.strip.presence
    return nil unless url && url.length <= MAX_URL_LENGTH

    uri = URI.parse(url)
    return nil unless (uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)) && uri.host.present?

    url
  rescue URI::InvalidURIError
    nil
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

  def extract_announcement_instruction(params)
    instruction = params[:announcement_instruction].to_s.strip.presence
    if instruction && instruction.length > MAX_ANNOUNCEMENT_INSTRUCTION_LENGTH
      raise ValidationError, I18n.t("draft_assistant.errors.announcement_instruction_too_long", max: MAX_ANNOUNCEMENT_INSTRUCTION_LENGTH)
    end

    instruction
  end

  def resolve_hashtag_mode(params, style_parameters)
    explicit = params[:hashtag_mode].to_s.strip.presence
    if explicit
      unless HASHTAG_MODES.include?(explicit)
        raise ValidationError, I18n.t("draft_assistant.errors.invalid_hashtag_mode")
      end
      return explicit
    end

    if style_parameters&.key?(:hashtag_count)
      return style_parameters[:hashtag_count].to_i.zero? ? "none" : "ai"
    end

    DEFAULT_HASHTAG_MODE
  end

  def effective_style_parameters_for_generation(style_parameters, hashtag_mode)
    params_hash = (style_parameters || {}).dup
    case hashtag_mode
    when "registered_only", "none"
      params_hash[:hashtag_count] = 0
    end
    params_hash.empty? ? nil : params_hash
  end

  def registered_hashtags(event)
    (@project.hashtag_list + (event ? event.hashtag_list : [])).uniq
  end

  def add_extra_field(list, key, value)
    return if list.size >= MAX_EXTRA_FIELDS_COUNT

    clean_key = key.to_s.strip.truncate(MAX_EXTRA_KEY_LENGTH, omission: "")
    clean_value = value.to_s.strip.truncate(MAX_EXTRA_VALUE_LENGTH, omission: "")
    return if clean_key.blank? || clean_value.blank?

    list << { key: clean_key, value: clean_value }
  end

  def format_event_schedule_with_weekday(starts_at, ends_at)
    return nil if starts_at.blank? && ends_at.blank?

    start_jst = starts_at&.in_time_zone
    end_jst = ends_at&.in_time_zone

    if start_jst && end_jst
      if start_jst.to_date == end_jst.to_date
        "#{format_japanese_date_with_weekday(start_jst)} #{start_jst.strftime('%H:%M')}〜#{end_jst.strftime('%H:%M')}"
      else
        "#{format_japanese_date_with_weekday(start_jst)} #{start_jst.strftime('%H:%M')} 〜 #{format_japanese_date_with_weekday(end_jst)} #{end_jst.strftime('%H:%M')}"
      end
    elsif start_jst
      "#{format_japanese_date_with_weekday(start_jst)} #{start_jst.strftime('%H:%M')}〜"
    else
      "〜#{format_japanese_date_with_weekday(end_jst)} #{end_jst.strftime('%H:%M')}"
    end
  end

  def format_japanese_date_with_weekday(time)
    "#{time.strftime('%Y年%m月%d日')}(#{JAPANESE_WDAYS[time.wday]})"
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

  def serialize_result(result, bullet_points: nil, append_hashtags: [])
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
        serialized = {
          candidate_id: candidate.candidate_id,
          body: candidate.body,
          hashtags: candidate.hashtags,
          length: candidate.length,
          warnings: serialize_warnings(candidate.warnings),
          bullet_reflections: serialize_bullet_reflections(candidate.bullet_reflections, bullet_points),
          changes: serialize_changes(candidate.changes)
        }
        apply_registered_hashtags(serialized, append_hashtags)
      end
    }
  end

  def apply_registered_hashtags(candidate, hashtags)
    tags = Array(hashtags).map(&:to_s).reject(&:blank?).uniq
    return candidate if tags.empty?

    body = candidate[:body].to_s
    existing = extract_hashtags(body).map(&:downcase)
    missing = tags.reject { |tag| existing.include?(tag.downcase) }
    return candidate if missing.empty?

    separator = body.empty? || body.end_with?("\n", " ", "\t") ? "" : " "
    updated_body = "#{body}#{separator}#{missing.join(' ')}"
    updated_length = weighted_x_length(updated_body)
    updated_warnings = candidate[:warnings].dup

    if updated_length > X_MAX_LENGTH && updated_warnings.none? { |warning| warning[:kind] == "length_exceeded" }
      updated_warnings << {
        kind: "length_exceeded",
        message: I18n.t("draft_assistant.warnings.length_exceeded_with_hashtags", max: X_MAX_LENGTH, actual: updated_length),
        details: { max_length: X_MAX_LENGTH, actual_length: updated_length },
        consistency: nil
      }
    end

    candidate.merge(
      body: updated_body,
      hashtags: extract_hashtags(updated_body),
      length: updated_length,
      warnings: updated_warnings
    )
  end

  def extract_hashtags(text)
    masked = text.to_s.gsub(URL_PATTERN) { |url| " " * url.length }
    masked.scan(/(?<![[:alnum:]_\/&])#[^\s#]+/)
  end

  def weighted_x_length(text)
    str = text.to_s
    total = 0
    position = 0
    str.scan(URL_PATTERN) do
      match = Regexp.last_match
      total += weighted_chunk_length(str[position...match.begin(0)])
      total += X_URL_FIXED_LENGTH
      position = match.end(0)
    end
    total + weighted_chunk_length(str[position..].to_s)
  end

  def weighted_chunk_length(chunk)
    chunk.each_codepoint.sum do |code|
      X_WEIGHT_ONE_RANGES.any? { |range| range.cover?(code) } ? 1 : 2
    end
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
