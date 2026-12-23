require "test_helper"

class DraftMessageAssistantSystemTest < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    @user = User.create!(x_uid: "mock:writer", username: "writer", name: "Writer")
    @project = Project.create!(
      name: "春の桜ラテフェア",
      description: "桜のシロップを使った限定ラテを販売します。",
      related_urls_attributes: [
        { label: "メインページ", url: "https://example.com/sakura-fair" },
        { label: "アクセス案内", url: "https://example.com/access" }
      ],
      hashtags: "#桜ラテ #春限定",
      creator: @user
    )
    @event = @project.events.create!(
      name: "オープニング試飲会",
      starts_at: Time.zone.parse("2027-03-20T10:00"),
      ends_at: Time.zone.parse("2027-04-10T20:00"),
      venue: "本店",
      organizer: "運営チーム",
      audience: "カフェ好きの方"
    )
    @second_event = @project.events.create!(
      name: "夜桜テイクアウトフェア",
      starts_at: Time.zone.parse("2027-04-05T18:00"),
      venue: "渋谷ポップアップストア",
      organizer: "イベント企画部",
      audience: "仕事帰りの方"
    )

    visit login_path(locale: :ja)
    fill_in "username", with: "writer"
    find("input[type=submit]").click
    assert_text "@writer としてログインしました（モック）。"
  end

  test "generates from project settings, regenerates, applies, and saves an X draft from project show composer" do
    visit project_path(@project, locale: :ja)
    find("[data-draft-composer] summary").click

    within("[data-draft-composer] [data-message-assistant-panel]") do
      # Event fields belong to Project settings, not assistant inputs
      assert_no_selector "#new_assistant_event_name"
      assert_no_selector "#new_assistant_summary"
      assert_no_selector "#new_assistant_url"
      assert_no_selector "#new_assistant_starts_at"
      assert_no_selector "#new_assistant_ends_at"
      assert_no_selector "#new_assistant_venue"
      assert_no_selector "#new_assistant_organizer"
      assert_no_selector "#new_assistant_audience"

      within("[data-assistant-project-context]") do
        assert_text "春の桜ラテフェア"
        assert_text "桜のシロップを使った限定ラテを販売します。"
        assert_text "メインページ:"
        assert_text "https://example.com/sakura-fair"
        assert_text "アクセス案内:"
        assert_text "https://example.com/access"
        assert_text "#桜ラテ #春限定"
        assert_link "イベントを管理", href: project_events_path(@project)
        assert_link "プロジェクト設定を編集", href: edit_project_path(@project)

        select "オープニング試飲会（27/03/20(土) 10:00）", from: "参照するイベント（任意）"
        assert_text "27/03/20(土) 10:00"
        assert_text "27/04/10(土) 20:00"
        assert_text "本店"
        assert_text "運営チーム"
        assert_text "カフェ好きの方"
      end

      # Pressing Enter inside assistant text inputs must not submit the outer draft form
      find("#new_assistant_style_instruction").set("本店への来店を促して")
      find("#new_assistant_style_instruction").send_keys(:enter)
      assert_equal 0, @project.posts.count

      select "2案", from: "生成する案の数"
      click_button "X用の文章を生成"

      assert_text "生成結果（2案）"
      assert_selector "[data-assistant-candidate-card]", count: 2
      assert_text "【オープニング試飲会】ご案内（案1）"

      request = MessageApi::MockClient.instance.requests.last
      assert_equal "オープニング試飲会", request.dig(:event_info, :event_name)
      assert_equal "2027-03-20T10:00:00+09:00", request.dig(:event_info, :starts_at)
      assert_equal "2027-04-10T20:00:00+09:00", request.dig(:event_info, :ends_at)
      assert_equal "本店", request.dig(:event_info, :venue)
      assert_equal "運営チーム", request.dig(:event_info, :organizer)
      assert_equal "カフェ好きの方", request.dig(:event_info, :audience)
      assert_equal "本店への来店を促して", request[:style_instruction]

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

    # Proofread entered body and apply result (project consistency check defaults to checked)
    fill_in "post_body", with: "春の桜ラテフェアを   開催します！"
    within("[data-draft-composer] [data-message-assistant-panel]") do
      assert find("#new_assistant_proofread_use_project_info").checked?
      click_button "現在の下書きを校正"
      assert_text "校正結果"
      assert_text "校正の変更箇所"
      assert_text "余分な連続スペースを整えました"
      proof_request = MessageApi::MockClient.instance.requests.last
      assert_equal "春の桜ラテフェア", proof_request.dig(:event_info, :event_name)
      assert_includes proof_request.dig(:event_info, :summary), "#桜ラテ #春限定"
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

  test "participants can switch between multiple events and manage events without seeing project edit link" do
    participant = User.create!(x_uid: "mock:member", username: "member", name: "Member")
    @project.memberships.create!(user: participant, role: :participant)

    click_button "ログアウト"
    assert_text "ログアウトしました。"
    visit login_path(locale: :ja)
    fill_in "username", with: "member"
    find("input[type=submit]").click
    assert_text "@member としてログインしました（モック）。"

    visit edit_project_event_path(@project, @second_event, locale: :ja)
    assert_selector "[data-audience-use-cases]", text: /プロジェクトの運営メンバーではなく/
    fill_in "対象者（想定読者・参加対象者・任意）", with: "コーヒー好き全般"
    click_button "変更を保存"
    assert_text "イベントを更新しました。"

    visit project_path(@project, locale: :ja)
    find("[data-draft-composer] summary").click

    within("[data-draft-composer] [data-message-assistant-panel]") do
      within("[data-assistant-project-context]") do
        assert_link "イベントを管理", href: project_events_path(@project)
        assert_no_link "プロジェクト設定を編集"
        select "夜桜テイクアウトフェア（27/04/05(月) 18:00）", from: "参照するイベント（任意）"
        assert_text "渋谷ポップアップストア"
        assert_text "イベント企画部"
        assert_text "コーヒー好き全般"
      end

      click_button "X用の文章を生成"
      assert_text "生成結果（3案）"
    end

    request = MessageApi::MockClient.instance.requests.last
    assert_equal "夜桜テイクアウトフェア", request.dig(:event_info, :event_name)
    assert_equal "渋谷ポップアップストア", request.dig(:event_info, :venue)
    assert_equal "イベント企画部", request.dig(:event_info, :organizer)
    assert_equal "コーヒー好き全般", request.dig(:event_info, :audience)
  end

  test "works in English locale" do
    visit project_path(@project, locale: :en)
    find("[data-draft-composer] summary").click

    within("[data-draft-composer] [data-message-assistant-panel]") do
      assert_text "X Post Writing Assistant (Generate & Proofread)"
      assert_no_selector "#new_assistant_event_name"
      within("[data-assistant-project-context]") do
        assert_text "Settings Referenced for Generation & Proofread Checks"
        assert_text "春の桜ラテフェア"
        select "オープニング試飲会 (27/03/20(土) 10:00)", from: "Referenced Event (Optional)"
        assert_text "本店"
      end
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
