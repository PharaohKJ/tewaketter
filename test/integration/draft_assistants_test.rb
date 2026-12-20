require "test_helper"

class DraftAssistantsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = User.create!(x_uid: "mock:admin", username: "admin", name: "Admin")
    @participant = User.create!(x_uid: "mock:member", username: "member", name: "Member")
    @outsider = User.create!(x_uid: "mock:outsider", username: "outsider", name: "Outsider")
    @project = Project.create!(
      name: "Campaign",
      summary: "Spring launch campaign",
      related_url: "https://example.com/campaign",
      creator: @admin
    )
    @project.memberships.create!(user: @participant, role: :participant)
  end

  test "unauthenticated requests receive 401 JSON" do
    post generate_project_draft_assistant_path(@project),
         params: { assistant: { generation_mode: "generate", event_name: "Test" } },
         as: :json

    assert_response :unauthorized
    body = JSON.parse(response.body)
    assert_equal false, body["ok"]
    assert body["error"].present?
  end

  test "non-members receive 403 JSON" do
    post session_path, params: { username: "outsider" }

    post generate_project_draft_assistant_path(@project),
         params: { assistant: { generation_mode: "generate", event_name: "Test" } },
         as: :json

    assert_response :forbidden
    body = JSON.parse(response.body)
    assert_equal false, body["ok"]
    assert_empty MessageApi::MockClient.instance.requests
  end

  test "project members can generate, generate from bullets, proofread, and regenerate X posts" do
    post session_path, params: { username: "member" }

    post generate_project_draft_assistant_path(@project),
         params: {
           assistant: {
             generation_mode: "generate",
             event_name: "新機能リリース",
             summary: "本日公開しました",
             candidate_count: 2,
             style_preset_id: "standard"
           }
         },
         as: :json
    assert_response :success
    gen_body = JSON.parse(response.body)
    assert_equal true, gen_body["ok"]
    assert_equal 2, gen_body.dig("result", "candidates").size
    job_id = gen_body.dig("result", "job_id")
    candidate_id = gen_body.dig("result", "candidates", 0, "candidate_id")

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
             use_project_event_info: "1"
           }
         },
         as: :json
    assert_response :success
    proof_body = JSON.parse(response.body)
    assert_equal true, proof_body["ok"]
    assert_equal "本日 リリースします", proof_body.dig("result", "candidates", 0, "body")
    assert_equal 1, proof_body.dig("result", "candidates", 0, "changes").size

    post regenerate_project_draft_assistant_path(@project),
         params: {
           assistant: {
             job_id: job_id,
             candidate_id: candidate_id,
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
  end

  test "returns 422 JSON for validation errors and maps API errors" do
    post session_path, params: { username: "admin" }

    post proofread_project_draft_assistant_path(@project),
         params: { assistant: { draft_message: "" } },
         as: :json
    assert_response :unprocessable_entity
    assert_equal false, JSON.parse(response.body)["ok"]

    MessageApi::MockClient.instance.enqueue_error(
      MessageApi::UnprocessableEntityError.new("Too long", status: 422, error_code: "length_limit_unmet")
    )
    post generate_project_draft_assistant_path(@project),
         params: { assistant: { generation_mode: "generate", event_name: "Long Event" } },
         as: :json
    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert_equal false, body["ok"]
    assert_equal "length_limit_unmet", body["error_code"]
  end
end
