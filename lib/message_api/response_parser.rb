module MessageApi
  module ResponseParser
    module_function

    def parse_health(payload)
      ensure_hash!(payload, "health response")
      HealthResult.new(
        status: payload["status"].to_s,
        service: payload["service"].to_s,
        version: payload["version"].to_s
      )
    end

    def parse_platforms(payload)
      ensure_hash!(payload, "platforms response")
      items = payload["items"]
      raise ServerError.new("Unexpected platforms response format") unless items.is_a?(Array)

      items.map do |item|
        ensure_hash!(item, "platform item")
        Platform.new(
          id: item["id"].to_s,
          display_name: item["display_name"].to_s,
          max_length: item["max_length"]&.to_i,
          length_counting: item["length_counting"].to_s,
          max_hashtags: item["max_hashtags"]&.to_i,
          url_length_counting: item["url_length_counting"].to_s
        )
      end
    end

    def parse_style_presets(payload)
      ensure_hash!(payload, "style presets response")
      items = payload["items"]
      raise ServerError.new("Unexpected style presets response format") unless items.is_a?(Array)

      items.map do |item|
        ensure_hash!(item, "style preset item")
        StylePreset.new(
          id: item["id"].to_s,
          display_name: item["display_name"].presence || item["id"].to_s,
          description: item["description"].to_s,
          style_parameters: item["style_parameters"].is_a?(Hash) ? item["style_parameters"] : {},
          is_default: item["is_default"] == true
        )
      end
    end

    def parse_generation_job(payload)
      ensure_hash!(payload, "generation job response")
      job_id = payload["job_id"].presence
      raise ServerError.new("Generation job response did not include job_id") unless job_id

      GenerationJobResult.new(
        job_id: job_id.to_s,
        parent_job_id: payload["parent_job_id"]&.to_s,
        status: payload["status"].to_s,
        message_type: payload["message_type"]&.to_s,
        generation_mode: payload["generation_mode"].to_s,
        platform: payload["platform"].to_s,
        style_parameters: payload["style_parameters"].is_a?(Hash) ? payload["style_parameters"] : {},
        proofread_level: payload["proofread_level"]&.to_s,
        reference_messages: parse_reference_messages(payload["reference_messages"]),
        candidates: parse_candidates(payload["candidates"]),
        warnings: parse_warnings(payload["warnings"]),
        error: payload["error"].is_a?(Hash) ? payload["error"] : nil,
        correlation_id: payload["correlation_id"]&.to_s,
        created_at: payload["created_at"]&.to_s,
        updated_at: payload["updated_at"]&.to_s
      )
    end

    def parse_candidate_page(payload)
      ensure_hash!(payload, "candidates response")
      items = payload["items"]
      raise ServerError.new("Unexpected candidates response format") unless items.is_a?(Array)

      CandidatePage.new(
        items: items.map { |item| parse_candidate_summary(item) },
        next_cursor: payload["next_cursor"]&.to_s
      )
    end

    def parse_candidate(item)
      ensure_hash!(item, "candidate")
      Candidate.new(
        candidate_id: item["candidate_id"].to_s,
        body: item["body"].to_s,
        hashtags: Array(item["hashtags"]).map(&:to_s),
        length: item["length"]&.to_i || 0,
        warnings: parse_warnings(item["warnings"]),
        bullet_reflections: parse_bullet_reflections(item["bullet_reflections"]),
        changes: parse_changes(item["changes"])
      )
    end

    def parse_candidates(items)
      return [] unless items.is_a?(Array)

      items.map { |item| parse_candidate(item) }
    end

    def parse_candidate_summary(item)
      ensure_hash!(item, "candidate summary")
      CandidateSummary.new(
        candidate_id: item["candidate_id"].to_s,
        job_id: item["job_id"].to_s,
        body: item["body"].to_s,
        generation_mode: item["generation_mode"].to_s,
        platform: item["platform"].to_s,
        event_name: item["event_name"]&.to_s,
        event_ref: item["event_ref"]&.to_s,
        created_at: item["created_at"]&.to_s
      )
    end

    def parse_reference_messages(items)
      return [] unless items.is_a?(Array)

      items.filter_map do |item|
        next unless item.is_a?(Hash)

        ReferenceMessage.new(
          method: item["method"].to_s,
          body: item["body"].to_s,
          candidate_id: item["candidate_id"]&.to_s
        )
      end
    end

    def parse_warnings(items)
      return [] unless items.is_a?(Array)

      items.filter_map do |item|
        next unless item.is_a?(Hash)

        Warning.new(
          kind: item["kind"].to_s,
          message: item["message"].to_s,
          details: item["details"],
          consistency: parse_consistency(item["consistency"])
        )
      end
    end

    def parse_consistency(item)
      return nil unless item.is_a?(Hash)

      ConsistencyDetail.new(
        kind: item["kind"].to_s,
        target: item["target"]&.to_s,
        event_field: item["event_field"]&.to_s,
        event_values: Array(item["event_values"]).map(&:to_s),
        value_type: item["value_type"]&.to_s,
        matched_text: item["matched_text"]&.to_s,
        start: item["start"]&.to_i,
        end: item["end"]&.to_i
      )
    end

    def parse_bullet_reflections(items)
      return nil if items.nil?
      return [] unless items.is_a?(Array)

      items.filter_map do |item|
        next unless item.is_a?(Hash)

        BulletReflection.new(
          index: item["index"].to_i,
          status: item["status"].to_s
        )
      end
    end

    def parse_changes(items)
      return nil if items.nil?
      return [] unless items.is_a?(Array)

      items.filter_map do |item|
        next unless item.is_a?(Hash)

        Change.new(
          before: item["before"].to_s,
          after: item["after"].to_s,
          start: item["start"].to_i,
          end: item["end"].to_i,
          kind: item["kind"].to_s,
          reason: item["reason"].to_s
        )
      end
    end

    def ensure_hash!(payload, label)
      return if payload.is_a?(Hash)

      raise ServerError.new("Message API returned an unexpected #{label}")
    end
  end
end
