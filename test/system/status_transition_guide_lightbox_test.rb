require "test_helper"
require_relative "../support/status_transition_guide"

class StatusTransitionGuideLightboxTest < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  test "lightbox moves focus into dialog, traps Tab navigation, preserves trigger across image switches, and restores focus on close" do
    html_path = StatusTransitionGuide::HTML_PATH
    assert File.exist?(html_path), "Expected #{html_path} to exist"

    visit "file://#{html_path}"

    first_trigger = first("[data-lightbox-src]")
    page.execute_script("arguments[0].focus()", first_trigger.native)
    first_trigger.send_keys(:enter)

    assert_selector "#lightbox.open", visible: true
    assert_focused "#lb-close"

    # Tab cycles forward within the dialog buttons instead of escaping to background links
    find("#lb-close").send_keys(:tab)
    assert_focused "#lb-prev"

    find("#lb-prev").send_keys(:tab)
    assert_focused "#lb-next"

    # Shift+Tab cycles backward inside the dialog
    find("#lb-prev").send_keys([ :shift, :tab ])
    assert_focused "#lb-close"

    # Switching slides keeps focus inside the dialog and preserves the original trigger
    find("#lb-next").send_keys(:arrow_right)
    assert page.evaluate_script("document.getElementById('lightbox').contains(document.activeElement)")

    # Pressing Escape closes the dialog and restores focus to the trigger that opened it
    find("#lb-close").send_keys(:escape)
    assert_no_selector "#lightbox.open", visible: true
    assert page.evaluate_script("document.activeElement === arguments[0]", first_trigger.native)
  end

  private

  def assert_focused(selector)
    element = find(selector)
    assert page.evaluate_script("document.activeElement === arguments[0]", element.native),
           "Expected #{selector} to be focused, but activeElement was #{page.evaluate_script('document.activeElement && (document.activeElement.id || document.activeElement.tagName)')}"
  end

  def after_teardown
    page.driver.quit
    super
  end
end
