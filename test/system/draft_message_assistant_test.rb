require "test_helper"

class DraftMessageAssistantSystemTest < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    @user = User.create!(x_uid: "mock:writer", username: "writer", name: "Writer")
    @project = Project.create!(
      name: "春の桜ラテフェア",
      summary: "桜のシロップを使った限定ラテを販売します。",
      related_url: "https://example.com/sakura-fair",
      hashtags: "#桜ラテ #春限定",
      creator: @user
    )

    visit login_path(locale: :ja)
    fill_in "username", with: "writer"
    find("input[type=submit]").click
    assert_text "@writer としてログインしました（モック）。"
  end

  test "generates, regenerates, applies, and saves an X draft from project show composer" do
    visit project_path(@project, locale: :ja)
    find("[data-draft-composer] summary").click

    within("[data-draft-composer] [data-message-assistant-panel]") do
      assert_equal "春の桜ラテフェア", find("#new_assistant_event_name").value
      assert_equal "https://example.com/sakura-fair", find("#new_assistant_url").value

      # Pressing Enter inside assistant text inputs must not submit the outer draft form
      find("#new_assistant_event_name").send_keys(:enter)
      assert_equal 0, @project.posts.count

      select "2案", from: "生成する案の数"
      click_button "X用の文章を生成"

      assert_text "生成結果（2案）"
      assert_selector "[data-assistant-candidate-card]", count: 2
      assert_text "【春の桜ラテフェア】ご案内（案1）"

      # Regenerate first candidate with additional instruction
      first("[data-assistant-candidate-card]").find("details summary", text: "追加指示で作り直す").click
      within(first("[data-assistant-candidate-card] details")) do
        find("input[type='text']").set("もっと親しみやすい口調にする")
        click_button "この案を作り直す"
      end

      assert_text "【再生成案1】もっと親しみやすい口調にする を反映したX投稿文です。"
      first("[data-assistant-candidate-card]").click_button "本文に反映"
      assert_text "選択した文章を「本文の下書き」欄に反映しました。"
    end

    assert_equal "【再生成案1】もっと親しみやすい口調にする を反映したX投稿文です。 #tewaketter", find("#post_body").value

    fill_in "post_title", with: "AI生成で作成した下書き"
    click_button "投稿を作成"
    assert_text "下書きを作成しました。"
    assert_text "AI生成で作成した下書き"

    created = @project.posts.order(:id).last
    assert_equal "【再生成案1】もっと親しみやすい口調にする を反映したX投稿文です。 #tewaketter", created.body
  end

  test "generates from bullets and proofreads current draft body in composer and edit screen" do
    visit project_path(@project, locale: :ja)
    find("[data-draft-composer] summary").click

    # Bullet generation tab
    within("[data-draft-composer] [data-message-assistant-panel]") do
      click_button "箇条書きから生成"
      fill_in "new_assistant_bullet_points", with: "3月20日スタート\nテイクアウト100円引き"
      select "1案", from: "生成する案の数"
      click_button "箇条書きから文章を生成"

      assert_text "生成結果（1案）"
      assert_text "箇条書きの反映状況"
      assert_text "3月20日スタート"
      assert_text "反映済み"
    end

    # Proofread tab with empty body shows validation error without submitting post form
    within("[data-draft-composer] [data-message-assistant-panel]") do
      click_button "下書きを校正"
      click_button "現在の下書きを校正"
      assert_text "校正する文章を上の「本文の下書き」欄に入力してください。"
    end
    assert_equal 0, @project.posts.count

    # Proofread entered body and apply result
    fill_in "post_body", with: "春の桜ラテフェアを   開催します！"
    within("[data-draft-composer] [data-message-assistant-panel]") do
      click_button "現在の下書きを校正"
      assert_text "校正結果"
      assert_text "校正の変更箇所"
      assert_text "余分な連続スペースを整えました"
      click_button "本文に反映"
    end
    assert_equal "春の桜ラテフェアを 開催します！", find("#post_body").value

    # Save draft and verify edit screen assistant defaults to proofread tab
    fill_in "post_title", with: "校正テスト下書き"
    click_button "投稿を作成"
    assert_text "下書きを作成しました。"

    post_record = @project.posts.order(:id).last
    visit project_post_path(@project, post_record, locale: :ja)
    within("form[action='#{project_post_path(@project, post_record)}'][data-controller*='message-assistant']") do
      fill_in "post_body", with: "編集画面でも   校正できます"
      within("[data-message-assistant-panel]") do
        assert_selector "button[role='tab'][data-tab='proofread'][aria-selected='true']"
        click_button "現在の下書きを校正"
        assert_text "編集画面でも 校正できます"
        click_button "本文に反映"
      end
      assert_equal "編集画面でも 校正できます", find("#post_body").value
      click_button "保存"
    end

    assert_text "下書きを更新しました。"
    assert_equal "編集画面でも 校正できます", post_record.reload.body
  end

  test "works in English locale" do
    visit project_path(@project, locale: :en)
    find("[data-draft-composer] summary").click

    within("[data-draft-composer] [data-message-assistant-panel]") do
      assert_text "X Post Writing Assistant (Generate & Proofread)"
      click_button "Generate X Post"
      assert_text "Generated Candidates (3)"
      first("[data-assistant-candidate-card]").click_button "Use This Text"
      assert_text "Applied the selected text to the Draft Body field."
    end

    assert find("#post_body").value.present?
  end

  private

  def after_teardown
    page.driver.quit
    super
  end
end
