require "test_helper"

class StatusTrackerAccessibilityTest < ActionDispatch::SystemTestCase
  DESKTOP_HOVER_BLINK_SETTINGS =
    "--blink-settings=primaryHoverType=2,availableHoverTypes=2,primaryPointerType=4,availablePointerTypes=4"
  WINDOW_SIZE_ARGUMENT = "--window-size=1400,1000"

  # Use a dedicated driver name so Capybara does not reuse a cached :selenium session
  # from earlier system tests without these Chrome flags.
  driven_by :selenium,
            using: :headless_chrome,
            screen_size: [ 1400, 1000 ],
            options: { name: :selenium_headless_chrome_desktop_hover } do |driver_options|
    # Linux headless Chrome without a physical mouse reports (hover: none), which prevents
    # Tailwind CSS v4's @media (hover: hover) group-hover rules from matching in CI.
    driver_options.add_argument(DESKTOP_HOVER_BLINK_SETTINGS) unless driver_options.args.include?(DESKTOP_HOVER_BLINK_SETTINGS)
    driver_options.add_argument(WINDOW_SIZE_ARGUMENT) unless driver_options.args.include?(WINDOW_SIZE_ARGUMENT)
  end

  setup do
    @user = User.create!(x_uid: "mock:tracker_a11y", username: "tracker_a11y", name: "Tracker A11y")
    @project = Project.create!(name: "Tracker A11y Project", creator: @user)
    @expired_post = @project.posts.create!(author: @user, title: "Expired Post", body: "Expired body", status: :expired)
    @immediate_published = @project.posts.create!(
      author: @user,
      title: "Immediate Published",
      body: "Published body",
      status: :published,
      publishing_path: :immediate,
      posted_at: 10.minutes.ago
    )

    visit login_path(locale: :ja)
    fill_in "username", with: "tracker_a11y"
    find("input[type=submit]").click
    assert_text "@tracker_a11y としてログインしました（モック）。"
  end

  test "keyboard users can focus tracker steps to reveal tooltips, dismiss with Escape, and reopen on detail and list pages" do
    visit project_post_path(@project, @expired_post, locale: :ja)

    # Visible current step summary exposes stop reason on detail view
    assert_selector "[data-post-status-tracker='expired'] [data-tracker-current-summary]",
                    text: "NGレビューがあったため予約時刻の投稿が中止されました"

    expired_button = find("li[data-tracker-step='expired'] button[type='button']")
    expired_tooltip_id = expired_button["aria-describedby"]
    assert_no_selector "##{expired_tooltip_id}", visible: true

    # Focusing step via keyboard reveals its tooltip
    page.execute_script("arguments[0].focus()", expired_button.native)
    assert_selector "##{expired_tooltip_id}[role='tooltip']",
                    visible: true,
                    text: "NGレビューがあったため予約時刻の投稿が中止されました"

    # Pressing Escape dismisses the tooltip without losing focus
    expired_button.send_keys(:escape)
    assert_no_selector "##{expired_tooltip_id}", visible: true
    assert page.evaluate_script("document.activeElement === arguments[0]", expired_button.native)

    # Pressing Enter reopens the tooltip
    expired_button.send_keys(:enter)
    assert_selector "##{expired_tooltip_id}[role='tooltip']",
                    visible: true,
                    text: "NGレビューがあったため予約時刻の投稿が中止されました"

    # Moving focus to the next step via Tab closes the previous tooltip and opens the next one
    expired_button.send_keys(:tab)
    posting_button = find("li[data-tracker-step='posting'] button[type='button']")
    posting_tooltip_id = posting_button["aria-describedby"]
    assert page.evaluate_script("document.activeElement === arguments[0]", posting_button.native)
    assert_no_selector "##{expired_tooltip_id}", visible: true
    assert_selector "##{posting_tooltip_id}[role='tooltip']",
                    visible: true,
                    text: "未到達"

    # Compact tracker on project list also supports keyboard focus for skipped/expired steps
    visit project_path(@project, locale: :ja)
    skipped_button = find("##{dom_id(@immediate_published)} li[data-tracker-step='scheduled'] button[type='button']")
    skipped_tooltip_id = skipped_button["aria-describedby"]
    assert_no_selector "##{skipped_tooltip_id}", visible: true

    page.execute_script("arguments[0].focus()", skipped_button.native)
    assert_selector "##{skipped_tooltip_id}[role='tooltip']",
                    visible: true,
                    text: "即時投稿のため予約待機はスキップされました"
  end

  test "Escape-dismissed tooltip stays hidden on mouseleave while trigger remains focused and works cleanly across pointer/focus transitions" do
    visit project_post_path(@project, @expired_post, locale: :ja)
    assert page.evaluate_script("window.matchMedia('(hover: hover)').matches"),
           "Expected headless Chrome to report a hover-capable pointer"

    heading = find("h1", text: "Expired Post")
    expired_step = find("li[data-tracker-step='expired']")
    expired_button = expired_step.find("button[type='button']")
    expired_tooltip_id = expired_button["aria-describedby"]

    # Click focuses the trigger while the pointer is over the step, revealing the tooltip
    expired_button.click
    assert page.evaluate_script("document.activeElement === arguments[0]", expired_button.native)
    assert_selector "##{expired_tooltip_id}[role='tooltip']", visible: true

    # Pressing Escape dismisses the tooltip while keeping focus on the button
    expired_button.send_keys(:escape)
    assert_no_selector "##{expired_tooltip_id}", visible: true
    assert page.evaluate_script("document.activeElement === arguments[0]", expired_button.native)

    # Moving the pointer away (mouseleave) must NOT reopen the tooltip while focus remains
    heading.hover
    assert page.evaluate_script("document.activeElement === arguments[0]", expired_button.native)
    assert_no_selector "##{expired_tooltip_id}", visible: true

    # Pressing Enter explicitly reopens the tooltip
    expired_button.send_keys(:enter)
    assert_selector "##{expired_tooltip_id}[role='tooltip']", visible: true

    # Clicking the focused button closes the tooltip and moving pointer away keeps it hidden
    expired_button.click
    assert_no_selector "##{expired_tooltip_id}", visible: true
    heading.hover
    assert_no_selector "##{expired_tooltip_id}", visible: true

    # After focus leaves via Tab and returns, focusing the button reveals the tooltip again
    expired_button.send_keys(:tab)
    posting_button = find("li[data-tracker-step='posting'] button[type='button']")
    assert page.evaluate_script("document.activeElement === arguments[0]", posting_button.native)

    page.execute_script("arguments[0].focus()", expired_button.native)
    assert_selector "##{expired_tooltip_id}[role='tooltip']", visible: true

    # Hovering while focused, dismissing with Escape, then leaving focus via Tab must not reopen while still hovered
    expired_step.hover
    expired_button.send_keys(:escape)
    assert_no_selector "##{expired_tooltip_id}", visible: true
    expired_button.send_keys(:tab)
    assert_no_selector "##{expired_tooltip_id}", visible: true

    # Leaving the step and hovering again restores normal hover reveal
    heading.hover
    expired_step.hover
    assert_selector "##{expired_tooltip_id}[role='tooltip']", visible: true
  end

  private

  def after_teardown
    # Quit before Capybara's reset, which uses a wildcard origin unsupported by recent Chrome.
    page.driver.quit
    super
  end
end
