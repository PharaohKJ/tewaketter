require "test_helper"

class SchedulePresetsTest < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    @user = User.create!(x_uid: "mock:presets", username: "presets", name: "Presets")
    @project = Project.create!(name: "Presets", creator: @user)
    @post = @project.posts.create!(author: @user, title: "Title", body: "Body")

    project_url = project_path(@project, locale: :ja)
    visit login_path(return_to: project_url)
    fill_in "username", with: "presets"
    find("input[type=submit]").click
    assert_current_path project_url
    page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "America/Los_Angeles")
  end

  test "presets update each datetime field without submitting and a chosen time can be saved" do
    freeze_browser_time("2128-02-28T15:45:30Z")
    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "New title"
    fill_in "post_body", with: "New body"

    within("[data-draft-composer] [data-controller='schedule-preset']") do
      assert_equal "draft", find(:xpath, ".")["data-delivery-mode"]
      assert_equal "true", find("button[data-preset='no_schedule']")["aria-pressed"]
      assert find("input[type='datetime-local']", visible: :all).disabled?
      assert find("input[type='checkbox'][name='post[requires_review]']", visible: :all).disabled?
      assert_selector "[data-schedule-state-badge='disabled']", visible: true
      assert_no_selector "[data-schedule-state-badge='enabled']", visible: true
      assert_selector "[data-review-state-badge='disabled']", visible: true
      assert_no_selector "[data-review-state-badge='enabled']", visible: true

      {
        "1時間後" => "2128-02-29T01:45",
        "1日後" => "2128-03-01T00:45",
        "3日後" => "2128-03-03T00:45",
        "今日20時" => "2128-02-29T20:00",
        "明日10時" => "2128-03-01T10:00",
        "明日20時" => "2128-03-01T20:00"
      }.each do |label, expected|
        click_button label
        assert_equal "scheduled", find(:xpath, ".")["data-delivery-mode"]
        assert_equal "false", find("button[data-preset='no_schedule']")["aria-pressed"]
        assert_not find("input[type='datetime-local']").disabled?
        assert_not find("input[type='checkbox'][name='post[requires_review]']").disabled?
        assert_selector "[data-schedule-state-badge='enabled']", visible: true
        assert_no_selector "[data-schedule-state-badge='disabled']", visible: true
        assert_selector "[data-review-state-badge='enabled']", visible: true
        assert_no_selector "[data-review-state-badge='disabled']", visible: true
        assert_equal expected, find("input[type='datetime-local']").value
        assert_current_path project_path(@project, locale: :ja)
      end

      click_button "予約せず保存"
      assert_equal "draft", find(:xpath, ".")["data-delivery-mode"]
      assert_equal "true", find("button[data-preset='no_schedule']")["aria-pressed"]
      assert find("input[type='datetime-local']", visible: :all).disabled?
      assert find("input[type='checkbox'][name='post[requires_review]']", visible: :all).disabled?
      assert_selector "[data-schedule-state-badge='disabled']", visible: true
      assert_selector "[data-review-state-badge='disabled']", visible: true

      click_button "日時を手動入力"
      assert_equal "scheduled", find(:xpath, ".")["data-delivery-mode"]
      assert_not find("input[type='datetime-local']").disabled?
      assert_not find("input[type='checkbox'][name='post[requires_review]']").disabled?

      click_button "明日20時"
      check "時間がきたとき、レビューOKなら投稿"
    end
    assert_equal "New title", find("#post_title").value
    click_button "投稿を作成"
    assert_text "下書きを作成しました。"
    assert_text "New title"
    created_post = @project.posts.order(:id).last
    assert created_post.scheduled?
    assert created_post.requires_review?
    assert_equal Time.utc(2128, 3, 1, 11), created_post.scheduled_at.utc

    visit project_post_path(@project, @post, locale: :ja)
    freeze_browser_time("2026-12-31T14:30:00Z")
    fields = all("[data-controller='schedule-preset']")
    assert_equal 2, fields.size
    assert fields[0].has_no_button?("予約せず保存")
    assert fields[1].has_button?("予約せず保存")
    assert fields[1].find("input[type='datetime-local']", visible: :all).disabled?
    assert fields[1].find("input[type='checkbox'][name='post[requires_review]']", visible: :all).disabled?
    edit_initial = fields[1].find("input[type='datetime-local']", visible: :all).value
    fields[0].click_button "今日20時"
    assert fields[0].has_no_selector?("button[data-preset][aria-pressed]")
    assert_equal "2026-12-31T20:00", fields[0].find("input[type='datetime-local']").value
    assert_equal edit_initial, fields[1].find("input[type='datetime-local']", visible: :all).value
    assert fields[1].find("input[type='datetime-local']", visible: :all).disabled?
    fields[1].click_button "明日10時"
    assert fields[1].has_selector?("button[data-preset='tomorrow_10'][aria-pressed='true']")
    assert_not fields[1].find("input[type='datetime-local']").disabled?
    assert_not fields[1].find("input[type='checkbox'][name='post[requires_review]']").disabled?
    assert_equal "2027-01-01T10:00", fields[1].find("input[type='datetime-local']").value
    assert_equal "2026-12-31T20:00", fields[0].find("input[type='datetime-local']").value
    assert_current_path project_post_path(@project, @post, locale: :ja)
    assert @post.reload.draft?

    visit project_post_path(@project, created_post, locale: :ja)
    within("form[action='#{project_post_path(@project, created_post)}'] [data-controller='schedule-preset']") do
      assert_equal "scheduled", find(:xpath, ".")["data-delivery-mode"]
      assert_equal "false", find("button[data-preset='no_schedule']")["aria-pressed"]
      assert_not find("input[type='datetime-local']").disabled?
      assert_not find("input[type='checkbox'][name='post[requires_review]']").disabled?
      assert find("input[type='checkbox'][name='post[requires_review]']").checked?
      click_button "予約せず保存"
      assert find("input[type='datetime-local']", visible: :all).disabled?
      assert find("input[type='checkbox'][name='post[requires_review]']", visible: :all).disabled?
    end
    click_button "保存"
    assert_text "下書きを更新しました。"
    created_post.reload
    assert created_post.draft?
    assert_nil created_post.scheduled_at
    assert_not created_post.requires_review?
  end

  test "saving without scheduling creates a draft after switching back from a preset" do
    freeze_browser_time("2128-02-28T15:45:30Z")
    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "Draft only title"
    fill_in "post_body", with: "Draft only body"

    within("[data-draft-composer] [data-controller='schedule-preset']") do
      click_button "1時間後"
      check "時間がきたとき、レビューOKなら投稿"
      click_button "予約せず保存"
      assert_equal "draft", find(:xpath, ".")["data-delivery-mode"]
      assert find("input[type='datetime-local']", visible: :all).disabled?
      assert find("input[type='checkbox'][name='post[requires_review]']", visible: :all).disabled?
    end

    click_button "投稿を作成"
    assert_text "下書きを作成しました。"
    draft_post = @project.posts.order(:id).last
    assert_equal "Draft only title", draft_post.title
    assert draft_post.draft?
    assert_nil draft_post.scheduled_at
    assert_not draft_post.requires_review?
  end

  private

  def after_teardown
    # Quit before Capybara's reset, which uses a wildcard origin unsupported by recent Chrome.
    page.driver.quit
    super
  end

  def freeze_browser_time(timestamp)
    page.execute_script(<<~JS, timestamp)
      const actualDate = Date;
      const fixedTime = actualDate.parse(arguments[0]);
      window.Date = class extends actualDate {
        constructor(...args) { super(...(args.length ? args : [fixedTime])); }
        static now() { return fixedTime; }
      };
    JS
  end
end
