require "test_helper"

class DraftAssistantsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = User.create!(x_uid: "mock:admin", username: "admin", name: "Admin")
    @participant = User.create!(x_uid: "mock:member", username: "member", name: "Member")
    @outsider = User.create!(x_uid: "mock:outsider", username: "outsider", name: "Outsider")
    @project = Project.create!(
      name: "Campaign",
      description: "Spring launch campaign",
      related_urls_attributes: [
        { label: "メインページ", url: "https://example.com/campaign" },
        { label: "FAQ", url: "https://example.com/faq" }
      ],
      hashtags: "#Campaign #Spring",
      creator: @admin
    )
    @event = @project.events.create!(
      name: "Spring Launch Meetup",
      starts_at: Time.zone.parse("2027-03-20T10:00"),
      ends_at: Time.zone.parse("2027-04-10T20:00"),
      venue: "Online",
      organizer: "Product Team",
      audience: "Developers",
      hashtags: "#LaunchMeetup"
    )
    @project.memberships.create!(user: @participant, role: :participant)
  end

  test "unauthenticated requests receive 401 JSON" do
    post generate_project_draft_assistant_path(@project),
         params: { assistant: { generation_mode: "generate" } },
         as: :json

    assert_response :unauthorized
    body = JSON.parse(response.body)
    assert_equal false, body["ok"]
    assert body["error"].present?
  end

  test "non-members receive 403 JSON" do
    post session_path, params: { username: "outsider" }

    post generate_project_draft_assistant_path(@project),
         params: { assistant: { generation_mode: "generate" } },
         as: :json

    assert_response :forbidden
    body = JSON.parse(response.body)
    assert_equal false, body["ok"]
    assert_empty MessageApi::MockClient.instance.requests
  end

  test "project members can generate using project settings, generate from bullets, proofread, and regenerate X posts" do
    post session_path, params: { username: "member" }

    post generate_project_draft_assistant_path(@project),
         params: {
           assistant: {
             generation_mode: "generate",
             event_id: @event.id,
             event_name: "Overridden Name Should Be Ignored",
             venue: "Ignored Venue",
             announcement_instruction: "参加申込受付の開始を案内してください",
             hashtag_mode: "registered_only",
             candidate_count: 2,
             style_preset_id: "standard",
             style_instruction: "末尾に公式リンクへの誘導を入れる"
           }
         },
         as: :json
     assert_response :success
     gen_body = JSON.parse(response.body)
     assert_equal true, gen_body["ok"]
     assert_equal 2, gen_body.dig("result", "candidates").size
     assert_equal [ "#Campaign", "#Spring", "#LaunchMeetup" ], gen_body.dig("result", "candidates", 0, "hashtags")
     job_id = gen_body.dig("result", "job_id")
     candidate_id = gen_body.dig("result", "candidates", 0, "candidate_id")

     gen_request = MessageApi::MockClient.instance.requests.last
     assert_equal "Spring Launch Meetup", gen_request.dig(:event_info, :event_name)
     assert_includes gen_request.dig(:event_info, :summary), "Spring launch campaign"
     extra_fields = gen_request.dig(:event_info, :extra_fields)
     assert_includes extra_fields, { key: "今回の案内内容", value: "参加申込受付の開始を案内してください" }
     assert_includes extra_fields, { key: "関連URL（メインページ）", value: "https://example.com/campaign" }
     assert_includes extra_fields, { key: "関連URL（FAQ）", value: "https://example.com/faq" }
     assert_equal({ hashtag_count: 0 }, gen_request[:style_parameters])
     assert_equal "https://example.com/campaign", gen_request.dig(:event_info, :url)
     assert_equal "2027-03-20T10:00:00+09:00", gen_request.dig(:event_info, :starts_at)
     assert_equal "2027-04-10T20:00:00+09:00", gen_request.dig(:event_info, :ends_at)
     assert_equal "Online", gen_request.dig(:event_info, :venue)
     assert_equal "Product Team", gen_request.dig(:event_info, :organizer)
     assert_equal "Developers", gen_request.dig(:event_info, :audience)
     assert_equal "末尾に公式リンクへの誘導を入れる", gen_request[:style_instruction]

    post generate_project_draft_assistant_path(@project),
         params: {
           assistant: {
             generation_mode: "from_bullets",
             bullet_points: "ポイント1\nポイント2",
             candidate_count: 1
           }
         },
         as: :json
    assert_response :success
    bullet_body = JSON.parse(response.body)
    assert_equal true, bullet_body["ok"]
    assert_equal 2, bullet_body.dig("result", "candidates", 0, "bullet_reflections").size

    post proofread_project_draft_assistant_path(@project),
         params: {
           assistant: {
             draft_message: "本日   リリースします",
             proofread_level: "standard",
             event_id: @event.id,
             use_project_event_info: "1"
           }
         },
         as: :json
    assert_response :success
    proof_body = JSON.parse(response.body)
    assert_equal true, proof_body["ok"]
    assert_equal "本日 リリースします", proof_body.dig("result", "candidates", 0, "body")
    assert_equal 1, proof_body.dig("result", "candidates", 0, "changes").size
    proof_request = MessageApi::MockClient.instance.requests.last
    assert_equal "Spring Launch Meetup", proof_request.dig(:event_info, :event_name)
    assert_includes proof_request.dig(:event_info, :extra_fields), { key: "ハッシュタグ", value: "#Campaign #Spring #LaunchMeetup" }

    post regenerate_project_draft_assistant_path(@project),
         params: {
           assistant: {
             job_id: job_id,
             candidate_id: candidate_id,
             event_id: @event.id,
             hashtag_mode: "registered_only",
             additional_instruction: "もっと元気な印象にする",
             candidate_count: 1
           }
         },
         as: :json
    assert_response :success
    regen_body = JSON.parse(response.body)
    assert_equal true, regen_body["ok"]
    assert_equal job_id, regen_body.dig("result", "parent_job_id")
    assert_equal 1, regen_body.dig("result", "candidates").size
    assert_equal [ "#Campaign", "#Spring", "#LaunchMeetup" ], regen_body.dig("result", "candidates", 0, "hashtags")

    post regenerate_project_draft_assistant_path(@project),
         params: {
           assistant: {
             job_id: job_id,
             candidate_id: candidate_id,
             event_id: @event.id,
             use_project_event_info: "0",
             hashtag_mode: "ai",
             source_hashtag_mode: "registered_only",
             style_preset_id: "polite",
             additional_instruction: "AIタグを付けて短く",
             candidate_count: 1
           }
         },
         as: :json
    assert_response :success
    ai_regen_body = JSON.parse(response.body)
    assert_equal false, ai_regen_body.dig("result", "use_project_event_info")
    assert_nil ai_regen_body.dig("result", "event_id")
    assert_equal({ hashtag_count: 2 }, MessageApi::MockClient.instance.requests.last[:style_parameters])
  end

  test "returns 422 JSON for validation errors, invalid event_id, and maps API errors" do
    post session_path, params: { username: "admin" }

    other_project = Project.create!(name: "Other", creator: @outsider)
    other_event = other_project.events.create!(name: "Foreign Event")
    post generate_project_draft_assistant_path(@project),
         params: { assistant: { generation_mode: "generate", event_id: other_event.id } },
         as: :json
    assert_response :unprocessable_entity
    assert_equal false, JSON.parse(response.body)["ok"]

    post proofread_project_draft_assistant_path(@project),
         params: { assistant: { draft_message: "" } },
         as: :json
    assert_response :unprocessable_entity
    assert_equal false, JSON.parse(response.body)["ok"]

    MessageApi::MockClient.instance.enqueue_error(
      MessageApi::UnprocessableEntityError.new("Too long", status: 422, error_code: "length_limit_unmet")
    )
    post generate_project_draft_assistant_path(@project),
         params: { assistant: { generation_mode: "generate" } },
         as: :json
    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert_equal false, body["ok"]
    assert_equal "length_limit_unmet", body["error_code"]
  end
end
