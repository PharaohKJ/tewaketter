require "test_helper"

class SchedulePresetsTest < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    @user = User.create!(x_uid: "mock:presets", username: "presets", name: "Presets")
    @project = Project.create!(name: "Presets", creator: @user)
    @post = @project.posts.create!(author: @user, title: "Title", body: "Body")

    visit login_path
    fill_in "username", with: "presets"
    find("input[type=submit]").click
    visit project_path(@project, locale: :ja)
    page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "America/Los_Angeles")
  end

  test "presets update each datetime field without submitting and a chosen time can be saved" do
    freeze_browser_time("2128-02-28T15:45:30Z")
    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "New title"
    fill_in "post_body", with: "New body"
    choose "new_post_creation_mode_scheduled"

    within("[data-draft-composer] [data-controller='schedule-preset']") do
      {
        "1時間後" => "2128-02-29T01:45",
        "1日後" => "2128-03-01T00:45",
        "3日後" => "2128-03-03T00:45",
        "今日20時" => "2128-02-29T20:00",
        "明日10時" => "2128-03-01T10:00",
        "明日20時" => "2128-03-01T20:00"
      }.each do |label, expected|
        click_button label
        assert_equal expected, find("input[type='datetime-local']").value
        assert_current_path project_path(@project, locale: :ja)
      end
    end
    assert_equal "New title", find("#post_title").value
    click_button "投稿を作成"
    assert_text "下書きを作成しました。"
    assert_text "New title"
    created_post = @project.posts.order(:id).last
    assert created_post.scheduled?
    assert_equal Time.utc(2128, 3, 1, 11), created_post.scheduled_at.utc

    visit project_post_path(@project, @post, locale: :ja)
    freeze_browser_time("2026-12-31T14:30:00Z")
    fields = all("[data-controller='schedule-preset']")
    assert_equal 2, fields.size
    edit_initial = fields[1].find("input[type='datetime-local']").value
    fields[0].click_button "今日20時"
    assert_equal "2026-12-31T20:00", fields[0].find("input[type='datetime-local']").value
    assert_equal edit_initial, fields[1].find("input[type='datetime-local']").value
    fields[1].click_button "明日10時"
    assert_equal "2027-01-01T10:00", fields[1].find("input[type='datetime-local']").value
    assert_equal "2026-12-31T20:00", fields[0].find("input[type='datetime-local']").value
    assert_current_path project_post_path(@project, @post, locale: :ja)
    assert @post.reload.draft?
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