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
      url: "https://example.com/sakura/tasting"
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

  test "generate calls MessageApi with selected event settings, JST ISO8601 datetimes, and project context" do
    result = @assistant.generate(
      generation_mode: "generate",
      event_id: @event.id.to_s,
      event_name: "無視される別イベント名",
      venue: "無視される別場所",
      candidate_count: "2",
      style_preset_id: "casual",
      style_parameters: { emoji_amount: "none", hashtag_count: "1" },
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
    assert_includes request[:event_info][:summary], "メインページ: https://example.com/sakura"
    assert_includes request[:event_info][:summary], "クーポン案内: https://example.com/coupon"
    assert_includes request[:event_info][:summary], "#桜ラテ #限定"
    assert_equal "https://example.com/sakura/tasting", request[:event_info][:url]
    assert_equal "2027-03-20T10:00:00+09:00", request[:event_info][:starts_at]
    assert_equal "2027-04-10T20:00:00+09:00", request[:event_info][:ends_at]
    assert_equal "本店", request[:event_info][:venue]
    assert_equal "桜フェア運営チーム", request[:event_info][:organizer]
    assert_equal "カフェ好き・一般の方", request[:event_info][:audience]
    assert_equal 2, request[:candidate_count]
    assert_equal "casual", request[:style_preset_id]
    assert_equal({ emoji_amount: "none", hashtag_count: 1 }, request[:style_parameters])
    assert_equal "短めに、場所を強調して", request[:style_instruction]
    assert_equal "corr-test", request[:correlation_id]

    assert_equal 2, result[:candidates].size
    assert_equal "x", result[:platform]

    # Switching to another event without its own URL falls back to project's primary related URL
    @assistant.generate(generation_mode: "generate", event_id: @second_event.id, candidate_count: "1")
    second_request = MessageApi::MockClient.instance.requests.last
    assert_equal "project-#{@project.id}-event-#{@second_event.id}", second_request[:event_info][:event_ref]
    assert_equal "夜の桜ライブ", second_request[:event_info][:event_name]
    assert_equal "屋上テラス", second_request[:event_info][:venue]
    assert_equal "https://example.com/sakura", second_request[:event_info][:url]

    # Without an event_id, uses project base settings only
    @assistant.generate(generation_mode: "generate", candidate_count: "1")
    base_request = MessageApi::MockClient.instance.requests.last
    assert_equal "project-#{@project.id}", base_request[:event_info][:event_ref]
    assert_equal "春の桜フェア", base_request[:event_info][:event_name]
    assert_nil base_request[:event_info][:venue]
    assert_equal "https://example.com/sakura", base_request[:event_info][:url]
  end

  test "includes tentative schedule note in event_info when selected event schedule is tentative" do
    @event.update!(schedule_tentative: true)

    @assistant.generate(generation_mode: "generate", event_id: @event.id, candidate_count: "1")
    request = MessageApi::MockClient.instance.requests.last
    assert_includes request[:event_info][:summary], "仮決め"
  end

  test "generate_from_bullets parses multiline bullets, attaches original text, and includes selected event details when requested" do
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
    assert_equal "オープニング試飲会", request[:event_info][:event_name]
    assert_equal "2027-03-20T10:00:00+09:00", request[:event_info][:starts_at]
    assert_equal "2027-04-10T20:00:00+09:00", request[:event_info][:ends_at]
    assert_equal "本店", request[:event_info][:venue]
    assert_equal "桜フェア運営チーム", request[:event_info][:organizer]
    assert_equal "カフェ好き・一般の方", request[:event_info][:audience]

    reflections = result[:candidates].first[:bullet_reflections]
    assert_equal 3, reflections.size
    assert_equal "3月20日開始", reflections.first[:text]
    assert_equal "reflected", reflections.first[:status]
  end

  test "proofread passes draft_message, proofread_level, and selected event_info when requested" do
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
    assert_equal "オープニング試飲会", request[:event_info][:event_name]
    assert_includes request[:event_info][:summary], "#桜ラテ #限定"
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

  test "regenerate sends job_id, candidate_id, and additional_instruction" do
    generated = @assistant.generate(generation_mode: "generate", candidate_count: 1)
    regenerated = @assistant.regenerate(
      job_id: generated[:job_id],
      candidate_id: generated[:candidates].first[:candidate_id],
      additional_instruction: "もっと短くする",
      candidate_count: "2"
    )

    assert_equal generated[:job_id], regenerated[:parent_job_id]
    assert_equal 2, regenerated[:candidates].size
  end

  test "validates project consistency, event ownership, bullets, draft message, and style options" do
    @project.related_urls.each { |entry| entry.update_column(:url, "http:/missing-host") }
    @project.related_urls.reload
    @assistant.generate(generation_mode: "generate", candidate_count: 1)
    assert_nil MessageApi::MockClient.instance.requests.last[:event_info][:url]
    assert_not_includes MessageApi::MockClient.instance.requests.last[:event_info][:summary], "missing-host"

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
end
