require "securerandom"
require "singleton"
require "time"

module MessageApi
  class MockClient
    include Singleton

    attr_reader :requests

    def initialize
      reset!
    end

    def reset!
      @requests = []
      @next_errors = []
      @jobs = {}
      @candidates = {}
      @sequence = 0
      @style_presets = MessageApi::DEFAULT_STYLE_PRESETS
    end

    def enqueue_error(*errors)
      @next_errors.concat(errors)
    end

    def style_presets=(presets)
      @style_presets = presets
    end

    def health
      consume_error!
      @requests << { action: :health }
      HealthResult.new(status: "ok", service: "message-api-mock", version: "0.1.0")
    end

    def platforms
      consume_error!
      @requests << { action: :platforms }
      [
        Platform.new(
          id: "x",
          display_name: "X",
          max_length: 280,
          length_counting: "weighted",
          max_hashtags: 5,
          url_length_counting: "fixed_23"
        )
      ]
    end

    def style_presets
      consume_error!
      @requests << { action: :style_presets }
      @style_presets
    end

    def create_generation_job(
      owner_id:,
      generation_mode:,
      platform: MessageApi::DEFAULT_PLATFORM,
      event_info: nil,
      bullet_points: nil,
      draft_message: nil,
      proofread_level: nil,
      candidate_count: nil,
      style_preset_id: nil,
      style_parameters: nil,
      style_instruction: nil,
      reference_messages: nil,
      idempotency_key: nil,
      correlation_id: nil
    )
      consume_error!

      record = {
        action: :create_generation_job,
        owner_id: owner_id,
        generation_mode: generation_mode,
        platform: platform,
        event_info: event_info,
        bullet_points: bullet_points,
        draft_message: draft_message,
        proofread_level: proofread_level,
        candidate_count: candidate_count,
        style_preset_id: style_preset_id,
        style_parameters: style_parameters,
        style_instruction: style_instruction,
        reference_messages: reference_messages,
        idempotency_key: idempotency_key || SecureRandom.uuid,
        correlation_id: correlation_id
      }
      @requests << record

      resolved_style = resolve_style_parameters(style_preset_id, style_parameters)
      job_id = next_id("job")
      now = Time.current.iso8601

      candidates = case generation_mode.to_s
      when "generate"
        build_generate_candidates(event_info, candidate_count || 3, resolved_style)
      when "from_bullets"
        build_bullet_candidates(bullet_points, candidate_count || 3, resolved_style)
      when "proofread"
        build_proofread_candidates(draft_message, proofread_level || "standard", event_info)
      else
        raise InvalidRequestError.new("Unsupported generation_mode: #{generation_mode}", status: 400, error_code: "invalid_request")
      end

      result = GenerationJobResult.new(
        job_id: job_id,
        parent_job_id: nil,
        status: "succeeded",
        message_type: "sns_post",
        generation_mode: generation_mode.to_s,
        platform: platform.to_s,
        style_parameters: resolved_style,
        proofread_level: generation_mode.to_s == "proofread" ? (proofread_level || "standard").to_s : nil,
        reference_messages: [],
        candidates: candidates,
        warnings: [],
        error: nil,
        correlation_id: correlation_id&.to_s,
        created_at: now,
        updated_at: now
      )

      store_result(result, owner_id: owner_id, event_info: event_info)
      result
    end

    def generate(owner_id:, event_info:, platform: MessageApi::DEFAULT_PLATFORM, **options)
      create_generation_job(owner_id: owner_id, generation_mode: "generate", platform: platform, event_info: event_info, **options)
    end

    def generate_from_bullets(owner_id:, bullet_points:, platform: MessageApi::DEFAULT_PLATFORM, **options)
      create_generation_job(owner_id: owner_id, generation_mode: "from_bullets", platform: platform, bullet_points: bullet_points, **options)
    end

    def proofread(owner_id:, draft_message:, platform: MessageApi::DEFAULT_PLATFORM, **options)
      create_generation_job(owner_id: owner_id, generation_mode: "proofread", platform: platform, draft_message: draft_message, **options)
    end

    def regenerate(
      job_id:,
      owner_id:,
      additional_instruction:,
      candidate_id: nil,
      candidate_count: nil,
      style_parameters: nil,
      reference_messages: nil,
      idempotency_key: nil,
      correlation_id: nil
    )
      consume_error!

      @requests << {
        action: :regenerate,
        job_id: job_id,
        owner_id: owner_id,
        additional_instruction: additional_instruction,
        candidate_id: candidate_id,
        candidate_count: candidate_count,
        style_parameters: style_parameters,
        reference_messages: reference_messages,
        idempotency_key: idempotency_key || SecureRandom.uuid,
        correlation_id: correlation_id
      }

      parent = @jobs[job_id.to_s]
      base_style = parent ? parent.style_parameters : MessageApi::DEFAULT_STYLE_PRESETS.first.style_parameters
      resolved_style = base_style.merge((style_parameters || {}).transform_keys(&:to_s))
      count = (candidate_count || 2).to_i
      new_job_id = next_id("job")
      now = Time.current.iso8601

      candidates = count.times.map do |index|
        suffix = resolved_style["hashtag_count"].to_i.zero? ? "" : " #tewaketter"
        body = "【再生成案#{index + 1}】#{additional_instruction} を反映したX投稿文です。#{suffix}"
        Candidate.new(
          candidate_id: next_id("cand"),
          body: body,
          hashtags: extract_hashtags(body),
          length: weighted_length(body),
          warnings: [],
          bullet_reflections: nil,
          changes: nil
        )
      end

      result = GenerationJobResult.new(
        job_id: new_job_id,
        parent_job_id: job_id.to_s,
        status: "succeeded",
        message_type: "sns_post",
        generation_mode: parent&.generation_mode || "generate",
        platform: parent&.platform || "x",
        style_parameters: resolved_style,
        proofread_level: parent&.proofread_level,
        reference_messages: [],
        candidates: candidates,
        warnings: [],
        error: nil,
        correlation_id: correlation_id&.to_s,
        created_at: now,
        updated_at: now
      )

      store_result(result, owner_id: owner_id, event_info: nil)
      result
    end

    def generation_job(job_id)
      consume_error!
      @requests << { action: :generation_job, job_id: job_id }
      @jobs.fetch(job_id.to_s) do
        raise NotFoundError.new("Job not found", status: 404, error_code: "not_found")
      end
    end

    def list_candidates(owner_id:, platform: nil, event_ref: nil, created_from: nil, created_to: nil, keyword: nil, limit: nil, cursor: nil)
      consume_error!
      @requests << {
        action: :list_candidates,
        owner_id: owner_id,
        platform: platform,
        event_ref: event_ref,
        created_from: created_from,
        created_to: created_to,
        keyword: keyword,
        limit: limit,
        cursor: cursor
      }

      matched = @candidates.values.select do |entry|
        entry[:owner_id] == owner_id &&
          (platform.blank? || entry[:summary].platform == platform.to_s) &&
          (event_ref.blank? || entry[:summary].event_ref == event_ref.to_s) &&
          (keyword.blank? || entry[:summary].body.include?(keyword.to_s))
      end.map { |entry| entry[:summary] }.reverse

      items = limit ? matched.first(limit.to_i) : matched
      CandidatePage.new(items: items, next_cursor: nil)
    end

    def candidate(candidate_id)
      consume_error!
      @requests << { action: :candidate, candidate_id: candidate_id }
      entry = @candidates[candidate_id.to_s]
      raise NotFoundError.new("Candidate not found", status: 404, error_code: "not_found") unless entry

      entry[:candidate]
    end

    private

    def consume_error!
      error = @next_errors.shift
      raise error if error
    end

    def next_id(prefix)
      @sequence += 1
      format("#{prefix}_mock_%06d", @sequence)
    end

    def resolve_style_parameters(preset_id, overrides)
      preset = @style_presets.find { |item| item.id == preset_id.to_s } || @style_presets.find(&:is_default) || MessageApi::DEFAULT_STYLE_PRESETS.first
      base = preset.style_parameters.transform_keys(&:to_s)
      overrides_hash = overrides.is_a?(Hash) ? overrides.transform_keys(&:to_s) : {}
      base.merge(overrides_hash)
    end

    def build_generate_candidates(event_info, count, style_parameters)
      info = (event_info || {}).transform_keys(&:to_s)
      name = info["event_name"].presence || "お知らせ"
      summary = info["summary"].presence
      url = info["url"].presence
      extra_fields = Array(info["extra_fields"]).filter_map do |entry|
        next unless entry.is_a?(Hash)

        val = (entry["value"] || entry[:value]).to_s.strip.presence
        key = (entry["key"] || entry[:key]).to_s.strip.presence
        [ key, val ] if key && val
      end
      announcement = extra_fields.find { |key, _| key.include?("案内") || key.downcase.include?("announcement") }&.last
      english = style_parameters["output_language"] == "en"
      include_tags = style_parameters["hashtag_count"].to_i.positive?

      count.to_i.times.map do |index|
        body = if english
          parts = [ "#{name} is here! (Option #{index + 1})" ]
          parts << announcement if announcement
          parts << summary if summary
          parts << url if url
          parts << "#announcement #x" if include_tags
          parts.join(" ")
        else
          parts = [ "【#{name}】ご案内（案#{index + 1}）" ]
          parts << announcement if announcement
          parts << summary if summary
          parts << url if url
          parts << "#お知らせ #公式" if include_tags
          parts.join(" ")
        end

        Candidate.new(
          candidate_id: next_id("cand"),
          body: body,
          hashtags: extract_hashtags(body),
          length: weighted_length(body),
          warnings: [],
          bullet_reflections: nil,
          changes: nil
        )
      end
    end

    def build_bullet_candidates(bullet_points, count, style_parameters)
      points = Array(bullet_points).map(&:to_s)
      english = style_parameters["output_language"] == "en"
      include_tags = style_parameters["hashtag_count"].to_i.positive?

      count.to_i.times.map do |index|
        body = if english
          tag_part = include_tags ? " #update" : ""
          "Key highlights (#{index + 1}): #{points.join(' / ')}#{tag_part}"
        else
          tag_part = include_tags ? " #お知らせ" : ""
          "ポイントまとめ（案#{index + 1}）：#{points.join('・')}#{tag_part}"
        end

        reflections = points.each_with_index.map do |point, idx|
          BulletReflection.new(index: idx + 1, status: body.include?(point) ? "reflected" : "not_reflected")
        end

        Candidate.new(
          candidate_id: next_id("cand"),
          body: body,
          hashtags: extract_hashtags(body),
          length: weighted_length(body),
          warnings: [],
          bullet_reflections: reflections,
          changes: nil
        )
      end
    end

    def build_proofread_candidates(draft_message, level, _event_info)
      original = draft_message.to_s
      fixed = original.gsub(/[ \t]{2,}/, " ").strip
      changes = []

      if fixed != original
        if (match = original.match(/[ \t]{2,}/))
          changes << Change.new(
            before: match[0],
            after: " ",
            start: match.begin(0),
            end: match.end(0),
            kind: "notation",
            reason: "余分な連続スペースを整えました"
          )
        else
          changes << Change.new(
            before: original,
            after: fixed,
            start: 0,
            end: original.length,
            kind: "style",
            reason: "前後の余白を整えました"
          )
        end
      elsif level.to_s == "rewrite"
        fixed = "#{original} ぜひチェックしてください！"
        changes << Change.new(
          before: "",
          after: " ぜひチェックしてください！",
          start: original.length,
          end: original.length,
          kind: "style",
          reason: "X向けに呼びかけを補いました"
        )
      end

      [
        Candidate.new(
          candidate_id: next_id("cand"),
          body: fixed,
          hashtags: extract_hashtags(fixed),
          length: weighted_length(fixed),
          warnings: [],
          bullet_reflections: nil,
          changes: changes
        )
      ]
    end

    def store_result(result, owner_id:, event_info:)
      @jobs[result.job_id] = result
      info = (event_info || {}).transform_keys(&:to_s)
      result.candidates.each do |cand|
        summary = CandidateSummary.new(
          candidate_id: cand.candidate_id,
          job_id: result.job_id,
          body: cand.body,
          generation_mode: result.generation_mode,
          platform: result.platform,
          event_name: info["event_name"],
          event_ref: info["event_ref"],
          created_at: result.created_at
        )
        @candidates[cand.candidate_id] = { owner_id: owner_id, candidate: cand, summary: summary }
      end
    end

    def extract_hashtags(body)
      body.scan(/#[^\s#]+/)
    end

    def weighted_length(text)
      text.each_char.sum { |char| char.ascii_only? ? 1 : 2 }
    end
  end
end
