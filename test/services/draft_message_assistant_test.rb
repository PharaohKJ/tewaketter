require "test_helper"

class DraftMessageAssistantTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(x_uid: "mock:writer", username: "writer", name: "Writer")
    @project = Project.create!(
      name: "春の桜フェア",
      summary: "桜ラテを期間限定で販売します",
      related_url: "https://example.com/sakura",
      hashtags: "#桜ラテ #限定",
      creator: @user
    )
    @assistant = DraftMessageAssistant.new(project: @project, user: @user, correlation_id: "corr-test")
  end

  test "generate calls MessageApi with X platform, JST ISO8601 datetimes, and project owner_id" do
    result = @assistant.generate(
      generation_mode: "generate",
      event_name: "春の桜ラテフェア",
      summary: "期間限定ラテ",
      url: "https://example.com/sakura",
      starts_at: "2027-03-20T10:00",
      ends_at: "2027-04-10T20:00",
      venue: "本店",
      candidate_count: "2",
      style_preset_id: "casual",
      style_parameters: { emoji_amount: "none", hashtag_count: "1" },
      style_instruction: "短めに"
    )

    request = MessageApi::MockClient.instance.requests.last
    assert_equal "tewaketter-project-#{@project.id}", request[:owner_id]
    assert_equal "generate", request[:generation_mode]
    assert_equal "x", request[:platform]
    assert_equal "2027-03-20T10:00:00+09:00", request[:event_info][:starts_at]
    assert_equal "2027-04-10T20:00:00+09:00", request[:event_info][:ends_at]
    assert_equal "project-#{@project.id}", request[:event_info][:event_ref]
    assert_equal 2, request[:candidate_count]
    assert_equal({ emoji_amount: "none", hashtag_count: 1 }, request[:style_parameters])
    assert_equal "corr-test", request[:correlation_id]

    assert_equal 2, result[:candidates].size
    assert_equal "x", result[:platform]
  end

  test "generate_from_bullets parses multiline bullets and attaches original text to reflections" do
    result = @assistant.generate(
      generation_mode: "from_bullets",
      bullet_points: "- 3月20日開始\n・桜シロップ使用\n\n  テイクアウト100円引き  ",
      candidate_count: "1"
    )

    request = MessageApi::MockClient.instance.requests.last
    assert_equal "from_bullets", request[:generation_mode]
    assert_equal [ "3月20日開始", "桜シロップ使用", "テイクアウト100円引き" ], request[:bullet_points]

    reflections = result[:candidates].first[:bullet_reflections]
    assert_equal 3, reflections.size
    assert_equal "3月20日開始", reflections.first[:text]
    assert_equal "reflected", reflections.first[:status]
  end

  test "proofread passes draft_message, proofread_level, and optional project event_info" do
    result = @assistant.proofread(
      draft_message: "春のフェアを   開催します",
      proofread_level: "standard",
      use_project_event_info: "1",
      style_preset_id: "polite"
    )

    request = MessageApi::MockClient.instance.requests.last
    assert_equal "proofread", request[:generation_mode]
    assert_equal "x", request[:platform]
    assert_equal "standard", request[:proofread_level]
    assert_equal "春の桜フェア", request[:event_info][:event_name]
    assert_equal "https://example.com/sakura", request[:event_info][:url]

    candidate = result[:candidates].first
    assert_equal "春のフェアを 開催します", candidate[:body]
    assert_equal 1, candidate[:changes].size
  end

  test "regenerate sends job_id, candidate_id, and additional_instruction" do
    generated = @assistant.generate(generation_mode: "generate", event_name: "春フェア", candidate_count: 1)
    regenerated = @assistant.regenerate(
      job_id: generated[:job_id],
      candidate_id: generated[:candidates].first[:candidate_id],
      additional_instruction: "もっと短くする",
      candidate_count: "2"
    )

    assert_equal generated[:job_id], regenerated[:parent_job_id]
    assert_equal 2, regenerated[:candidates].size
  end

  test "validates required fields, datetime order, URLs, and style options" do
    assert_raises(DraftMessageAssistant::ValidationError) { @assistant.generate(generation_mode: "generate", event_name: "") }
    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(
        generation_mode: "generate",
        event_name: "Event",
        starts_at: "2027-04-10T10:00",
        ends_at: "2027-03-20T10:00"
      )
    end
    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(generation_mode: "generate", event_name: "Event", url: "javascript:alert(1)")
    end
    assert_raises(DraftMessageAssistant::ValidationError) { @assistant.generate(generation_mode: "from_bullets", bullet_points: "  \n  ") }
    assert_raises(DraftMessageAssistant::ValidationError) { @assistant.proofread(draft_message: "   ") }
    assert_raises(DraftMessageAssistant::ValidationError) { @assistant.proofread(draft_message: "hello", proofread_level: "extreme") }
    assert_raises(DraftMessageAssistant::ValidationError) { @assistant.regenerate(job_id: "job_1", additional_instruction: "") }
    assert_raises(DraftMessageAssistant::ValidationError) do
      @assistant.generate(generation_mode: "generate", event_name: "Event", style_parameters: { hashtag_count: "-1" })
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
