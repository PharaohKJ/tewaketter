require "test_helper"

class ProjectEventsSystemTest < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    @admin = User.create!(x_uid: "mock:admin", username: "admin", name: "Admin")
    @participant = User.create!(x_uid: "mock:member", username: "member", name: "Member")
    @project = Project.create!(name: "広報プロジェクト", creator: @admin)
    @project.memberships.create!(user: @participant, role: :participant)

    visit login_path(locale: :ja)
    fill_in "username", with: "member"
    find("input[type=submit]").click
    assert_text "@member としてログインしました（モック）。"
  end

  test "project member can register multiple events, edit one, and delete one" do
    visit project_path(@project, locale: :ja)
    within("[data-project-events]") do
      assert_text "まだイベントが登録されていません。"
      click_link "＋ イベントを追加"
    end

    assert_selector "[data-audience-use-cases]", text: /プロジェクトの運営メンバーではなく/
    fill_in "イベント名", with: "第1回もくもく会"
    fill_in "イベントの説明（任意）", with: "開発者同士で作業する会です。"
    fill_in "場所（任意）", with: "渋谷コワーキング"
    fill_in "主催者（任意）", with: "運営コミュニティ"
    fill_in "対象者（想定読者・参加対象者・任意）", with: "Ruby・Rails 開発者"
    fill_in "イベント個別URL（任意）", with: "https://example.com/events/1"
    click_button "イベントを追加"

    assert_text "イベントを追加しました。"
    within("[data-project-events]") do
      assert_selector "[data-project-event-card]", count: 1
      assert_text "第1回もくもく会"
      assert_text "渋谷コワーキング"
      assert_text "Ruby・Rails 開発者"
      click_link "＋ イベントを追加"
    end

    fill_in "イベント名", with: "第2回LT大会"
    fill_in "場所（任意）", with: "オンライン"
    click_button "イベントを追加"

    assert_text "イベントを追加しました。"
    within("[data-project-events]") do
      assert_selector "[data-project-event-card]", count: 2
      assert_text "第1回もくもく会"
      assert_text "第2回LT大会"
    end

    within(find("[data-project-event-card]", text: "第1回もくもく会")) do
      click_link "編集"
    end
    fill_in "場所（任意）", with: "新宿ホール"
    click_button "変更を保存"

    assert_text "イベントを更新しました。"
    within(find("[data-project-event-card]", text: "第1回もくもく会")) do
      assert_text "新宿ホール"
    end

    within(find("[data-project-event-card]", text: "第2回LT大会")) do
      accept_confirm { click_button "削除" }
    end

    assert_text "イベントを削除しました。"
    within("[data-project-events]") do
      assert_selector "[data-project-event-card]", count: 1
      assert_no_text "第2回LT大会"
    end
  end

  private

  def after_teardown
    page.driver.quit
    super
  end
end
