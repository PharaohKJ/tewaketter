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

  test "auto-updates end datetime from start datetime, warns on reversed range, clears easily, and marks tentative schedule" do
    visit new_project_event_path(@project, locale: :ja)

    # Initially empty: clear buttons are disabled and warning is hidden
    assert find("[data-event-schedule-target='clearStartsAtButton']").disabled?
    assert find("[data-event-schedule-target='clearEndsAtButton']").disabled?
    assert find("[data-event-schedule-target='clearAllButton']").disabled?
    assert_no_selector "[data-event-schedule-target='warning']", visible: true
    assert_no_selector "[data-event-schedule-target='tentativeBadge']", visible: true

    # 1. Start input with empty end -> automatically sets end to start + 8 hours (including crossing midnight)
    set_datetime_input("project_event_starts_at", "2027-01-09T19:00")
    assert_equal "2027-01-10T03:00", find("#project_event_ends_at").value
    assert_selector "[data-event-schedule-target='autoNotice']", text: /\+8 時間/
    assert_not find("[data-event-schedule-target='clearStartsAtButton']").disabled?
    assert_not find("[data-event-schedule-target='clearEndsAtButton']").disabled?

    # 2. Manual end input -> does not modify start time
    set_datetime_input("project_event_ends_at", "2027-01-09T21:00")
    assert_equal "2027-01-09T19:00", find("#project_event_starts_at").value
    assert_equal "2027-01-09T21:00", find("#project_event_ends_at").value
    assert_no_selector "[data-event-schedule-target='warning']", visible: true

    # 3. Updating start time when end time is already set -> preserves previous offset (+2 hours)
    set_datetime_input("project_event_starts_at", "2027-01-10T10:30")
    assert_equal "2027-01-10T12:30", find("#project_event_ends_at").value
    assert_selector "[data-event-schedule-target='autoNotice']", text: /元の間隔/

    # 4. Manual end earlier than start -> shows dynamic warning without modifying start
    set_datetime_input("project_event_ends_at", "2027-01-10T09:00")
    assert_equal "2027-01-10T10:30", find("#project_event_starts_at").value
    assert_selector "[data-event-schedule-target='warning'][role='alert']", text: /終了日時が開始日時より前/
    assert_equal "true", find("#project_event_ends_at")["aria-invalid"]

    # Fixing end time clears the warning
    set_datetime_input("project_event_ends_at", "2027-01-10T13:00")
    assert_no_selector "[data-event-schedule-target='warning']", visible: true
    assert_nil find("#project_event_ends_at")["aria-invalid"]

    # 5. Easy clearing via clear buttons (single field and all)
    find("[data-event-schedule-target='clearEndsAtButton']").click
    assert_equal "", find("#project_event_ends_at").value
    assert_equal "2027-01-10T10:30", find("#project_event_starts_at").value
    assert find("[data-event-schedule-target='clearEndsAtButton']").disabled?

    find("[data-event-schedule-target='clearAllButton']").click
    assert_equal "", find("#project_event_starts_at").value
    assert_equal "", find("#project_event_ends_at").value
    assert find("[data-event-schedule-target='clearAllButton']").disabled?

    # Re-enter start time -> +8 hours applies again when end is unset
    set_datetime_input("project_event_starts_at", "2027-01-09T10:00")
    assert_equal "2027-01-09T18:00", find("#project_event_ends_at").value

    # 6. Mark as tentative and verify live badge + persistence across views & assistant
    check "仮決めの日時（予定・変更の可能性あり）として登録する"
    assert_selector "[data-event-schedule-target='tentativeBadge']", text: "仮決め"

    fill_in "イベント名", with: "BuriKaigi 仮日程会"
    click_button "イベントを追加"

    assert_text "イベントを追加しました。"
    within(find("[data-project-event-card]", text: "BuriKaigi 仮日程会")) do
      assert_text "27/01/09(土) 10:00"
      assert_text "27/01/09(土) 18:00"
      assert_selector "[data-event-tentative-badge]", text: "仮決め"
    end

    # Also clearly shown in Writing Assistant selector and selected event details
    find("[data-draft-composer] summary").click
    within("[data-draft-composer] [data-assistant-project-context]") do
      select "BuriKaigi 仮日程会（27/01/09(土) 10:00・仮決め）", from: "参照するイベント（任意）"
      assert_selector "[data-message-assistant-target='eventDetails'] [data-event-tentative-badge]", text: "仮決め"
    end

    # Edit screen loads initial start time so changing start preserves saved 8h offset
    within(find("[data-project-event-card]", text: "BuriKaigi 仮日程会")) do
      click_link "編集"
    end
    assert_equal "2027-01-09T10:00", find("#project_event_starts_at").value
    assert_equal "2027-01-09T18:00", find("#project_event_ends_at").value
    set_datetime_input("project_event_starts_at", "2027-01-12T11:00")
    assert_equal "2027-01-12T19:00", find("#project_event_ends_at").value
  end

  test "clearing start datetime directly resets previousStartsAt so re-entering start keeps manual end datetime" do
    visit new_project_event_path(@project, locale: :ja)

    set_datetime_input("project_event_starts_at", "2027-01-09T10:00")
    assert_equal "2027-01-09T18:00", find("#project_event_ends_at").value

    # Clear start datetime directly without using the dedicated clear button
    set_datetime_input("project_event_starts_at", "")
    assert_equal "", find("#project_event_starts_at").value
    assert find("[data-event-schedule-target='clearStartsAtButton']").disabled?

    # Change end datetime, then enter a new start datetime -> end datetime must be kept
    set_datetime_input("project_event_ends_at", "2027-01-11T20:00")
    set_datetime_input("project_event_starts_at", "2027-01-11T10:00")
    assert_equal "2027-01-11T20:00", find("#project_event_ends_at").value
    assert_no_selector "[data-event-schedule-target='autoNotice']", visible: true
  end

  test "temporary badInput on start datetime preserves previousStartsAt" do
    visit new_project_event_path(@project, locale: :ja)

    set_datetime_input("project_event_starts_at", "2027-01-09T10:00")
    set_datetime_input("project_event_ends_at", "2027-01-09T12:00")

    # Simulate partial browser edit where datetime-local reports empty value with validity.badInput = true
    page.execute_script(<<~JS)
      const input = document.getElementById("project_event_starts_at")
      Object.defineProperty(input, "validity", {
        configurable: true,
        get: () => ({ badInput: true })
      })
      try {
        input.value = ""
        input.dispatchEvent(new Event("input", { bubbles: true }))
        input.dispatchEvent(new Event("change", { bubbles: true }))
      } finally {
        delete input.validity
      }
    JS

    set_datetime_input("project_event_starts_at", "2027-01-10T15:00")
    assert_equal "2027-01-10T17:00", find("#project_event_ends_at").value
  end

  private

  def set_datetime_input(element_id, value)
    page.execute_script(<<~JS, element_id, value)
      const input = document.getElementById(arguments[0])
      input.value = arguments[1]
      input.dispatchEvent(new Event("input", { bubbles: true }))
      input.dispatchEvent(new Event("change", { bubbles: true }))
    JS
  end

  def after_teardown
    page.driver.quit
    super
  end
end
