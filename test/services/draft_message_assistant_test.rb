require "test_helper"

class DraftMessageAssistantTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(x_uid: "mock:writer", username: "writer", name: "Writer")
    @project = Project.create!(
      name: "春の桜フェア",
      description: "桜ラテを期間限定で販売します\nテイクアウト限定クーポンも配布します",
      related_urls_attributes: [
        { label: "メインページ", url: "https://example.com/sakura" },
        { label: "クーポン案内", url: "https://example.com/coupon" }
      ],
      hashtags: "#桜ラテ #限定",
      creator: @user
    )
    @event = @project.events.create!(
      name: "オープニング試飲会",
      description: "先着50名に桜ラテを無料配布します",
      starts_at: Time.zone.parse("2027-03-20T10:00"),
      ends_at: Time.zone.parse("2027-04-10T20:00"),
      venue: "本店",
      organizer: "桜フェア運営チーム",
      audience: "カフェ好き・一般の方",
      url: "https://example.com/sakura/tasting",
      hashtags: "#試飲会 #限定"
    )
    @second_event = @project.events.create!(
      name: "夜の桜ライブ",
      starts_at: Time.zone.parse("2027-04-01T18:00"),
      venue: "屋上テラス",
      organizer: "ライブ企画部",
      audience: "音楽好きの方"
    )
    @assistant = DraftMessageAssistant.new(project: @project, user: @user, correlation_id: "corr-test")
  end

  test "generate sends announcement instruction, weekday schedule, related URLs in extra_fields and appends registered hashtags only by default" do
    result = @assistant.generate(
      generation_mode: "generate",
      event_id: @event.id.to_s,
      event_name: "無視される別イベント名",
      venue: "無視される別場所",
      announcement_instruction: "試飲会の参加申込が始まったことを案内し、早めの登録を呼びかけてほしい",
      candidate_count: "2",
      style_preset_id: "casual",
      style_parameters: { emoji_amount: "none" },
      style_instruction: "短めに、場所を強調して"
    )

    request = MessageApi::MockClient.instance.requests.last
    assert_equal "tewaketter-project-#{@project.id}", request[:owner_id]
    assert_equal "generate", request[:generation_mode]
    assert_equal "x", request[:platform]
    assert_equal "project-#{@project.id}-event-#{@event.id}", request[:event_info][:event_ref]
    assert_equal "オープニング試飲会", request[:event_info][:event_name]
    assert_includes request[:event_info][:summary], "先着50名に桜ラテを無料配布します"
    assert_includes request[:event_info][:summary], "春の桜フェア"
    assert_includes request[:event_info][:summary], "桜ラテを期間限定で販売します\nテイクアウト限定クーポンも配布します"
    assert_equal "https://example.com/sakura/tasting", request[:event_info][:url]
    assert_equal "2027-03-20T10:00:00+09:00", request[:event_info][:starts_at]
    assert_equal "2027-04-10T20:00:00+09:00", request[:event_info][:ends_at]
    assert_equal "本店", request[:event_info][:venue]
    assert_equal "桜フェア運営チーム", request[:event_info][:organizer]
    assert_equal "カフェ好き・一般の方", request[:event_info][:audience]
    assert_equal 2, request[:candidate_count]
    assert_equal "casual", request[:style_preset_id]
    assert_equal({ emoji_amount: "none", hashtag_count: 0 }, request[:style_parameters])
    assert_equal "短めに、場所を強調して", request[:style_instruction]
    assert_equal "corr-test", request[:correlation_id]

    extra = request[:event_info][:extra_fields]
    assert_includes extra, { key: "今回の案内内容", value: "試飲会の参加申込が始まったことを案内し、早めの登録を呼びかけてほしい" }
    assert_includes extra, { key: "開催日時（曜日）", value: "2027年03月20日(土) 10:00 〜 2027年04月10日(土) 20:00" }
    assert_includes extra, { key: "関連URL（メインページ）", value: "https://example.com/sakura" }
    assert_includes extra, { key: "関連URL（クーポン案内）", value: "https://example.com/coupon" }
    assert_not extra.any? { |entry| entry[:key] == "ハッシュタグ" }

    assert_equal 2, result[:candidates].size
    assert_equal "x", result[:platform]
    first_candidate = result[:candidates].first
    assert_equal [ "#桜ラテ", "#限定", "#試飲会" ], first_candidate[:hashtags]
    assert_includes first_candidate[:body], "#桜ラテ #限定 #試飲会"
    assert_not_includes first_candidate[:body], "#お知らせ"
    assert_not_includes first_candidate[:body], "#公式"
    assert_includes first_candidate[:body], "試飲会の参加申込が始まったことを案内し"

    # Switching to another event without its own URL falls back to project's primary related URL and project hashtags only
    @assistant.generate(generation_mode: "generate", event_id: @second_event.id, candidate_count: "1")
    second_request = MessageApi::MockClient.instance.requests.last
    assert_equal "project-#{@project.id}-event-#{@second_event.id}", second_request[:event_info][:event_ref]
    assert_equal "夜の桜ライブ", second_request[:event_info][:event_name]
    assert_equal "屋上テラス", second_request[:event_info][:venue]
    assert_equal "https://example.com/sakura", second_request[:event_info][:url]
    assert_includes second_request[:event_info][:extra_fields], { key: "開催日時（曜日）", value: "2027年04月01日(木) 18:00〜" }

    # Without an event_id, uses project base settings only
    base_result = @assistant.generate(generation_mode: "generate", candidate_count: "1")
    base_request = MessageApi::MockClient.instance.requests.last
    assert_equal "project-#{@project.id}", base_request[:event_info][:event_ref]
    assert_equal "春の桜フェア", base_request[:event_info][:event_name]
    assert_nil base_request[:event_info][:venue]
    assert_equal "https://example.com/sakura", base_request[:event_info][:url]
    assert_equal [ "#桜ラテ", "#限定" ], base_result[:candidates].first[:hashtags]
  end

  test "supports hashtag_mode none and ai, same-day weekday formatting, and length_exceeded warning when appended hashtags exceed 280" do
    same_day_event = @project.events.create!(
      name: "BuriKaigi 2027 懇親会",
      starts_at: Time.zone.parse("2027-01-09T19:00"),
      ends_at: Time.zone.parse("2027-01-09T21:00"),
      schedule_tentative: true
    )

    none_result = @assistant.generate(
      generation_mode: "generate",
      event_id: same_day_event.id,
      hashtag_mode: "none",
      candidate_count: "1"
    )
    none_request = MessageApi::MockClient.instance.requests.last
    assert_equal({ hashtag_count: 0 }, none_request[:style_parameters])
    assert_includes none_request[:event_info][:extra_fields], { key: "開催日時（曜日）", value: "2027年01月09日(土) 19:00〜21:00" }
    assert_includes none_request[:event_info][:extra_fields], { key: "日時の確定状況", value: "※ 開催日時は仮決め（予定・変更の可能性あり）" }
    assert_empty none_result[:candidates].first[:hashtags]

    ai_result = @assistant.generate(
      generation_mode: "generate",
      event_id: @event.id,
      hashtag_mode: "ai",
      style_parameters: { hashtag_count: "2" },
      candidate_count: "1"
    )
    ai_request = MessageApi::MockClient.instance.requests.last
    assert_equal({ hashtag_count: 2 }, ai_request[:style_parameters])
    assert_includes ai_request[:event_info][:extra_fields], { key: "ハッシュタグ", value: "#桜ラテ #限定 #試飲会" }
    assert_equal [ "#お知らせ", "#公式" ], ai_result[:candidates].first[:hashtags]

    # When appended registered hashtags push weighted X length over 280, adds length_exceeded warning
    long_body = ("あ" * 138) # 276 weighted chars
    stub_client = Object.new
    stub_client.define_singleton_method(:generate) do |**_|
      MessageApi::GenerationJobResult.new(
        job_id: "job_long",
        parent_job_id: nil,
        status: "succeeded",
        message_type: "sns_post",
        generation_mode: "generate",
        platform: "x",
        style_parameters: { "hashtag_count" => 0 },
        proofread_level: nil,
        reference_messages: [],
        candidates: [
          MessageApi::Candidate.new(
            candidate_id: "cand_long",
            body: long_body,
            hashtags: [],
            length: 276,
            warnings: [],
            bullet_reflections: nil,
            changes: nil
          )
        ],
        warnings: [],
        error: nil,
        correlation_id: nil,
        created_at: Time.current.iso8601,
        updated_at: Time.current.iso8601
      )
    end
    long_assistant = DraftMessageAssistant.new(project: @project, user: @user, client: stub_client)
    long_result = long_assistant.generate(generation_mode: "generate", event_id: @event.id)
    cand = long_result[:candidates].first
    assert_operator cand[:length], :>, 280
    assert_equal "length_exceeded", cand[:warnings].first[:kind]
  end

  test "generate_from_bullets parses multiline bullets, attaches original text, and appends registered hashtags by default" do
    result = @assistant.generate(
      generation_mode: "from_bullets",
      event_id: @event.id,
      bullet_points: "- 3月20日開始\n・桜シロップ使用\n\n  テイクアウト100円引き  ",
      use_project_event_info: "1",
      candidate_count: "1"
    )

    request = MessageApi::MockClient.instance.requests.last
    assert_equal "from_bullets", request[:generation_mode]
    assert_equal [ "3月20日開始", "桜シロップ使用", "テイクアウト100円引き" ], request[:bullet_points]
    assert_equal({ hashtag_count: 0 }, request[:style_parameters])
    assert_equal "オープニング試飲会", request[:event_info][:event_name]
    assert_equal "2027-03-20T10:00:00+09:00", request[:event_info][:starts_at]
    assert_equal "2027-04-10T20:00:00+09:00", request[:event_info][:ends_at]
    assert_equal "本店", request[:event_info][:venue]
    assert_equal "桜フェア運営チーム", request[:event_info][:organizer]
    assert_equal "カフェ好き・一般の方", request[:event_info][:audience]

    candidate = result[:candidates].first
    assert_equal [ "#桜ラテ", "#限定", "#試飲会" ], candidate[:hashtags]
    reflections = candidate[:bullet_reflections]
    assert_equal 3, reflections.size
    assert_equal "3月20日開始", reflections.first[:text]
    assert_equal "reflected", reflections.first[:status]
  end

  test "proofread passes draft_message, proofread_level, and selected event_info with hashtags without forcing hashtag_count 0" do
    result = @assistant.proofread(
      draft_message: "春のフェアを   開催します",
      proofread_level: "standard",
      event_id: @event.id,
      use_project_event_info: "1",
      style_preset_id: "polite"
    )

    request = MessageApi::MockClient.instance.requests.last
    assert_equal "proofread", request[:generation_mode]
    assert_equal "x", request[:platform]
    assert_equal "standard", request[:proofread_level]
    assert_nil request[:style_parameters]
    assert_equal "オープニング試飲会", request[:event_info][:event_name]
    assert_includes request[:event_info][:extra_fields], { key: "ハッシュタグ", value: "#桜ラテ #限定 #試飲会" }
    assert_equal "https://example.com/sakura/tasting", request[:event_info][:url]
    assert_equal "2027-03-20T10:00:00+09:00", request[:event_info][:starts_at]
    assert_equal "2027-04-10T20:00:00+09:00", request[:event_info][:ends_at]
    assert_equal "本店", request[:event_info][:venue]
    assert_equal "桜フェア運営チーム", request[:event_info][:organizer]
    assert_equal "カフェ好き・一般の方", request[:event_info][:audience]

    candidate = result[:candidates].first
    assert_equal "春のフェアを 開催します", candidate[:body]
    assert_equal 1, candidate[:changes].size
  end

  test "regenerate preserves hashtag_count 0 and appends registered hashtags for generation jobs" do
    generated = @assistant.generate(generation_mode: "generate", event_id: @event.id, candidate_count: 1)
    regenerated = @assistant.regenerate(
      job_id: generated[:job_id],
      candidate_id: generated[:candidates].first[:candidate_id],
      event_id: @event.id,
      hashtag_mode: "registered_only",
      additional_instruction: "もっと短くする",
      candidate_count: "2"
    )

    regen_request = MessageApi::MockClient.instance.requests.last
    assert_equal({ hashtag_count: 0 }, regen_request[:style_parameters])
    assert_equal generated[:job_id], regenerated[:parent_job_id]
    assert_equal 2, regenerated[:candidates].size
    assert_equal [ "#桜ラテ", "#限定", "#試飲会" ], regenerated[:candidates].first[:hashtags]
    assert_not_includes regenerated[:candidates].first[:body], "#tewaketter"
  end

  test "validates project consistency, event ownership, bullets, draft message, announcement instruction, and style options" do
    @project.related_urls.each { |entry| entry.update_column(:url, "http:/missing-host") }
    @project.related_urls.reload
    @assistant.generate(generation_mode: "generate", candidate_count: 1)
    assert_nil MessageApi::MockClient.instance.requests.last[:event_info][:url]
    assert_not_includes MessageApi::MockClient.instance.requests.last[:event_info][:summary].to_s, "missing-host"

    other_project = Project.create!(name: "Other", creator: @user)
    other_event = other_project.events.create!(name: "Other Event")
    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(generation_mode: "generate", event_id: other_event.id)
    end

    @event.update_columns(
      starts_at: Time.zone.parse("2027-04-10T10:00"),
      ends_at: Time.zone.parse("2027-03-20T10:00")
    )
    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(generation_mode: "generate", event_id: @event.id)
    end

    @event.update_columns(
      starts_at: Time.zone.parse("2027-03-20T10:00"),
      ends_at: Time.zone.parse("2027-04-10T20:00")
    )
    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(generation_mode: "generate", announcement_instruction: "あ" * 501)
    end
    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(generation_mode: "generate", hashtag_mode: "unknown")
    end
    assert_raises(DraftMessageAssistant::ValidationError) { @assistant.generate(generation_mode: "from_bullets", bullet_points: "  \n  ") }
    assert_raises(DraftMessageAssistant::ValidationError) { @assistant.proofread(draft_message: "   ") }
    assert_raises(DraftMessageAssistant::ValidationError) { @assistant.proofread(draft_message: "hello", proofread_level: "extreme") }
    assert_raises(DraftMessageAssistant::ValidationError) { @assistant.regenerate(job_id: "job_1", additional_instruction: "") }
    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(generation_mode: "generate", style_parameters: { hashtag_count: "-1" })
    end
  end

  test "style_presets falls back to defaults on API errors" do
    MessageApi::MockClient.instance.enqueue_error(MessageApi::ServerError.new("down", status: 503))
    presets = DraftMessageAssistant.style_presets
    assert_equal %w[standard polite casual], presets.map(&:id)
  end

  test "format_api_error translates quota reset time and error codes" do
    quota_error = MessageApi::QuotaExceededError.new(
      "Quota exceeded",
      status: 429,
      error_code: "daily_quota_exceeded",
      quota_reset_at: Time.zone.parse("2026-12-21T00:00:00+09:00")
    )
    message, status = DraftMessageAssistant.format_api_error(quota_error)
    assert_equal :too_many_requests, status
    assert_includes message, "12/21 00:00"
  end

  test "generate_from_bullets ignores event and registered hashtags when use_project_event_info is false" do
    result = @assistant.generate(
      generation_mode: "from_bullets",
      event_id: @event.id,
      bullet_points: "要点A\n要点B",
      use_project_event_info: "0",
      hashtag_mode: "registered_only",
      candidate_count: "1"
    )

    request = MessageApi::MockClient.instance.requests.last
    assert_nil request[:event_info]
    assert_equal false, result[:use_project_event_info]
    assert_nil result[:event_id]
    candidate = result[:candidates].first
    assert_empty candidate[:hashtags]
    assert_not_includes candidate[:body], "#桜ラテ"
    assert_not_includes candidate[:body], "#試飲会"

    regen_result = @assistant.regenerate(
      job_id: result[:job_id],
      candidate_id: candidate[:candidate_id],
      event_id: @event.id,
      use_project_event_info: "0",
      hashtag_mode: "registered_only",
      additional_instruction: "簡潔にして",
      candidate_count: "1"
    )
    assert_equal false, regen_result[:use_project_event_info]
    assert_nil regen_result[:event_id]
    assert_empty regen_result[:candidates].first[:hashtags]
    assert_not_includes regen_result[:candidates].first[:body], "#桜ラテ"
    assert_not_includes regen_result[:candidates].first[:body], "#試飲会"
  end

  test "regenerate resolves preset default hashtag_count when switching from registered_only to ai mode" do
    generated = @assistant.generate(
      generation_mode: "generate",
      event_id: @event.id,
      hashtag_mode: "registered_only",
      style_preset_id: "polite",
      candidate_count: 1
    )
    assert_equal @event.id, generated[:event_id]
    assert_equal true, generated[:use_project_event_info]
    assert_equal "registered_only", generated[:hashtag_mode]
    assert_equal "polite", generated[:style_preset_id]

    ai_regen = @assistant.regenerate(
      job_id: generated[:job_id],
      candidate_id: generated[:candidates].first[:candidate_id],
      event_id: @event.id,
      hashtag_mode: "ai",
      source_hashtag_mode: generated[:hashtag_mode],
      style_preset_id: generated[:style_preset_id],
      additional_instruction: "ハッシュタグも提案してほしい",
      candidate_count: "1"
    )
    regen_request = MessageApi::MockClient.instance.requests.last
    assert_equal({ hashtag_count: 2 }, regen_request[:style_parameters])
    assert_includes ai_regen[:candidates].first[:body], "#tewaketter"

    # When source job was already in ai mode and count is blank, do not override parent job's hashtag_count
    ai_source = @assistant.generate(
      generation_mode: "generate",
      event_id: @event.id,
      hashtag_mode: "ai",
      style_preset_id: "standard",
      style_parameters: { hashtag_count: "1" },
      candidate_count: 1
    )
    @assistant.regenerate(
      job_id: ai_source[:job_id],
      candidate_id: ai_source[:candidates].first[:candidate_id],
      event_id: @event.id,
      hashtag_mode: "ai",
      source_hashtag_mode: ai_source[:hashtag_mode],
      style_preset_id: ai_source[:style_preset_id],
      additional_instruction: "別案にして",
      candidate_count: "1"
    )
    keep_request = MessageApi::MockClient.instance.requests.last
    assert_nil keep_request[:style_parameters]
  end

  test "merges project and event hashtags case-insensitively and ignores trailing punctuation when detecting existing hashtags" do
    @project.update!(hashtags: "#Ruby #Rails")
    @event.update!(hashtags: "#ruby #Conf")

    stub_client = Object.new
    stub_client.define_singleton_method(:generate) do |**_|
      MessageApi::GenerationJobResult.new(
        job_id: "job_tags",
        parent_job_id: nil,
        status: "succeeded",
        message_type: "sns_post",
        generation_mode: "generate",
        platform: "x",
        style_parameters: { "hashtag_count" => 0 },
        proofread_level: nil,
        reference_messages: [],
        candidates: [
          MessageApi::Candidate.new(
            candidate_id: "cand_tags",
            body: "開催します！詳しくは #Rails。参考 https://example.com/p#Ruby",
            hashtags: [],
            length: 40,
            warnings: [],
            bullet_reflections: nil,
            changes: nil
          )
        ],
        warnings: [],
        error: nil,
        correlation_id: nil,
        created_at: Time.current.iso8601,
        updated_at: Time.current.iso8601
      )
    end

    result = DraftMessageAssistant.new(project: @project, user: @user, client: stub_client)
                                  .generate(generation_mode: "generate", event_id: @event.id)
    candidate = result[:candidates].first
    assert_equal "開催します！詳しくは #Rails。参考 https://example.com/p#Ruby #Ruby #Conf", candidate[:body]
    assert_equal [ "#Rails", "#Ruby", "#Conf" ], candidate[:hashtags]
  end

  test "rejects extra_fields overflow and secondary related URLs exceeding 500 characters instead of silently truncating" do
    @project.related_urls.destroy_all
    Project::MAX_RELATED_URLS_COUNT.times do |i|
      @project.related_urls.create!(label: "リンク#{i + 1}", url: "https://example.com/#{i + 1}", position: i)
    end
    @project.related_urls.reload

    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(
        generation_mode: "generate",
        event_id: @event.id,
        announcement_instruction: "20件URL＋日程＋案内内容で上限超過"
      )
    end

    # Secondary related URL over 500 chars raises ValidationError instead of truncating in extra_fields
    @project.related_urls.destroy_all
    long_url = "https://example.com/" + ("a" * 580)
    @project.related_urls.create!(label: "メイン", url: "https://example.com/main", position: 0)
    @project.related_urls.create!(label: "長大URL", url: long_url, position: 1)
    @project.related_urls.reload

    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(generation_mode: "generate", candidate_count: 1)
    end

    # Single long URL sent directly via event_info.url (without duplicating into extra_fields) succeeds intact
    @project.related_urls.destroy_all
    @project.related_urls.create!(label: "長大メイン", url: long_url, position: 0)
    @project.related_urls.reload

    @assistant.generate(generation_mode: "generate", candidate_count: 1)
    request = MessageApi::MockClient.instance.requests.last
    assert_equal long_url, request.dig(:event_info, :url)
    assert_not Array(request.dig(:event_info, :extra_fields)).any? { |entry| entry[:value].to_s.start_with?("https://example.com/aaa") }
  end

  test "counts ZWJ emojis, scheme-less URLs, and NFC normalization using X rules when appending hashtags" do
    @project.update!(hashtags: "#X")

    stub_client = Object.new
    stub_client.define_singleton_method(:generate) do |**_|
      MessageApi::GenerationJobResult.new(
        job_id: "job_count",
        parent_job_id: nil,
        status: "succeeded",
        message_type: "sns_post",
        generation_mode: "generate",
        platform: "x",
        style_parameters: { "hashtag_count" => 0 },
        proofread_level: nil,
        reference_messages: [],
        candidates: [
          MessageApi::Candidate.new(
            candidate_id: "cand_count",
            body: "👩‍💻 example.com cafe\u0301",
            hashtags: [],
            length: 0,
            warnings: [],
            bullet_reflections: nil,
            changes: nil
          )
        ],
        warnings: [],
        error: nil,
        correlation_id: nil,
        created_at: Time.current.iso8601,
        updated_at: Time.current.iso8601
      )
    end

    result = DraftMessageAssistant.new(project: @project, user: @user, client: stub_client)
                                  .generate(generation_mode: "generate")
    candidate = result[:candidates].first
    # "👩‍💻"(2) + " "(1) + "example.com"(23) + " "(1) + "café"(4) + " "(1) + "#X"(2) = 34
    assert_equal 34, candidate[:length]

    # Additional X-rule boundary cases for emojis, URLs, and hashtags
    assert_equal 2, @assistant.send(:weighted_x_length, "👨‍👩‍👧‍👦")
    assert_equal 2, @assistant.send(:weighted_x_length, "🙋🏽")
    assert_equal 2, @assistant.send(:weighted_x_length, "🇯🇵")
    assert_equal 2, @assistant.send(:weighted_x_length, "1️⃣")
    assert_equal 2, @assistant.send(:weighted_x_length, "❤️")
    assert_equal 25, @assistant.send(:weighted_x_length, "https://example.com。")
    assert_equal 25, @assistant.send(:weighted_x_length, "(https://example.com)")
    assert_equal 16, @assistant.send(:weighted_x_length, "user@example.com")
    assert_equal [ "#Rails", "#オープン" ], @assistant.send(:extract_hashtags, "＃Rails、#オープン！ #123 example.com/#Skip")
  end
end
