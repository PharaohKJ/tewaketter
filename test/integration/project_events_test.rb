require "test_helper"

class ProjectEventsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = User.create!(x_uid: "mock:admin", username: "admin", name: "Admin")
    @participant = User.create!(x_uid: "mock:member", username: "member", name: "Member")
    @outsider = User.create!(x_uid: "mock:outsider", username: "outsider", name: "Outsider")
    @project = Project.create!(name: "Community PR", creator: @admin)
    @project.memberships.create!(user: @participant, role: :participant)
    @other_project = Project.create!(name: "Other Project", creator: @outsider)
    @other_event = @other_project.events.create!(name: "Secret Event")
  end

  test "participants and admins can register, edit, and delete multiple events" do
    post session_path, params: { username: "member" }

    get new_project_event_path(@project)
    assert_response :success
    assert_select "[data-event-assistant-notice]", text: /X用文章アシスタント/
    assert_select "[data-audience-use-cases]", text: /プロジェクトの運営メンバーではなく/
    assert_select "[data-audience-use-cases] li", text: /文章生成:/
    assert_select "[data-audience-use-cases] li", text: /下書き校正:/

    post project_events_path(@project), params: {
      project_event: {
        name: "キックオフ勉強会",
        description: "プロジェクトの開始を祝う勉強会です。",
        starts_at: "2027-05-01T19:00",
        ends_at: "2027-05-01T21:00",
        venue: "オンライン",
        organizer: "コミュニティ運営",
        audience: "Ruby/Rails 初心者",
        url: "https://example.com/events/kickoff"
      }
    }
    assert_redirected_to project_path(@project)

    post project_events_path(@project), params: {
      project_event: {
        name: "夏フェス本祭",
        starts_at: "2027-08-10T10:00",
        venue: "東京会場"
      }
    }
    assert_redirected_to project_path(@project)
    assert_equal 2, @project.events.count

    event = @project.events.find_by!(name: "キックオフ勉強会")

    get project_events_path(@project)
    assert_response :success
    assert_select "[data-project-event-card]", count: 2
    assert_select "h2", text: "キックオフ勉強会"
    assert_select "h2", text: "夏フェス本祭"

    patch project_event_path(@project, event), params: {
      project_event: {
        name: "キックオフ勉強会（改）",
        venue: "渋谷スタジオ"
      }
    }
    assert_redirected_to project_path(@project)
    assert_equal "キックオフ勉強会（改）", event.reload.name
    assert_equal "渋谷スタジオ", event.venue

    # Invalid datetime order returns 422
    patch project_event_path(@project, event), params: {
      project_event: {
        starts_at: "2027-05-02T10:00",
        ends_at: "2027-05-01T10:00"
      }
    }
    assert_response :unprocessable_entity
    assert_select "input[name='project_event[venue]'][value='渋谷スタジオ']"

    delete project_event_path(@project, event)
    assert_redirected_to project_path(@project)
    assert_equal 1, @project.events.count
  end

  test "renders event form audience use cases in English" do
    post session_path, params: { username: "admin" }

    get new_project_event_path(@project, locale: :en)
    assert_response :success
    assert_select "[data-event-assistant-notice]", text: /automatically sent to the X Post Writing Assistant/
    assert_select "label[for='project_event_audience']", text: /Target Audience/
    assert_select "[data-audience-use-cases]", text: /not the internal project members/
    assert_select "[data-audience-use-cases] li", text: /Draft generation:/
    assert_select "[data-audience-use-cases] li", text: /Proofreading:/
  end

  test "non-members cannot access project events and cross-project event ids return 404" do
    post session_path, params: { username: "outsider" }

    get project_events_path(@project)
    assert_redirected_to projects_path

    post project_events_path(@project), params: { project_event: { name: "Unauthorized" } }
    assert_redirected_to projects_path
    assert_equal 0, @project.events.count

    post session_path, params: { username: "admin" }
    get edit_project_event_path(@project, @other_event)
    assert_response :not_found
  end
end
