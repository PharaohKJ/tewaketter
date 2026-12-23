require "test_helper"
require "tempfile"
require_relative "../support/user_story_report"

class UserStoriesTest < ActionDispatch::SystemTestCase
  include UserStoryReport::TestHelpers

  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    @previous_omniauth_test_mode = OmniAuth.config.test_mode
    @previous_omniauth_mock_auth = OmniAuth.config.mock_auth[:twitter2]
    @previous_omniauth_full_host = OmniAuth.config.full_host
    @previous_omniauth_before_request = OmniAuth.config.before_request_phase
    @overridden_strategy = nil
    @previous_strategy_callback_url = nil
    ActionCable.server.restart
    @old_cable_config = ActionCable.server.config.cable
    ActionCable.server.config.cable = { "adapter" => "async" }
  end

  teardown do
    if @overridden_strategy
      @overridden_strategy.options[:callback_url] = @previous_strategy_callback_url
    end
    OmniAuth.config.before_request_phase = @previous_omniauth_before_request
    OmniAuth.config.test_mode = @previous_omniauth_test_mode
    OmniAuth.config.mock_auth[:twitter2] = @previous_omniauth_mock_auth
    OmniAuth.config.full_host = @previous_omniauth_full_host
  end

  test "US-01: project setup, editing, and destination X account connection" do
    start_story(
      id: "US-01",
      title: "プロジェクトの立ち上げ・設定編集と投稿先 X アカウント連携",
      persona: "アリス（@alice_admin / 管理者）",
      user_story: "チーム広報の管理者として、新キャンペーン用のプロジェクトを作成・設定し、共有の投稿先 X アカウントを連携したい。なぜなら、メンバー全員がパスワードを共有せずに公式アカウントから投稿できる作業場を整えたいからだ。",
      use_cases: %w[UC-01 UC-11 UC-12 UC-13 UC-14]
    )

    visit login_path(locale: :ja)
    assert_text "X アカウントでログインします。"
    capture_step(
      slug: "login",
      screen_name: "ログイン画面",
      actor: "ゲスト",
      action: "ログイン画面（/login）を開く。",
      checks: [ "X ログインボタンとテスト用モックログインフォームが表示される" ]
    )

    fill_in "Xユーザー名", with: "alice_admin"
    fill_in "表示名（任意）", with: "Alice"
    click_button "モックでXログイン"
    assert_text "@alice_admin としてログインしました（モック）。"
    assert_text "まだプロジェクトがありません。"
    capture_step(
      slug: "projects_empty",
      screen_name: "プロジェクト一覧（初期）",
      actor: "アリス（管理者）",
      action: "@alice_admin としてモックログインし、プロジェクト一覧へ遷移する。",
      checks: [ "ログイン完了フラッシュが表示される", "「新しいプロジェクト」ボタンと空状態メッセージが表示される" ]
    )

    click_link "新しいプロジェクト"
    assert_text "プロジェクトを作成"
    capture_step(
      slug: "project_new",
      screen_name: "プロジェクト作成画面",
      actor: "アリス（管理者）",
      action: "「新しいプロジェクト」リンクをクリックして作成画面へ遷移する。",
      checks: [ "プロジェクト名・概要・説明・関連URL・ハッシュタグ・画像の入力フォームが表示される" ]
    )

    Tempfile.create([ "project-cover", ".png" ], Rails.root.join("tmp"), binmode: true) do |file|
      file.write(UserStoryReport.sample_png_bytes(width: 640, height: 360, theme: :project))
      file.flush

      fill_in "プロジェクト名", with: "春のリリース広報2026"
      fill_in "概要（サマリー）", with: "新機能リリースに向けたX広報キャンペーン"
      fill_in "説明", with: "広報チームで告知投稿を下書き・レビュー・予約配信するためのプロジェクトです。"
      within("[data-controller='related-urls']") do
        fill_in "ラベル", with: "メインページ"
        fill_in "URL", with: "https://example.com/spring-release"
      end
      fill_in "ハッシュタグ（複数指定可能）", with: "#tewaketter #spring2026"
      attach_file "プロジェクト画像（任意）", file.path
      click_button "プロジェクトを作成"
      assert_text "プロジェクトを作成しました。"
    end

    assert_text "春のリリース広報2026"
    assert_text "投稿先の X アカウントが未連携です"
    capture_step(
      slug: "project_created_unlinked",
      screen_name: "プロジェクト詳細（投稿先未連携）",
      actor: "アリス（管理者）",
      action: "プロジェクト情報とカバー画像を入力し「プロジェクトを作成」を押下する。",
      checks: [ "作成完了フラッシュと登録したプロジェクト情報・サムネイルが表示される", "投稿先 X アカウントが未連携である旨と連携ボタンが表示される" ]
    )

    find("details summary", text: "設定・管理").click
    click_link "プロジェクト設定を編集"
    assert_text "プロジェクト設定を編集"
    assert_text "現在の画像"
    capture_step(
      slug: "project_edit",
      screen_name: "プロジェクト設定編集画面",
      actor: "アリス（管理者）",
      action: "「⚙️ 設定・管理」メニューから「プロジェクト設定を編集」を開く。",
      checks: [ "登録済みのプロジェクト情報と現在の画像プレビューが表示される" ]
    )

    fill_in "概要（サマリー）", with: "新機能リリース＋春キャンペーン公式X運用"
    click_button "変更を保存"
    assert_text "プロジェクト情報を更新しました。"
    assert_text "新機能リリース＋春キャンペーン公式X運用"
    capture_step(
      slug: "project_updated",
      screen_name: "プロジェクト詳細（設定更新後）",
      actor: "アリス（管理者）",
      action: "概要を更新して「変更を保存」を押下する。",
      checks: [ "更新完了メッセージが表示される", "変更後の概要がプロジェクトヘッダーに反映される" ]
    )

    configure_omniauth_social_account(username: "tewaketter_pr", name: "tewaketter 公式広報")
    click_button "投稿先の X アカウントを連携"
    assert_text "投稿先の X アカウントとして @tewaketter_pr を連携しました。"
    assert_text "@tewaketter_pr"
    assert_selector "nav", text: "@alice_admin"
    capture_step(
      slug: "project_x_linked",
      screen_name: "プロジェクト詳細（X アカウント連携済み）",
      actor: "アリス（管理者）",
      action: "「投稿先の X アカウントを連携」を押下し、OAuth 認可コールバック（OmniAuth モック）を完了する。",
      checks: [ "投稿先アカウント @tewaketter_pr（tewaketter 公式広報）が連携表示される", "ログインセッションは @alice_admin のまま維持される" ],
      note: "テスト環境では OmniAuth のテストモードを用いて X OAuth 2.0 認可コールバックを再現しています。"
    )

    click_link "← プロジェクト一覧"
    assert_text "春のリリース広報2026"
    assert_text "投稿先: @tewaketter_pr"
    capture_step(
      slug: "projects_index_linked",
      screen_name: "プロジェクト一覧（作成・連携後）",
      actor: "アリス（管理者）",
      action: "「← プロジェクト一覧」をクリックして一覧画面へ戻る。",
      checks: [ "プロジェクト画像付きのカードが表示される", "「投稿先: @tewaketter_pr」とハッシュタグが表示される" ]
    )

    finish_story!
  end

  test "US-02: member invitation and joining via invite link" do
    alice = create_user(username: "alice_admin", name: "Alice")
    project = create_linked_project(creator: alice)

    start_story(
      id: "US-02",
      title: "メンバー招待と招待リンクからのチーム参加",
      persona: "アリス（@alice_admin / 管理者）→ ボブ（@bob_writer / 参加者）",
      user_story: "管理者として、執筆担当メンバーを参加者ロールで招待し、招待された執筆担当として、招待リンクからログインしてプロジェクトへ参加したい。なぜなら、必要な権限だけで安全にチームへ合流し、投稿作業を手分けしたいからだ。",
      use_cases: %w[UC-01 UC-02 UC-21 UC-23],
      preconditions: "投稿先 @tewaketter_pr 連携済みのプロジェクトにアリスがログインしている"
    )

    login_as("alice_admin", name: "Alice")
    visit project_path(project, locale: :ja)
    assert_text project.name

    find("details summary", text: "設定・管理").click
    click_link "メンバーを招待"
    assert_text "招待リンクを作成"
    capture_step(
      slug: "invitation_new",
      screen_name: "メンバー招待画面",
      actor: "アリス（管理者）",
      action: "プロジェクト詳細の「⚙️ 設定・管理」から「メンバーを招待」を開く。",
      checks: [ "ロール選択（参加者 / 管理者）と招待先 X アカウント入力欄が表示される" ]
    )

    select "参加者", from: "ロール"
    fill_in "招待先のXアカウント（任意）", with: "@bob_writer"
    click_button "招待リンクを作成"
    assert_text "招待リンクを作成しました。"
    assert_text "@bob_writer"
    invite_href = find("a[href*='/invites/']")[:href]
    capture_step(
      slug: "invitation_created",
      screen_name: "メンバー招待画面（リンク発行済み）",
      actor: "アリス（管理者）",
      action: "ロール「参加者」、招待先「@bob_writer」を指定して「招待リンクを作成」を押下する。",
      checks: [ "発行完了フラッシュが表示される", "有効な招待リンク一覧に @bob_writer 宛てリンクと取消ボタンが表示される" ]
    )

    click_button "ログアウト"
    assert_text "ログアウトしました。"
    visit invite_href
    assert_text "プロジェクトへの招待"
    assert_text "付与されるロール: 参加者"
    assert_text "招待先: @bob_writer"
    capture_step(
      slug: "invite_guest",
      screen_name: "招待受諾画面（未ログイン）",
      actor: "ゲスト（ボブ）",
      action: "アリスがログアウトした後、ボブが共有された招待リンクを開く。",
      checks: [ "対象プロジェクト名・付与ロール「参加者」・招待先 @bob_writer が表示される", "未ログインのため「Xでログインして参加」ボタンが表示される" ]
    )

    click_link "Xでログインして参加"
    assert_text "X アカウントでログインします。"
    capture_step(
      slug: "invite_login",
      screen_name: "ログイン画面（招待からの遷移）",
      actor: "ゲスト（ボブ）",
      action: "「Xでログインして参加」をクリックし、戻り先付きログイン画面へ遷移する。",
      checks: [ "return_to パラメータ付きでログイン画面が開く" ]
    )

    fill_in "Xユーザー名", with: "bob_writer"
    fill_in "表示名（任意）", with: "Bob"
    click_button "モックでXログイン"
    assert_text "プロジェクトへの招待"
    assert_button "このプロジェクトに参加"
    capture_step(
      slug: "invite_logged_in",
      screen_name: "招待受諾画面（ログイン後）",
      actor: "ボブ（参加者）",
      action: "@bob_writer でモックログインし、自動的に招待受諾画面へ戻る。",
      checks: [ "ログイン後に元の招待URLへリダイレクトされる", "「このプロジェクトに参加」ボタンが表示される" ]
    )

    click_button "このプロジェクトに参加"
    assert_text "プロジェクトに参加しました。"
    assert_text "メンバー (2):"
    assert_no_text "設定・管理"
    capture_step(
      slug: "project_joined_participant",
      screen_name: "プロジェクト詳細（参加者として参加完了）",
      actor: "ボブ（参加者）",
      action: "「このプロジェクトに参加」を押下してプロジェクトへ合流する。",
      checks: [ "参加完了フラッシュが表示される", "メンバー数が 2 名に増える", "参加者ロールのため「⚙️ 設定・管理」メニューは表示されない" ]
    )

    finish_story!
  end

  test "US-03: album image management, AI proofreading, and immediate image post publishing" do
    alice = create_user(username: "alice_admin", name: "Alice")
    bob = create_user(username: "bob_writer", name: "Bob")
    project = create_linked_project(creator: alice)
    project.memberships.create!(user: bob, role: :participant)

    start_story(
      id: "US-03",
      title: "投稿用画像アルバム管理・AI 校正と画像付き投稿の即時公開",
      persona: "ボブ（@bob_writer / 参加者）",
      user_story: "執筆担当として、キャンペーン画像をプロジェクトのアルバムへ登録し、下書きに添付・AI 校正で整えたうえで公式 X アカウントへ即時投稿したい。なぜなら、チーム共有の画像素材を再利用しながら、表現を整えて確実に画像付き投稿を公開したいからだ。",
      use_cases: %w[UC-31 UC-33 UC-36 UC-37 UC-41 UC-42 UC-51],
      preconditions: "投稿先 @tewaketter_pr 連携済みプロジェクトにボブが参加者として所属している"
    )

    login_as("bob_writer", name: "Bob")
    visit project_path(project, locale: :ja)

    album_window = window_opened_by { click_link "画像アルバムを開く", match: :first }
    switch_to_window(album_window)
    assert_text "画像アルバム"
    capture_step(
      slug: "album_index_empty",
      screen_name: "画像アルバム画面（初期）",
      actor: "ボブ（参加者）",
      action: "プロジェクト詳細の「画像アルバムを開く」から画像アルバム画面を開く。",
      checks: [ "名前入力欄・画像ファイル選択欄（PNG/JPEG/WEBP/GIF、5MB以下）が表示される" ]
    )

    Tempfile.create([ "campaign-banner", ".png" ], Rails.root.join("tmp"), binmode: true) do |file|
      file.write(UserStoryReport.sample_png_bytes(width: 480, height: 320, theme: :campaign))
      file.flush
      fill_in "名前", with: "春キャンペーン仮バナー"
      attach_file "画像（PNG、JPEG、WEBP、GIF、5MB以下）", file.path
      click_button "追加"
    end
    assert_text "画像を追加しました。"
    album_image = project.album_images.order(:id).last
    AlbumImageThumbnailJob.perform_now(album_image.id, album_image.thumbnail_generation)
    visit project_album_images_path(project, locale: :ja)
    assert_selector "#thumbnail_album_image_#{album_image.id} img"
    capture_step(
      slug: "album_uploaded",
      screen_name: "画像アルバム画面（画像追加・サムネイル生成完了）",
      actor: "ボブ（参加者）",
      action: "キャンペーン用 PNG 画像をアップロードし、バックグラウンドジョブでサムネイルを生成する。",
      checks: [ "サムネイル画像と画像名が表示される", "「編集」「削除」操作が表示される" ]
    )

    within("#management_album_image_#{album_image.id}") { click_link "編集" }
    assert_text "画像を編集"
    capture_step(
      slug: "album_edit",
      screen_name: "アルバム画像編集画面",
      actor: "ボブ（参加者）",
      action: "登録済み画像の「編集」をクリックして編集画面を開く。",
      checks: [ "現在のサムネイルと名前・画像の更新フォームが表示される" ]
    )

    fill_in "名前", with: "春キャンペーン公式バナー"
    click_button "保存"
    assert_text "画像を更新しました。"
    assert_text "春キャンペーン公式バナー"
    capture_step(
      slug: "album_updated",
      screen_name: "画像アルバム画面（名前更新後）",
      actor: "ボブ（参加者）",
      action: "画像名を「春キャンペーン公式バナー」へ変更して「保存」を押下する。",
      checks: [ "更新完了フラッシュと変更後の名前が表示される" ]
    )

    click_link "プロジェクトに戻る"
    assert_text project.name
    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "春のリリース開始告知"
    fill_in "post_body", with: "春の新機能リリース、本日スタート！   ぜひ詳細をご覧ください #tewaketter"
    fill_in "post_tag_list", with: "リリース, 告知"
    check "select_album_image_#{album_image.id}"
    assert_checked_field "select_album_image_#{album_image.id}"
    capture_step(
      slug: "composer_filled",
      screen_name: "プロジェクト詳細（投稿作成フォーム入力中）",
      actor: "ボブ（参加者）",
      action: "「＋ 投稿を作成」を展開し、管理用タイトル・本文・検索用タグを入力し、アルバム画像のチェックボックスを選択する。",
      checks: [ "アルバム画像のサムネイルがチェックボックス付きで表示され選択できる", "保存方法は「下書きとして保存」が選択されている" ]
    )

    click_button "投稿を作成"
    assert_text "下書きを作成しました。"
    assert_text "春のリリース開始告知"
    post = project.posts.order(:id).last
    capture_step(
      slug: "post_draft_created",
      screen_name: "プロジェクト詳細（下書き作成後）",
      actor: "ボブ（参加者）",
      action: "「投稿を作成」を押下して下書きを保存する。",
      checks: [ "作成完了フラッシュが表示される", "投稿一覧テーブルに下書き・タグ・作成者が追加される" ]
    )

    within("#post_#{post.id}") { click_link "詳細" }
    assert_text "春のリリース開始告知"
    assert_text "状態: 下書き"
    assert_text "第 1 版 (v1)"
    capture_step(
      slug: "post_detail_draft",
      screen_name: "投稿詳細画面（下書き・添付画像あり）",
      actor: "ボブ（参加者）",
      action: "一覧の「詳細」リンクをクリックして投稿詳細画面へ遷移する。",
      checks: [ "ステータス「下書き」・本文・添付画像・検索用タグ・編集履歴（第1版）が表示される" ]
    )

    click_button "校正を依頼"
    assert_text "モックAI校正を開始しました。"
    proofreading = post.proofreadings.order(:id).last
    ProofreadJob.perform_now(proofreading)
    visit project_post_path(project, post, locale: :ja)
    assert_text "モックAI校正: 余分な空白を整えました"
    assert_button "提案を反映"
    capture_step(
      slug: "post_proofread_ready",
      screen_name: "投稿詳細画面（AI 校正提案の表示）",
      actor: "ボブ（参加者）",
      action: "AI 校正（モック）を依頼し、校正ジョブ完了後の提案を確認する。",
      checks: [ "余分な連続スペースを整えた校正案と修正理由が表示される", "「提案を反映」ボタンが表示される" ]
    )

    click_button "提案を反映"
    assert_text "校正案を反映しました。"
    assert_text "春の新機能リリース、本日スタート！ ぜひ詳細をご覧ください #tewaketter"
    assert_text "第 2 版 (v2)"
    capture_step(
      slug: "post_proofread_applied",
      screen_name: "投稿詳細画面（AI 校正反映後）",
      actor: "ボブ（参加者）",
      action: "「提案を反映」を押下して校正案を本文に適用する。",
      checks: [ "本文が校正案に更新される", "編集履歴に第 2 版 (v2) が記録される" ]
    )

    accept_confirm { click_button "今すぐ X に投稿" }
    assert_text "@tewaketter_pr に投稿しました。"
    assert_text "状態: 投稿済み"
    assert_link "X で投稿を見る ↗"
    assert_equal 1, XApi::MockClient.instance.uploaded_images.size
    assert_equal 1, XApi::MockClient.instance.published_posts.size
    assert_equal 1, XApi::MockClient.instance.published_posts.first[:media_ids].size
    capture_step(
      slug: "post_published",
      screen_name: "投稿詳細画面（画像付き即時投稿完了）",
      actor: "ボブ（参加者）",
      action: "「今すぐ X に投稿」を押し確認ダイアログを承諾して、モック X API 経由で即時投稿する。",
      checks: [ "ステータスが「投稿済み」に変わり公開日時と X 投稿リンクが表示される", "投稿済みのため編集・投稿操作セクションが非表示になる", "モック X API で画像アップロード 1 件・media_ids 付き投稿 1 件が記録される" ],
      note: "X API 呼び出しはテスト用の XApi::MockClient で実行されています。"
    )

    click_link "← #{project.name}"
    assert_selector "#post_#{post.id}", text: "投稿済み"
    capture_step(
      slug: "project_after_publish",
      screen_name: "プロジェクト詳細（投稿済み反映）",
      actor: "ボブ（参加者）",
      action: "プロジェクト詳細へ戻り、一覧テーブル上のステータスを確認する。",
      checks: [ "一覧のステータスが published に更新され公開日時と「Xで見る」リンクが表示される" ]
    )

    finish_story!
  end

  test "US-04: scheduled posting with datetime presets, rescheduling, and cancellation" do
    alice = create_user(username: "alice_admin", name: "Alice")
    bob = create_user(username: "bob_writer", name: "Bob")
    project = create_linked_project(creator: alice)
    project.memberships.create!(user: bob, role: :participant)

    start_story(
      id: "US-04",
      title: "日時プリセットを使った予約投稿の設定・変更・取消",
      persona: "ボブ（@bob_writer / 参加者）",
      user_story: "執筆担当として、予約日時プリセットボタンを使って素早く予約投稿を作成し、状況に応じて予約日時の変更や予約取消を行いたい。なぜなら、日時入力の手間を減らしつつ、配信スケジュールを柔軟に調整したいからだ。",
      use_cases: %w[UC-31 UC-52 UC-53],
      preconditions: "投稿先 @tewaketter_pr 連携済みプロジェクトにボブが所属している"
    )

    login_as("bob_writer", name: "Bob")
    visit project_path(project, locale: :ja)

    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "週末イベントのリマインド"
    fill_in "post_body", with: "明日から週末イベント開催です！参加登録をお忘れなく #spring2026"
    fill_in "post_tag_list", with: "イベント, 予約"
    within("[data-draft-composer] [data-controller='schedule-preset']") do
      click_button "明日10時"
      assert_match(/\d{4}-\d{2}-\d{2}T10:00/, find("input[type='datetime-local']").value)
    end
    capture_step(
      slug: "schedule_preset_selected",
      screen_name: "プロジェクト詳細（プリセットで予約日時設定）",
      actor: "ボブ（参加者）",
      action: "「時間を指定して投稿」を選び、「明日10時」プリセットボタンで日時を自動入力する。",
      checks: [ "画面遷移なしで予約日時入力欄に翌日 10:00（JST）が設定される" ]
    )

    click_button "投稿を作成"
    assert_text "下書きを作成しました。"
    post = project.posts.order(:id).last
    assert post.scheduled?
    assert_selector "#post_#{post.id}", text: "予約中"
    capture_step(
      slug: "scheduled_in_list",
      screen_name: "プロジェクト詳細（予約投稿作成後）",
      actor: "ボブ（参加者）",
      action: "「投稿を作成」を押下して予約投稿を登録する。",
      checks: [ "投稿一覧に scheduled ステータスと予定日時が表示される" ]
    )

    within("#post_#{post.id}") { click_link "詳細" }
    assert_text "状態: 予約中"
    assert_button "予約を取り消す"
    capture_step(
      slug: "post_detail_scheduled",
      screen_name: "投稿詳細画面（予約中）",
      actor: "ボブ（参加者）",
      action: "一覧から予約投稿の「詳細」を開く。",
      checks: [ "予約中バナー・予約日時（10:00 JST）・「予約を取り消す」ボタンが表示される" ]
    )

    within("[data-publish-section] [data-controller='schedule-preset']") do
      click_button "明日20時"
      assert_match(/\d{4}-\d{2}-\d{2}T20:00/, find("input[type='datetime-local']").value)
    end
    click_button "予約日時を変更"
    assert_text "予約しました。指定時刻に投稿先アカウントから自動投稿されます。"
    assert_text "20:00"
    capture_step(
      slug: "post_rescheduled",
      screen_name: "投稿詳細画面（予約日時変更後）",
      actor: "ボブ（参加者）",
      action: "予約変更フォームで「明日20時」プリセットを押し、「予約日時を変更」を押下する。",
      checks: [ "予約日時が翌日 20:00（JST）へ更新される" ]
    )

    click_button "予約を取り消す"
    assert_text "予約を取り消しました。"
    assert_text "状態: 下書き"
    assert_text "未予約"
    capture_step(
      slug: "post_schedule_canceled",
      screen_name: "投稿詳細画面（予約取消・下書き復帰）",
      actor: "ボブ（参加者）",
      action: "「予約を取り消す」を押下して予約を解除する。",
      checks: [ "予約取消完了フラッシュが表示される", "ステータスが「下書き（未予約）」に戻る" ]
    )

    finish_story!
  end

  test "US-05: review-gated scheduled post expiration on NG, edit/reschedule, OK review, and auto-publish" do
    alice = create_user(username: "alice_admin", name: "Alice")
    bob = create_user(username: "bob_writer", name: "Bob")
    project = create_linked_project(creator: alice)
    project.memberships.create!(user: bob, role: :participant)

    start_story(
      id: "US-05",
      title: "レビュー付き予約の NG 時間切れと修正・再予約・自動公開",
      persona: "ボブ（@bob_writer / 参加者）・アリス（@alice_admin / 管理者）",
      user_story: "チームメンバーとして、重要な告知は「時間がきたとき、レビューOKなら投稿」で予約し、NG があるまま時刻を迎えたら自動投稿せず時間切れ履歴を残し、内容を修正して再レビュー後に自動公開したい。なぜなら、確認漏れによる誤情報の自動投稿を防ぎつつ、修正後は確実に予定通り公開したいからだ。",
      use_cases: %w[UC-31 UC-33 UC-52 UC-54 UC-71],
      preconditions: "投稿先 @tewaketter_pr 連携済みプロジェクトにアリスとボブが所属している"
    )

    login_as("bob_writer", name: "Bob")
    visit project_path(project, locale: :ja)
    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "重要なお知らせ（価格改定）"
    fill_in "post_body", with: "来月1日より新プランを提供開始します（要数値確認）。"
    fill_in "post_tag_list", with: "重要, 告知"
    within("[data-draft-composer] [data-controller='schedule-preset']") do
      click_button "1日後"
      check "new_post_requires_review"
    end
    click_button "投稿を作成"
    assert_text "下書きを作成しました。"
    post = project.posts.order(:id).last
    assert post.scheduled?
    assert post.requires_review?
    capture_step(
      slug: "review_scheduled_created",
      screen_name: "プロジェクト詳細（レビュー付き予約作成後）",
      actor: "ボブ（参加者）",
      action: "保存方法に「時間がきたとき、レビューOKなら投稿」を選び予約投稿を作成する。",
      checks: [ "レビュー付き予約投稿が scheduled ステータスで一覧に追加される" ]
    )

    click_button "ログアウト"
    login_as("alice_admin", name: "Alice")
    visit project_post_path(project, post, locale: :ja)
    click_button "NG"
    assert_text "レビューを保存しました。"
    assert_text "Alice：NG"
    capture_step(
      slug: "review_ng_recorded",
      screen_name: "投稿詳細画面（管理者による NG レビュー登録）",
      actor: "アリス（管理者）",
      action: "アリスでログインし、投稿詳細のレビュー結果セクションで「NG」を押下する。",
      checks: [ "レビュー保存フラッシュと「Alice：NG」が表示される" ]
    )

    first_scheduled_at = post.reload.scheduled_at
    travel_to(first_scheduled_at + 1.minute) do
      PublishPostJob.perform_now(post, scheduled_at: first_scheduled_at)
    end
    assert post.reload.expired?
    assert_equal 0, XApi::MockClient.instance.published_posts.size
    visit project_post_path(project, post, locale: :ja)
    assert_text "状態: 時間切れ"
    assert_no_text "時間切れの履歴はありません。"
    capture_step(
      slug: "review_expired",
      screen_name: "投稿詳細画面（NG のため時間切れ・履歴記録）",
      actor: "システム / アリス（管理者）",
      action: "予約時刻到来で PublishPostJob が実行され、NG レビューが存在するため投稿を中止し時間切れになる。",
      checks: [ "X API へは投稿されずステータスが「時間切れ」になる", "「レビュー時間切れ履歴」に予約日時と時間切れ日時が記録される" ]
    )

    click_button "ログアウト"
    login_as("bob_writer", name: "Bob")
    visit project_post_path(project, post, locale: :ja)
    fill_in "post_body", with: "来月1日より新プラン（月額1,000円）を提供開始します。詳細は公式サイトへ！"
    within("form[action='#{project_post_path(project, post)}'] [data-controller='schedule-preset']") do
      click_button "3日後"
      check "edit_post_requires_review"
    end
    click_button "保存"
    assert_text "下書きを更新しました。"
    assert_text "状態: 予約中"
    assert_text "レビューはまだありません。"
    assert_text "第 2 版 (v2)"
    capture_step(
      slug: "expired_edited_and_rescheduled",
      screen_name: "投稿詳細画面（内容修正・再予約・レビュー解除）",
      actor: "ボブ（参加者）",
      action: "ボブが本文を修正し「時間がきたとき、レビューOKなら投稿」＋「3日後」で再保存する。",
      checks: [ "ステータスが「予約中」へ復帰する", "内容編集により以前の NG レビューが解除され「レビューはまだありません。」になる", "編集履歴に第 2 版 (v2) が追記され、過去の時間切れ履歴も残る" ]
    )

    click_button "ログアウト"
    login_as("alice_admin", name: "Alice")
    visit project_post_path(project, post, locale: :ja)
    click_button "OK"
    assert_text "レビューを保存しました。"
    assert_text "Alice：OK"
    capture_step(
      slug: "review_ok_recorded",
      screen_name: "投稿詳細画面（修正後の OK レビュー登録）",
      actor: "アリス（管理者）",
      action: "アリスが修正後の本文を確認し、「OK」を押下する。",
      checks: [ "レビュー結果に「Alice：OK」が表示される" ]
    )

    second_scheduled_at = post.reload.scheduled_at
    travel_to(second_scheduled_at + 1.minute) do
      PublishPostJob.perform_now(post, scheduled_at: second_scheduled_at)
    end
    assert post.reload.published?
    assert_equal 1, XApi::MockClient.instance.published_posts.size
    visit project_post_path(project, post, locale: :ja)
    assert_text "状態: 投稿済み"
    assert_link "X で投稿を見る ↗"
    capture_step(
      slug: "review_auto_published",
      screen_name: "投稿詳細画面（レビューOK後の自動公開完了）",
      actor: "システム / アリス（管理者）",
      action: "再予約時刻到来で PublishPostJob が実行され、NG がないためモック X API へ自動投稿される。",
      checks: [ "ステータスが「投稿済み」になり公開日時・X リンクが表示される", "過去のレビュー時間切れ履歴と編集履歴（v1/v2）も閲覧できる" ]
    )

    finish_story!
  end

  test "US-06: tag and status filtering, locale switching, and logout" do
    alice = create_user(username: "alice_admin", name: "Alice")
    bob = create_user(username: "bob_writer", name: "Bob")
    project = create_linked_project(creator: alice)
    project.memberships.create!(user: bob, role: :participant)

    published_notice = project.posts.create!(
      author: bob,
      title: "春リリース公開のお知らせ",
      body: "春の新機能を公開しました！ #tewaketter",
      tag_list: "告知, リリース",
      status: :published,
      posted_at: 2.hours.ago,
      publisher: bob,
      external_post_id: "9000000000000000101",
      external_post_url: "https://x.com/tewaketter_pr/status/9000000000000000101"
    )
    draft_notice = project.posts.create!(
      author: bob,
      title: "来週ウェビナー告知案",
      body: "来週水曜20時からウェビナーを開催します。",
      tag_list: "告知, イベント",
      status: :draft
    )
    scheduled_tips = project.posts.create!(
      author: alice,
      title: "活用Tips紹介",
      body: "チーム運用に便利なアルバム機能をご紹介します。",
      tag_list: "Tips",
      status: :scheduled,
      scheduled_at: 2.days.from_now,
      publisher: alice
    )

    start_story(
      id: "US-06",
      title: "検索用タグ・ステータス絞り込みと日英表示切替・ログアウト",
      persona: "アリス（@alice_admin / 管理者）",
      user_story: "メンバーとして、複数登録された投稿を検索用タグやステータスで絞り込み、必要に応じて英語 UI へ切り替え、作業完了後にログアウトしたい。なぜなら、目的の投稿を素早く探し出し、チームの言語環境に合わせて安全に利用を終えたいからだ。",
      use_cases: %w[UC-02 UC-32],
      preconditions: "複数タグ・複数ステータスの投稿が登録されたプロジェクトにアリスがログインしている"
    )

    login_as("alice_admin", name: "Alice")
    visit project_path(project, locale: :ja)
    assert_text published_notice.title
    assert_text draft_notice.title
    assert_text scheduled_tips.title
    capture_step(
      slug: "list_all",
      screen_name: "プロジェクト詳細（全投稿表示）",
      actor: "アリス（管理者）",
      action: "複数のタグ・ステータスを持つ投稿一覧を開く。",
      checks: [ "3件すべての投稿（published / draft / scheduled）が表示される" ]
    )

    within("section") { click_link "告知", match: :first }
    assert_text published_notice.title
    assert_text draft_notice.title
    assert_no_text scheduled_tips.title
    capture_step(
      slug: "filtered_by_tag",
      screen_name: "プロジェクト詳細（タグ「告知」絞り込み）",
      actor: "アリス（管理者）",
      action: "フィルターバーで検索用タグ「告知」をクリックする。",
      checks: [ "「告知」タグを持つ2件のみが表示され、「Tips」のみの投稿は除外される" ]
    )

    within("section") { click_link "投稿済み", match: :first }
    assert_text published_notice.title
    assert_no_text draft_notice.title
    assert_link "✕ フィルターを解除"
    capture_step(
      slug: "filtered_by_tag_and_status",
      screen_name: "プロジェクト詳細（タグ＋ステータス絞り込み）",
      actor: "アリス（管理者）",
      action: "続けてステータスフィルター「published」をクリックする。",
      checks: [ "「告知」かつ公開済みの1件のみに絞り込まれる", "「✕ フィルターを解除」リンクが表示される" ]
    )

    click_link "✕ フィルターを解除"
    assert_text scheduled_tips.title
    click_link "English"
    assert_text "Post List"
    assert_text "Create Post"
    capture_step(
      slug: "locale_english",
      screen_name: "プロジェクト詳細（フィルター解除 → 英語 UI）",
      actor: "アリス（管理者）",
      action: "フィルターを解除して全投稿を再表示したのち、ヘッダーの「English」をクリックする。",
      checks: [ "全投稿が再表示される", "画面全体の UI 文言が英語表示に切り替わる" ]
    )

    click_link "日本語"
    assert_text "投稿一覧"
    click_button "ログアウト"
    assert_text "ログアウトしました。"
    assert_current_path login_path
    capture_step(
      slug: "logged_out",
      screen_name: "ログイン画面（ログアウト完了）",
      actor: "ゲスト",
      action: "「日本語」へ戻し、ヘッダーの「ログアウト」を押下する。",
      checks: [ "ログアウト完了フラッシュが表示される", "ログイン画面（/login）へ遷移する" ]
    )

    finish_story!
  end

  private

  def after_teardown
    page.driver.quit
    ActionCable.server.restart
    ActionCable.server.config.cable = @old_cable_config
    super
  end

  def create_user(username:, name:)
    User.create!(x_uid: "mock:#{username}", username: username, name: name)
  end

  def create_linked_project(creator:)
    account = SocialAccount.create!(
      provider: :x,
      external_uid: "999001",
      username: "tewaketter_pr",
      name: "tewaketter 公式広報",
      access_token: "mock-access-token",
      refresh_token: "mock-refresh-token",
      token_expires_at: 2.hours.from_now,
      connected_by: creator
    )
    Project.create!(
      name: "春のリリース広報2026",
      summary: "新機能リリース＋春キャンペーン公式X運用",
      description: "広報チームで告知投稿を下書き・レビュー・予約配信するためのプロジェクトです。",
      related_urls_attributes: [ { label: "メインページ", url: "https://example.com/spring-release" } ],
      hashtags: "#tewaketter #spring2026",
      creator: creator,
      social_account: account
    )
  end

  def login_as(username, name:)
    visit login_path(locale: :ja)
    fill_in "Xユーザー名", with: username
    fill_in "表示名（任意）", with: name
    click_button "モックでXログイン"
    assert_text "@#{username} としてログインしました（モック）。"
  end

  def configure_omniauth_social_account(username:, name:)
    server = Capybara.current_session.server
    server_origin = "http://#{server.host}:#{server.port}"
    OmniAuth.config.test_mode = true
    OmniAuth.config.full_host = server_origin
    OmniAuth.config.before_request_phase = ->(env) do
      strategy = env["omniauth.strategy"]
      @overridden_strategy ||= strategy
      @previous_strategy_callback_url = strategy.options[:callback_url] if @previous_strategy_callback_url.nil?
      strategy.options[:callback_url] = "#{server_origin}/auth/twitter2/callback"
    end
    OmniAuth.config.mock_auth[:twitter2] = OmniAuth::AuthHash.new(
      provider: "twitter2",
      uid: "999001",
      info: {
        nickname: username,
        name: name,
        image: nil
      },
      credentials: {
        token: "mock-posting-access-token",
        refresh_token: "mock-posting-refresh-token",
        expires_at: 2.hours.from_now.to_i,
        expires: true
      }
    )
  end
end
