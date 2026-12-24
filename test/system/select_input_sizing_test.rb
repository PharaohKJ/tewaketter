require "test_helper"

class SelectInputSizingSystemTest < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    @user = User.create!(x_uid: "mock:admin", username: "admin", name: "Admin")
    @project = Project.create!(name: "Sizing Test Project", creator: @user)
    @post = @project.posts.create!(author: @user, title: "Draft", body: "Hello X")

    visit login_path(locale: :ja)
    fill_in "username", with: "admin"
    find("input[type=submit]").click
    assert_text "@admin としてログインしました（モック）。"
  end

  test "select boxes match height of adjacent number and text inputs in message assistant" do
    visit project_path(@project, locale: :ja)
    find("[data-draft-composer] summary").click

    within("[data-draft-composer] [data-message-assistant-panel]") do
      find("details summary", text: "細かい文体パラメータを上書き（任意）").click

      hashtag_height = element_height("#new_assistant_hashtag_count")
      %w[
        #new_assistant_tone
        #new_assistant_writing_style
        #new_assistant_length
        #new_assistant_emoji_amount
        #new_assistant_output_language
      ].each do |selector|
        assert_styled_select(selector, expected_height: hashtag_height)
      end

      instruction_height = element_height("#new_assistant_style_instruction")
      %w[#new_assistant_event_id #new_assistant_style_preset #new_assistant_candidate_count #new_assistant_hashtag_mode].each do |selector|
        assert_styled_select(selector, expected_height: instruction_height)
      end

      click_button "下書きを校正"
      assert_styled_select("#new_assistant_proofread_level", expected_height: instruction_height)
    end
  end

  test "select boxes match height of adjacent text inputs on invitation and post detail pages" do
    visit new_project_invitation_path(@project, locale: :ja)
    assert_styled_select("#invitation_role", expected_height: element_height("#invitation_recipient_handle"))

    visit project_post_path(@project, @post, locale: :ja)
    assert_styled_select("select[name='proofreading[mode]']", expected_height: element_height("input[name='proofreading[instruction]']"))
  end

  private

  def assert_styled_select(selector, expected_height:)
    metrics = page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector(#{selector.to_json});
        const style = window.getComputedStyle(el);
        return {
          height: el.getBoundingClientRect().height,
          appearance: style.appearance || style.webkitAppearance,
          paddingRight: parseFloat(style.paddingRight)
        };
      })()
    JS

    assert_in_delta expected_height, metrics["height"], 1.0, "#{selector} height should match adjacent input"
    assert_equal "none", metrics["appearance"], "#{selector} should disable native select appearance so height matches inputs across browsers"
    assert_operator metrics["paddingRight"], :>=, 24.0, "#{selector} should reserve right padding for dropdown arrow"
  end

  def element_height(selector)
    page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().height")
  end

  def after_teardown
    page.driver.quit
    super
  end
end
