require "test_helper"

class MessageApiClientTest < ActiveSupport::TestCase
  BASE_URL = "https://api.example.com/dev"
  TOKEN = "test-message-api-token"

  test "MessageApi uses MockClient by default in test and Client in development/production" do
    assert MessageApi.mock_mode?
    assert_instance_of MessageApi::MockClient, MessageApi.client

    custom = Object.new
    MessageApi.client = custom
    assert_same custom, MessageApi.client
    MessageApi.client = nil

    previous_env = Rails.env
    previous_mock = ENV["MESSAGE_API_MOCK_ENABLED"]
    begin
      Rails.env = "development"
      ENV["MESSAGE_API_MOCK_ENABLED"] = nil
      assert_not MessageApi.mock_mode?
      assert_instance_of MessageApi::Client, MessageApi.client

      ENV["MESSAGE_API_MOCK_ENABLED"] = "true"
      assert MessageApi.mock_mode?
      assert_instance_of MessageApi::MockClient, MessageApi.client

      Rails.env = "production"
      ENV["MESSAGE_API_MOCK_ENABLED"] = "true"
      assert_not MessageApi.mock_mode?
      assert_instance_of MessageApi::Client, MessageApi.client
    ensure
      Rails.env = previous_env
      ENV["MESSAGE_API_MOCK_ENABLED"] = previous_mock
    end
  end

  test "health, platforms, and style_presets parse responses and preserve base_url path prefix" do
    health_stub = stub_request(:get, "#{BASE_URL}/health")
      .with { |req| !req.headers.key?("Authorization") }
      .to_return(
        status: 200,
        body: { status: "ok", service: "message-api", version: "0.1.0" }.to_json
      )

    platforms_stub = stub_request(:get, "#{BASE_URL}/v1/platforms")
      .with(headers: { "Authorization" => "Bearer #{TOKEN}", "Accept" => "application/json" })
      .to_return(
        status: 200,
        body: {
          items: [
            {
              id: "x",
              display_name: "X",
              max_length: 280,
              length_counting: "weighted",
              max_hashtags: 5,
              url_length_counting: "fixed_23"
            }
          ]
        }.to_json
      )

    presets_stub = stub_request(:get, "#{BASE_URL}/v1/style-presets")
      .with(headers: { "Authorization" => "Bearer #{TOKEN}" })
      .to_return(
        status: 200,
        body: {
          items: [
            {
              id: "standard",
              display_name: "Standard",
              description: "標準的な文体",
              is_default: true,
              style_parameters: { tone: "friendly", hashtag_count: 3, output_language: "ja" }
            }
          ]
        }.to_json
      )

    client = build_client
    health = client.health
    assert_equal "ok", health.status
    assert_equal "message-api", health.service
    assert_equal "0.1.0", health.version

    platforms = client.platforms
    assert_equal 1, platforms.size
    assert_equal "x", platforms.first.id
    assert_equal 280, platforms.first.max_length

    presets = client.style_presets
    assert_equal 1, presets.size
    assert_equal "standard", presets.first.id
    assert presets.first.is_default
    assert_equal 3, presets.first.style_parameters["hashtag_count"]

    assert_requested health_stub, times: 1
    assert_requested platforms_stub, times: 1
    assert_requested presets_stub, times: 1
  end

  test "generate sends event_info and style options and parses candidates and warnings" do
    captured_body = nil
    stub = stub_request(:post, "#{BASE_URL}/v1/generation-jobs")
      .with(headers: { "Authorization" => "Bearer #{TOKEN}", "Content-Type" => "application/json" })
      .with do |req|
        captured_body = JSON.parse(req.body)
        true
      end
      .to_return(
        status: 200,
        body: {
          job_id: "job_01TESTGEN",
          parent_job_id: nil,
          status: "succeeded",
          message_type: "sns_post",
          generation_mode: "generate",
          platform: "x",
          style_parameters: {
            tone: "casual",
            writing_style: "conversational",
            length: "short",
            emoji_amount: "none",
            hashtag_count: 0,
            output_language: "ja"
          },
          proofread_level: nil,
          reference_messages: [],
          candidates: [
            {
              candidate_id: "cand_01TEST",
              body: "春フェア開催中！ #春フェア",
              hashtags: [ "#春フェア" ],
              length: 25,
              warnings: [
                {
                  kind: "consistency",
                  message: "URL が本文に記載されていません",
                  details: nil,
                  consistency: {
                    kind: "missing",
                    target: "candidate",
                    event_field: "url",
                    event_values: [ "https://example.com/fair" ],
                    value_type: nil,
                    matched_text: nil,
                    start: nil,
                    end: nil
                  }
                }
              ],
              bullet_reflections: nil,
              changes: nil
            }
          ],
          warnings: [],
          error: nil,
          correlation_id: "corr-123",
          created_at: "2026-12-20T00:00:00+00:00",
          updated_at: "2026-12-20T00:00:01+00:00"
        }.to_json
      )

    result = build_client.generate(
      owner_id: "tewaketter-project-1",
      event_info: {
        event_name: "春フェア",
        url: "https://example.com/fair",
        venue: "",
        extra_fields: [ { key: "今回の案内内容", value: "早めの申込を呼びかける" } ]
      },
      candidate_count: 2,
      style_preset_id: "casual",
      style_parameters: { emoji_amount: "none", hashtag_count: 0 },
      style_instruction: "短くまとめる",
      correlation_id: "corr-123"
    )

    assert_requested stub, times: 1
    assert_equal "generate", captured_body["generation_mode"]
    assert_equal "x", captured_body["platform"]
    assert_equal(
      {
        "event_name" => "春フェア",
        "url" => "https://example.com/fair",
        "extra_fields" => [ { "key" => "今回の案内内容", "value" => "早めの申込を呼びかける" } ]
      },
      captured_body["event_info"]
    )
    assert_equal({ "emoji_amount" => "none", "hashtag_count" => 0 }, captured_body["style_parameters"])
    assert_equal "短くまとめる", captured_body["style_instruction"]
    assert captured_body["idempotency_key"].present?

    assert_equal "job_01TESTGEN", result.job_id
    assert_equal "succeeded", result.status
    assert_equal 1, result.candidates.size
    candidate = result.candidates.first
    assert_equal "cand_01TEST", candidate.candidate_id
    assert_equal [ "#春フェア" ], candidate.hashtags
    assert_equal "consistency", candidate.warnings.first.kind
    assert_equal "missing", candidate.warnings.first.consistency.kind
    assert_equal "url", candidate.warnings.first.consistency.event_field
  end

  test "generate_from_bullets parses bullet_reflections" do
    stub = stub_request(:post, "#{BASE_URL}/v1/generation-jobs")
      .with do |req|
        body = JSON.parse(req.body)
        body["generation_mode"] == "from_bullets" &&
          body["bullet_points"] == [ "3月20日開始", "テイクアウト100円引き" ]
      end
      .to_return(
        status: 200,
        body: {
          job_id: "job_01BULLET",
          status: "succeeded",
          generation_mode: "from_bullets",
          platform: "x",
          style_parameters: {},
          candidates: [
            {
              candidate_id: "cand_01BULLET",
              body: "3月20日開始！テイクアウト100円引きです",
              hashtags: [],
              length: 39,
              warnings: [],
              bullet_reflections: [
                { index: 1, status: "reflected" },
                { index: 2, status: "not_reflected" }
              ],
              changes: nil
            }
          ],
          warnings: []
        }.to_json
      )

    result = build_client.generate_from_bullets(
      owner_id: "owner-1",
      bullet_points: [ "3月20日開始", "テイクアウト100円引き" ]
    )

    assert_requested stub, times: 1
    reflections = result.candidates.first.bullet_reflections
    assert_equal 2, reflections.size
    assert_equal "reflected", reflections.first.status
    assert_equal "not_reflected", reflections.second.status
  end

  test "proofread and regenerate parse changes and parent_job_id" do
    proof_stub = stub_request(:post, "#{BASE_URL}/v1/generation-jobs")
      .with do |req|
        body = JSON.parse(req.body)
        body["generation_mode"] == "proofread" &&
          body["draft_message"] == "ご堤供します" &&
          body["proofread_level"] == "standard"
      end
      .to_return(
        status: 200,
        body: {
          job_id: "job_01PROOF",
          status: "succeeded",
          generation_mode: "proofread",
          platform: "x",
          proofread_level: "standard",
          style_parameters: {},
          candidates: [
            {
              candidate_id: "cand_01PROOF",
              body: "ご提供します",
              hashtags: [],
              length: 12,
              warnings: [],
              bullet_reflections: nil,
              changes: [
                { before: "堤", after: "提", start: 1, end: 2, kind: "typo", reason: "誤字を修正しました" }
              ]
            }
          ],
          warnings: []
        }.to_json
      )

    regen_stub = stub_request(:post, "#{BASE_URL}/v1/generation-jobs/job_01PROOF/regenerations")
      .with do |req|
        body = JSON.parse(req.body)
        body["additional_instruction"] == "もう少しカジュアルに" &&
          body["candidate_id"] == "cand_01PROOF"
      end
      .to_return(
        status: 200,
        body: {
          job_id: "job_02REGEN",
          parent_job_id: "job_01PROOF",
          status: "succeeded",
          generation_mode: "proofread",
          platform: "x",
          style_parameters: {},
          candidates: [
            {
              candidate_id: "cand_02REGEN",
              body: "ご用意してます！",
              hashtags: [],
              length: 16,
              warnings: [],
              bullet_reflections: nil,
              changes: nil
            }
          ],
          warnings: []
        }.to_json
      )

    client = build_client
    proof = client.proofread(owner_id: "owner-1", draft_message: "ご堤供します", proofread_level: "standard")
    assert_requested proof_stub, times: 1
    change = proof.candidates.first.changes.first
    assert_equal "堤", change.before
    assert_equal "提", change.after
    assert_equal "typo", change.kind

    regen = client.regenerate(
      job_id: "job_01PROOF",
      owner_id: "owner-1",
      additional_instruction: "もう少しカジュアルに",
      candidate_id: "cand_01PROOF"
    )
    assert_requested regen_stub, times: 1
    assert_equal "job_02REGEN", regen.job_id
    assert_equal "job_01PROOF", regen.parent_job_id
  end

  test "retries retryable errors and 202 with the same idempotency_key and respects Retry-After" do
    sleeps = []
    seen_keys = []
    stub_request(:post, "#{BASE_URL}/v1/generation-jobs")
      .with do |req|
        seen_keys << JSON.parse(req.body)["idempotency_key"]
        true
      end
      .to_return(
        {
          status: 429,
          headers: { "Retry-After" => "2" },
          body: { error_code: "rate_limit_exceeded", message: "Too fast", retryable: true }.to_json
        },
        {
          status: 503,
          body: { error_code: "model_unavailable", message: "Busy", retryable: true, job_id: "job_retry" }.to_json
        },
        {
          status: 200,
          body: {
            job_id: "job_success",
            status: "succeeded",
            generation_mode: "generate",
            platform: "x",
            style_parameters: {},
            candidates: [],
            warnings: []
          }.to_json
        }
      )

    client = build_client(max_attempts: 4, sleeper: ->(seconds) { sleeps << seconds })
    result = client.generate(owner_id: "owner-1", event_info: { event_name: "Retry Event" })

    assert_equal "job_success", result.job_id
    assert_equal 3, seen_keys.size
    assert_equal 1, seen_keys.uniq.size
    assert_equal [ 2, 2 ], sleeps
  end

  test "retries network timeouts with the same idempotency_key and raises TimeoutError when exhausted" do
    sleeps = []
    seen_keys = []
    stub_request(:post, "#{BASE_URL}/v1/generation-jobs")
      .with do |req|
        seen_keys << JSON.parse(req.body)["idempotency_key"]
        true
      end
      .to_timeout

    client = build_client(max_attempts: 3, sleeper: ->(seconds) { sleeps << seconds })
    error = assert_raises(MessageApi::TimeoutError) do
      client.generate(owner_id: "owner-1", event_info: { event_name: "Timeout Event" })
    end

    assert error.retryable?
    assert_equal "timeout", error.error_code
    assert_equal 3, seen_keys.size
    assert_equal 1, seen_keys.uniq.size
    assert_equal [ 1, 2 ], sleeps
  end

  test "classifies non-retryable HTTP errors without retrying" do
    client = build_client(max_attempts: 3, sleeper: ->(_) { flunk "Should not retry non-retryable error" })

    cases = [
      [ 400, { error_code: "invalid_request", message: "Bad input", retryable: false, errors: [ { field: "event_info.event_name", reason: "required" } ] }, MessageApi::InvalidRequestError ],
      [ 401, { error_code: "unauthorized", message: "Invalid token", retryable: false }, MessageApi::AuthenticationError ],
      [ 403, { error_code: "forbidden", message: "Denied", retryable: false }, MessageApi::ForbiddenError ],
      [ 404, { error_code: "not_found", message: "Missing", retryable: false }, MessageApi::NotFoundError ],
      [ 409, { error_code: "idempotency_key_conflict", message: "Conflict", retryable: false }, MessageApi::ConflictError ],
      [ 413, { error_code: "request_too_large", message: "Too large", retryable: false }, MessageApi::PayloadTooLargeError ],
      [ 422, { error_code: "length_limit_unmet", message: "Too long", retryable: false, job_id: "job_422" }, MessageApi::UnprocessableEntityError ],
      [ 429, { error_code: "daily_quota_exceeded", message: "Quota full", retryable: false, quota_reset_at: "2026-12-21T00:00:00+09:00" }, MessageApi::QuotaExceededError ],
      [ 500, { error_code: "internal_error", message: "Server failure", retryable: false }, MessageApi::ServerError ]
    ]

    cases.each do |status, body, expected_class|
      WebMock.reset!
      stub = stub_request(:post, "#{BASE_URL}/v1/generation-jobs").to_return(status: status, body: body.to_json)
      error = assert_raises(expected_class) do
        client.generate(owner_id: "owner-1", event_info: { event_name: "Test" })
      end

      assert_requested stub, times: 1
      assert_equal status, error.status
      assert_equal body[:error_code], error.error_code
      assert_not error.retryable?
      assert_equal "job_422", error.job_id if status == 422
      assert_not_nil error.quota_reset_at if status == 429
      assert_equal "event_info.event_name", error.errors.first["field"] if status == 400
    end
  end

  test "retries 202 accepted responses and raises TimeoutError when still processing" do
    sleeps = []
    stub = stub_request(:post, "#{BASE_URL}/v1/generation-jobs")
      .to_return(status: 202, body: { job_id: "job_pending", status: "processing" }.to_json)

    client = build_client(max_attempts: 2, sleeper: ->(seconds) { sleeps << seconds })
    error = assert_raises(MessageApi::TimeoutError) do
      client.generate(owner_id: "owner-1", event_info: { event_name: "Pending" })
    end

    assert_requested stub, times: 2
    assert_equal 202, error.status
    assert_equal "processing", error.error_code
    assert error.retryable?
    assert_equal [ 1 ], sleeps
  end

  test "generation_job, list_candidates, and candidate fetch and encode path/query parameters" do
    job_stub = stub_request(:get, "#{BASE_URL}/v1/generation-jobs/job_01ABC")
      .to_return(
        status: 200,
        body: {
          job_id: "job_01ABC",
          status: "succeeded",
          generation_mode: "generate",
          platform: "x",
          style_parameters: {},
          candidates: [],
          warnings: []
        }.to_json
      )

    list_stub = stub_request(:get, "#{BASE_URL}/v1/candidates")
      .with(query: { owner_id: "owner-1", platform: "x", limit: "5" })
      .to_return(
        status: 200,
        body: {
          items: [
            {
              candidate_id: "cand_01ABC",
              job_id: "job_01ABC",
              body: "テスト投稿",
              generation_mode: "generate",
              platform: "x",
              event_name: "テスト",
              event_ref: "evt-1",
              created_at: "2026-12-20T00:00:00+00:00"
            }
          ],
          next_cursor: "cursor-next"
        }.to_json
      )

    cand_stub = stub_request(:get, "#{BASE_URL}/v1/candidates/cand_01ABC")
      .to_return(
        status: 200,
        body: {
          candidate_id: "cand_01ABC",
          body: "テスト投稿",
          hashtags: [],
          length: 10,
          warnings: [],
          bullet_reflections: nil,
          changes: nil
        }.to_json
      )

    client = build_client
    assert_equal "job_01ABC", client.generation_job("job_01ABC").job_id
    page = client.list_candidates(owner_id: "owner-1", platform: "x", limit: 5)
    assert_equal 1, page.items.size
    assert_equal "cursor-next", page.next_cursor
    assert_equal "テスト投稿", client.candidate("cand_01ABC").body

    assert_requested job_stub, times: 1
    assert_requested list_stub, times: 1
    assert_requested cand_stub, times: 1
  end

  test "raises ConfigurationError when base_url or token is missing" do
    assert_raises(MessageApi::ConfigurationError) do
      MessageApi::Client.new(base_url: "", token: TOKEN).health
    end

    assert_raises(MessageApi::ConfigurationError) do
      MessageApi::Client.new(base_url: BASE_URL, token: "").style_presets
    end
  end

  test "MockClient supports generate, from_bullets, proofread, regenerate, lookup, and queued errors" do
    client = MessageApi::MockClient.instance

    gen = client.generate(owner_id: "owner-1", event_info: { event_name: "春フェス", summary: "楽しいイベント" }, candidate_count: 2)
    assert_equal 2, gen.candidates.size
    assert_equal gen.job_id, client.generation_job(gen.job_id).job_id

    bullets = client.generate_from_bullets(owner_id: "owner-1", bullet_points: [ "要点A", "要点B" ], candidate_count: 1)
    assert_equal 2, bullets.candidates.first.bullet_reflections.size

    proof = client.proofread(owner_id: "owner-1", draft_message: "こんにちは   世界")
    assert_equal "こんにちは 世界", proof.candidates.first.body
    assert_equal 1, proof.candidates.first.changes.size

    regen = client.regenerate(job_id: gen.job_id, owner_id: "owner-1", additional_instruction: "短くする")
    assert_equal gen.job_id, regen.parent_job_id

    page = client.list_candidates(owner_id: "owner-1")
    assert page.items.size >= 5

    queued_error = MessageApi::RateLimitError.new("limited", status: 429, error_code: "rate_limit_exceeded", retryable: true)
    client.enqueue_error(queued_error)
    assert_same queued_error, assert_raises(MessageApi::RateLimitError) { client.style_presets }
  end

  private

  def build_client(max_attempts: 2, sleeper: ->(_) { })
    MessageApi::Client.new(
      base_url: BASE_URL,
      token: TOKEN,
      max_attempts: max_attempts,
      sleeper: sleeper
    )
  end
end
