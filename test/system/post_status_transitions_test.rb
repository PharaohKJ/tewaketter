require "test_helper"
require_relative "../support/status_transition_guide"

class PostStatusTransitionsTest < ActionDispatch::SystemTestCase
  include StatusTransitionGuide::TestHelpers

  DETAIL_CARD_SELECTOR = "main section:first-of-type"
  DELIVERY_FIELDSET_SELECTOR = "[data-draft-composer] fieldset[data-controller='schedule-preset']"
  POST_CARDS_SELECTOR = "[data-post-cards]"

  WINDOW_SIZE_ARGUMENT = "--window-size=1280,960"

  driven_by :selenium,
            using: :headless_chrome,
            screen_size: [ 1280, 960 ],
            options: { name: :selenium_headless_chrome_status_guide } do |driver_options|
    driver_options.add_argument(WINDOW_SIZE_ARGUMENT) unless driver_options.args.include?(WINDOW_SIZE_ARGUMENT)
  end

  setup do
    ActionCable.server.restart
    @old_cable_config = ActionCable.server.config.cable
    ActionCable.server.config.cable = { "adapter" => "async" }
  end

  test "S00: delivery settings and post list overview across all three flows" do
    alice, bob, project = build_project_team

    # Create 8 representative posts ordered so newest-first renders cleanly in 4 paired rows
    review_published = project.posts.create!(
      author: bob,
      title: "新料金プラン発表のお知らせ（公開済み）",
      body: "新プランの提供を開始しました。詳細は公式サイトのお知らせページをご覧ください。 #tewaketter",
      tag_list: "重要, 告知",
      status: :scheduled,
      publishing_path: :scheduled,
      scheduled_at: 1.hour.from_now,
      requires_review: true,
      publisher: bob,
      created_at: 8.minutes.ago
    )
    review_published.post_reviews.create!(user: alice, decision: :ok)
    review_published.mark_published!(
      at: 30.minutes.ago,
      external_post_id: "9000000000000000208",
      external_post_url: "https://x.com/tewaketter_pr/status/9000000000000000208"
    )

    review_expired = project.posts.create!(
      author: bob,
      title: "セキュリティアップデート案内（要修正）",
      body: "本日18時よりメンテナンスを実施します（時刻・影響範囲は最終確認中）。",
      tag_list: "重要, 保守",
      status: :expired,
      publishing_path: :scheduled,
      requires_review: true,
      publisher: bob,
      created_at: 7.minutes.ago
    )
    review_expired.post_reviews.create!(user: alice, decision: :ng)

    review_ng = project.posts.create!(
      author: bob,
      title: "春キャンペーン割引条件の告知",
      body: "期間限定で初月50%オフ！対象プランの条件はリンク先をご確認ください。",
      tag_list: "キャンペーン, 重要",
      status: :scheduled,
      publishing_path: :scheduled,
      scheduled_at: 6.hours.from_now,
      requires_review: true,
      publisher: bob,
      created_at: 6.minutes.ago
    )
    review_ng.post_reviews.create!(user: alice, decision: :ng)

    review_ok = project.posts.create!(
      author: bob,
      title: "導入事例インタビュー公開のお知らせ",
      body: "広報チームでの活用事例を公開しました。分担作業とレビューの工夫をまとめています。",
      tag_list: "事例, 告知",
      status: :scheduled,
      publishing_path: :scheduled,
      scheduled_at: 1.day.from_now,
      requires_review: true,
      publisher: bob,
      created_at: 5.minutes.ago
    )
    review_ok.post_reviews.create!(user: alice, decision: :ok)

    scheduled_failed = project.posts.create!(
      author: bob,
      title: "定期メンテナンス開始リマインド",
      body: "まもなくシステムメンテナンスを開始します。完了後に改めてご案内いたします。",
      tag_list: "保守",
      status: :failed,
      publishing_path: :scheduled,
      requires_review: false,
      publisher: bob,
      error_code: "duplicate",
      error_message: I18n.t("posts.publish.errors.duplicate"),
      created_at: 4.minutes.ago
    )

    scheduled_waiting = project.posts.create!(
      author: bob,
      title: "週末オンライン説明会のリマインド",
      body: "明日10時よりオンライン説明会を開催します！参加URLは申込メールをご確認ください。",
      tag_list: "イベント, 予約",
      status: :scheduled,
      publishing_path: :scheduled,
      scheduled_at: 18.hours.from_now,
      requires_review: false,
      publisher: bob,
      created_at: 3.minutes.ago
    )

    immediate_published = project.posts.create!(
      author: bob,
      title: "春の新機能リリース開始告知",
      body: "春の新機能リリースを本日公開しました！ぜひチームでお試しください #tewaketter",
      tag_list: "リリース, 告知",
      status: :published,
      publishing_path: :immediate,
      requires_review: false,
      posted_at: 1.hour.ago,
      publisher: bob,
      external_post_id: "9000000000000000202",
      external_post_url: "https://x.com/tewaketter_pr/status/9000000000000000202",
      created_at: 2.minutes.ago
    )

    immediate_draft = project.posts.create!(
      author: bob,
      title: "来週ウェビナー登壇テーマ案",
      body: "来週水曜20時のウェビナーで紹介するデモ内容の告知文を作成中です。",
      tag_list: "イベント",
      status: :draft,
      created_at: 1.minute.ago
    )

    start_guide_section(
      id: "S00",
      title: "公開設定の選び方と投稿一覧での見え方（全体像）",
      flow_badge: "3フロー比較",
      summary: "投稿作成・編集フォームの「公開設定」でどの項目を選ぶかによって、一覧カードと詳細画面に表示される進捗トラッカーのステップ構成が決まります。",
      transition_pattern: "① 予約なし（2ステップ） / ② 時間指定（3ステップ） / ③ レビュー付き予約（3ステップ＋NG判定表示）"
    )

    login_as("alice_admin", name: "Alice")
    visit project_path(project, locale: :ja)

    # Verify overview list cards render all 3 flows cleanly
    assert_selector "##{dom_id(immediate_draft)} [data-tracker-flow='immediate'] li[data-tracker-step]", count: 2
    assert_selector "##{dom_id(immediate_published)} [data-tracker-flow='immediate'] li[data-tracker-step]", count: 2
    assert_selector "##{dom_id(scheduled_waiting)} [data-tracker-flow='scheduled'] li[data-tracker-step]", count: 3
    assert_selector "##{dom_id(scheduled_failed)} [data-tracker-flow='scheduled'] li[data-tracker-step]", count: 3
    assert_selector "##{dom_id(review_ok)} [data-tracker-flow='review_scheduled'] [data-tracker-review-state='ready']"
    assert_selector "##{dom_id(review_ng)} [data-tracker-flow='review_scheduled'] [data-tracker-review-state='blocked_ng']"
    assert_selector "##{dom_id(review_expired)} [data-tracker-flow='review_scheduled'] li[data-tracker-step='expired']"
    assert_selector "##{dom_id(review_published)} [data-tracker-flow='review_scheduled'] li[data-tracker-step='published']"

    capture_transition(
      filename: "00_04_overview_post_list.png",
      title: "投稿一覧での 3 フロー・全主要ステータス比較",
      status_label: "一覧比較",
      actor: "アリス（管理者）",
      trigger: "複数の公開設定・ステータスが混在するプロジェクト詳細画面を表示する。",
      selector: POST_CARDS_SELECTOR,
      padding: 12,
      checks: [
        "1行目（①予約なし）は 2 ステップ、2行目（②時間指定）と 3〜4行目（③レビュー付き予約）は 3 ステップで表示される",
        "レビュー付き予約は NG の有無によって「NGなし・公開予定（藍）」と「NGあり・時間切れ予定（橙）」が一目で区別できる",
        "各カード下部で「最初のNG / NGなし」「自分の判定」「OK / NG ボタン」をそのまま確認・操作できる"
      ]
    )

    # Open composer and capture the 3 delivery setting configurations
    find("[data-draft-composer] summary").click
    assert_selector "#{DELIVERY_FIELDSET_SELECTOR}[data-delivery-mode='draft']"

    capture_transition(
      filename: "00_01_setting_immediate.png",
      title: "公開設定①：予約せず保存（手動公開）",
      status_label: "設定① 手動公開",
      actor: "アリス（管理者）",
      trigger: "「＋ 投稿を作成」を開いた初期状態（「予約せず保存」が選択済み）。",
      selector: DELIVERY_FIELDSET_SELECTOR,
      padding: 10,
      checks: [
        "投稿日時とレビュー条件チェックボックスが無効化されている",
        "このまま作成すると 2 ステップ（下書き → 投稿済み）のフローになる"
      ]
    )

    within(DELIVERY_FIELDSET_SELECTOR) do
      click_button "明日10時"
    end
    assert_selector "#{DELIVERY_FIELDSET_SELECTOR}[data-delivery-mode='scheduled']"
    assert_no_checked_field "new_post_requires_review"

    capture_transition(
      filename: "00_02_setting_scheduled.png",
      title: "公開設定②：日時指定（時間指定で自動公開）",
      status_label: "設定② 時間指定予約",
      actor: "アリス（管理者）",
      trigger: "日時プリセット（「明日10時」など）または「日時を指定して予約する」を押下し、レビュー条件はオフのままにする。",
      selector: DELIVERY_FIELDSET_SELECTOR,
      padding: 10,
      checks: [
        "「予約して保存」バッジと有効化された投稿日時入力欄が表示される",
        "このまま作成すると 3 ステップ（下書き → 予約中 → 投稿済み）のフローになる"
      ]
    )

    within(DELIVERY_FIELDSET_SELECTOR) do
      check "new_post_requires_review"
    end
    assert_checked_field "new_post_requires_review"

    capture_transition(
      filename: "00_03_setting_review_scheduled.png",
      title: "公開設定③：日時指定＋レビュー条件オン（レビュー付き予約）",
      status_label: "設定③ レビュー付き予約",
      actor: "アリス（管理者）",
      trigger: "予約日時を有効化した状態で「時間がきたとき、レビューOKなら投稿」にチェックを入れる。",
      selector: DELIVERY_FIELDSET_SELECTOR,
      padding: 10,
      checks: [
        "「NGがなければ投稿されます。レビューが0件でも投稿されます。」のルール説明が表示される",
        "このまま作成すると 3 ステップ（下書き → レビュー・予約中 → 投稿済み）のフローになる"
      ]
    )

    # Order the 4 steps logically for the manual: settings (01..03) first, then list overview (04)
    reorder_current_steps!(%w[
      00_01_setting_immediate.png
      00_02_setting_scheduled.png
      00_03_setting_review_scheduled.png
      00_04_overview_post_list.png
    ])

    finish_guide_section!
  end

  test "S01: immediate manual publishing flow transitions" do
    _alice, bob, project = build_project_team

    start_guide_section(
      id: "S01",
      title: "フロー①：予約なし（手動公開）のステータス遷移",
      flow_badge: "予約なし（手動公開）",
      summary: "予約日時を設定せず下書きとして作成し、準備が整ったタイミングで「今すぐ X に投稿」から手動公開する 2 ステップフローです。",
      transition_pattern: "下書き →（送信中）→ 投稿済み ／ 失敗時は 投稿失敗 → 編集保存で下書き復帰"
    )

    login_as("bob_writer", name: "Bob")
    visit project_path(project, locale: :ja)

    # 1. Create draft via UI
    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "春の新機能リリース告知"
    fill_in "post_body", with: "春の新機能を本日リリースしました！チームで手分けして投稿できる新トラッカーをぜひお試しください #tewaketter"
    fill_in "post_tag_list", with: "リリース, 告知"
    click_button "投稿を作成"
    assert_text "下書きを作成しました。"

    post = project.posts.order(:id).last
    within("##{dom_id(post)}") { click_link "詳細" }
    assert_selector "[data-post-status-tracker='draft'][data-tracker-flow='immediate']"
    assert_selector "li[data-tracker-step]", count: 2
    assert_selector "[data-tracker-current-summary]", text: "下書きを作成・編集します"

    capture_transition(
      filename: "01_01_immediate_draft.png",
      title: "下書き（作成直後）",
      status_label: "下書き",
      actor: "ボブ（参加者）",
      trigger: "「予約せず保存」のまま「投稿を作成」を押し、投稿詳細画面を開く。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "フローラベルに「予約なし（手動公開）」が表示される",
        "進捗トラッカーは「下書き → 投稿済み」の 2 ステップで、「下書き」が現在地として強調される"
      ]
    )

    # 2. Capture transient internal `posting` state using a sibling post with the same copy
    posting_post = project.posts.create!(
      author: bob,
      title: post.title,
      body: post.body,
      tag_list: "リリース, 告知",
      status: :draft
    )
    assert posting_post.claim_for_publishing!
    posting_post.reload.update!(publisher: bob)

    visit project_post_path(project, posting_post, locale: :ja)
    assert_selector "[data-post-status-tracker='posting'][data-tracker-flow='immediate']"
    assert_selector "li[data-tracker-step='posting'][aria-current='step'] [data-status-icon='spinner']"
    assert_no_button "削除"
    assert_selector "[data-tracker-current-summary]", text: "X へ投稿を送信しています"

    capture_transition(
      filename: "01_02_immediate_posting.png",
      title: "送信中（投稿中・二重投稿防止ロック）",
      from_status: "下書き",
      status_label: "投稿中",
      actor: "システム",
      trigger: "「今すぐ X に投稿」実行直後、送信ロックを取得して X API へ送信している間の表示。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "常設ステップに「投稿中」は出さず、実際に送信している瞬間だけ末尾ステップが青色のスピナー付き「投稿中」に変わる",
        "二重送信・送信中の改変を防ぐため、削除ボタンおよび編集・投稿セクションが非表示になる"
      ],
      note: "通常は数秒で「投稿済み」または「投稿失敗」へ遷移する内部状態のため、手動公開の操作中に目にする機会はほとんどありません。"
    )

    # 3. Real UI immediate publish -> published
    visit project_post_path(project, post, locale: :ja)
    accept_confirm { click_button "今すぐ X に投稿" }
    assert_text "@tewaketter_pr に投稿しました。"
    assert_selector "[data-post-status-tracker='published'][data-tracker-flow='immediate']"
    assert_selector "li[data-tracker-step='draft'][data-tracker-state='completed']"
    assert_selector "li[data-tracker-step='published'][aria-current='step']"
    assert_link "X で投稿を見る ↗"

    capture_transition(
      filename: "01_03_immediate_published.png",
      title: "投稿済み（手動公開完了）",
      from_status: "下書き",
      status_label: "投稿済み",
      actor: "ボブ（参加者）",
      trigger: "詳細画面で「今すぐ X に投稿」を押し、確認ダイアログを承諾する。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "「下書き」が完了（チェックマーク）となり、「投稿済み」が現在地（緑）で完了表示される",
        "公開日時・投稿操作者・外部リンク「X で投稿を見る ↗」が表示され、削除や再編集はロックされる"
      ]
    )

    # 4. Real UI immediate publish failure -> failed
    failed_post = project.posts.create!(
      author: bob,
      title: "臨時メンテナンス開始のご案内",
      body: "ただいまより緊急システムメンテナンスを実施します。復旧次第お知らせいたします。",
      tag_list: "保守",
      status: :draft
    )
    XApi::MockClient.instance.enqueue_post_error(XApi::RateLimitError.new("Rate limit exceeded"))

    visit project_post_path(project, failed_post, locale: :ja)
    accept_confirm { click_button "今すぐ X に投稿" }
    assert_selector "[data-post-status-tracker='failed'][data-tracker-flow='immediate']"
    assert_selector "li[data-tracker-step='failed'][data-tracker-state='error']"
    assert_text I18n.t("posts.publish.errors.rate_limited")

    capture_transition(
      filename: "01_04_immediate_failed.png",
      title: "投稿失敗（X API エラー時）",
      from_status: "下書き",
      status_label: "投稿失敗",
      actor: "ボブ（参加者） / システム",
      trigger: "「今すぐ X に投稿」を実行した際、X API からエラー（例：レート制限）が返された場合。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "末尾ステップが赤色の「投稿失敗」に切り替わり、要対応であることが明示される",
        "カード下部の赤枠に具体的なエラー原因が表示され、再投稿・編集が可能な状態に戻る"
      ]
    )

    # 5. Editing body of failed post resets status back to draft
    fill_in "post_body", with: "ただいまより緊急システムメンテナンスを実施します（終了予定 19:00）。復旧次第お知らせいたします。"
    click_button "保存"
    assert_text "下書きを更新しました。"
    assert_selector "[data-post-status-tracker='draft'][data-tracker-flow='immediate']"
    assert_no_text I18n.t("posts.publish.errors.rate_limited")

    capture_transition(
      filename: "01_05_immediate_recovered_draft.png",
      title: "失敗後に本文を編集 → 下書きへ自動復帰",
      from_status: "投稿失敗",
      status_label: "下書き",
      actor: "ボブ（参加者）",
      trigger: "投稿失敗した原稿の本文またはタイトルを修正し、「保存」を押下する。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "ステータスが自動的に「下書き」へ戻り、赤いエラーメッセージ枠も解消される",
        "準備が整ったら再度「今すぐ X に投稿」または予約設定へ進める"
      ]
    )

    finish_guide_section!
  end

  test "S02: scheduled auto-publish flow transitions" do
    _alice, bob, project = build_project_team

    start_guide_section(
      id: "S02",
      title: "フロー②：時間指定で自動公開のステータス遷移",
      flow_badge: "時間指定で自動公開",
      summary: "予約日時を指定しレビュー条件オフで登録すると、指定時刻に自動で X へ投稿される 3 ステップフローになります。",
      transition_pattern: "下書き → 予約中 →（送信中）→ 投稿済み ／ 予約取消で①下書き復帰・送信エラー時は投稿失敗"
    )

    login_as("bob_writer", name: "Bob")
    visit project_path(project, locale: :ja)

    # 1. Create scheduled post via UI
    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "週末オンライン説明会のリマインド"
    fill_in "post_body", with: "明日10時よりオンライン説明会を開催します！参加URLは事前申込メールをご確認ください #spring2026"
    fill_in "post_tag_list", with: "イベント, 予約"
    within(DELIVERY_FIELDSET_SELECTOR) do
      click_button "明日10時"
    end
    click_button "投稿を作成"
    assert_text "下書きを作成しました。"

    post = project.posts.order(:id).last
    assert post.scheduled?
    assert_not post.requires_review?

    within("##{dom_id(post)}") { click_link "詳細" }
    assert_selector "[data-post-status-tracker='scheduled'][data-tracker-flow='scheduled']"
    assert_selector "li[data-tracker-step]", count: 3
    assert_selector "li[data-tracker-step='scheduled'][aria-current='step']"

    capture_transition(
      filename: "02_01_scheduled_waiting.png",
      title: "予約中（日時指定して作成）",
      from_status: "下書き",
      status_label: "予約中",
      actor: "ボブ（参加者）",
      trigger: "日時プリセット（「明日10時」）を選択し、レビュー条件オフのまま「投稿を作成」を押す。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "フローラベルが「時間指定で自動公開」となり、3 ステップ（下書き → 予約中 → 投稿済み）が表示される",
        "「予約中」が黄色の現在地となり、状態行に予定日時と予約操作者が表示される"
      ]
    )

    # 2. Cancel schedule -> reverts to 2-step immediate draft
    click_button "予約を取り消す"
    assert_text "予約を取り消しました。"
    assert_selector "[data-post-status-tracker='draft'][data-tracker-flow='immediate']"
    assert_selector "li[data-tracker-step]", count: 2

    capture_transition(
      filename: "02_02_scheduled_canceled_draft.png",
      title: "予約を取り消す → 下書き（予約なしフロー）へ復帰",
      from_status: "予約中",
      status_label: "下書き",
      actor: "ボブ（参加者）",
      trigger: "詳細画面の「X への投稿」セクションで「予約を取り消す」を押下する。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "予約日時がクリアされ、ステータスが「下書き」に戻る",
        "予約設定が外れたため、進捗トラッカーも 2 ステップの「予約なし（手動公開）」へ切り替わる"
      ]
    )

    # 3. Re-schedule via UI, then capture transient `posting` state when due
    within("[data-publish-section] [data-controller='schedule-preset']") do
      click_button "明日20時"
    end
    click_button "この日時で予約する"
    assert_text "予約しました。指定時刻に投稿先アカウントから自動投稿されます。"
    post.reload
    assert post.scheduled?

    due_at = post.scheduled_at
    travel_to(due_at + 1.minute) do
      assert post.claim_due_for_publishing!(scheduled_at: due_at)
    end

    visit project_post_path(project, post, locale: :ja)
    assert_selector "[data-post-status-tracker='posting'][data-tracker-flow='scheduled']"
    assert_selector "li[data-tracker-step='draft'][data-tracker-state='completed']"
    assert_selector "li[data-tracker-step='scheduled'][data-tracker-state='completed']"
    assert_selector "li[data-tracker-step='posting'][aria-current='step'] [data-status-icon='spinner']"

    capture_transition(
      filename: "02_03_scheduled_posting.png",
      title: "予約時刻到来・送信中（投稿中）",
      from_status: "予約中",
      status_label: "投稿中",
      actor: "システム",
      trigger: "予約時刻になりバックグラウンドジョブが送信ロックを取得して X API へ送信している間の表示。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "「下書き」「予約中」がいずれも完了になり、3 ステップ目の末尾がスピナー付き「投稿中」に変わる",
        "送信中は編集・削除・予約取消ができなくなる"
      ],
      note: "3 ステップ構成のフローでも「投稿中」は常設せず、実際に送信中の数秒間だけ末尾に表示されます。"
    )

    # 4. Complete publishing -> published
    assert PostPublisher.new(post.reload).call
    visit project_post_path(project, post, locale: :ja)
    assert_selector "[data-post-status-tracker='published'][data-tracker-flow='scheduled']"
    assert_selector "li[data-tracker-step='draft'][data-tracker-state='completed']"
    assert_selector "li[data-tracker-step='scheduled'][data-tracker-state='completed']"
    assert_selector "li[data-tracker-step='published'][aria-current='step']"
    assert_link "X で投稿を見る ↗"

    capture_transition(
      filename: "02_04_scheduled_published.png",
      title: "自動公開完了（投稿済み）",
      from_status: "予約中",
      status_label: "投稿済み",
      actor: "システム",
      trigger: "予約時刻にバックグラウンドジョブの X API 投稿が成功する。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "「下書き → 予約中 → 投稿済み」の 3 ステップすべてが完了表示になる",
        "「予約を経由して自動公開されたこと」が公開後もフロー表示から判別できる"
      ]
    )

    # 5. Scheduled auto-publish failure via PublishPostJob
    failed_scheduled = project.posts.create!(
      author: bob,
      title: "定期メンテナンス開始リマインド",
      body: "まもなく定期システムメンテナンスを開始します。完了後に改めてご案内いたします。",
      tag_list: "保守, 予約",
      status: :scheduled,
      publishing_path: :scheduled,
      scheduled_at: 2.hours.from_now,
      requires_review: false,
      publisher: bob
    )
    XApi::MockClient.instance.enqueue_post_error(XApi::ForbiddenError.new("Duplicate content", code: "duplicate"))
    run_at = failed_scheduled.scheduled_at
    travel_to(run_at + 1.minute) do
      PublishPostJob.perform_now(failed_scheduled, scheduled_at: run_at)
    end
    assert failed_scheduled.reload.failed?

    visit project_post_path(project, failed_scheduled, locale: :ja)
    assert_selector "[data-post-status-tracker='failed'][data-tracker-flow='scheduled']"
    assert_selector "li[data-tracker-step='scheduled'][data-tracker-state='completed']"
    assert_selector "li[data-tracker-step='failed'][data-tracker-state='error']"
    assert_text I18n.t("posts.publish.errors.duplicate")

    capture_transition(
      filename: "02_05_scheduled_failed.png",
      title: "自動公開失敗（投稿失敗）",
      from_status: "予約中",
      status_label: "投稿失敗",
      actor: "システム",
      trigger: "予約時刻の自動投稿ジョブ実行時に X API からエラー（例：重複投稿エラー）が返された場合。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "「予約中」を通過した末尾ステップが赤色の「投稿失敗」になり、失敗原因が赤枠で表示される",
        "本文を修正して保存すると下書きに戻り、再予約または即時投稿でリカバリできる"
      ]
    )

    finish_guide_section!
  end

  test "S03: review-gated scheduled flow transitions" do
    alice, _bob, project = build_project_team

    start_guide_section(
      id: "S03",
      title: "フロー③：レビュー付き予約（NGなしで自動公開）のステータス遷移",
      flow_badge: "レビュー付き予約（NGなしで自動公開）",
      summary: "予約時刻までレビューを受け付け、NG が 1 件もなければ自動公開・NG が 1 件以上あれば公開を中止して「時間切れ」にする 3 ステップフローです。",
      transition_pattern: "レビュー・予約中（NGなし）→ NG登録（時間切れ予定）→ 時間切れ → 修正・再予約（NG自動解除）→ OK登録 → 投稿済み"
    )

    # 1. Bob creates a review-gated scheduled post
    login_as("bob_writer", name: "Bob")
    visit project_path(project, locale: :ja)
    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "新料金プラン発表のお知らせ"
    fill_in "post_body", with: "来月1日より新料金プランを提供開始します（金額表記は最終確認中）。 #tewaketter"
    fill_in "post_tag_list", with: "重要, 告知"
    within(DELIVERY_FIELDSET_SELECTOR) do
      click_button "1日後"
      check "new_post_requires_review"
    end
    click_button "投稿を作成"
    assert_text "下書きを作成しました。"

    post = project.posts.order(:id).last
    assert post.scheduled?
    assert post.requires_review?

    within("##{dom_id(post)}") { click_link "詳細" }
    assert_selector "[data-post-status-tracker='scheduled'][data-tracker-flow='review_scheduled']"
    assert_selector "[data-tracker-review-state='ready']", text: "NGなし・公開予定"
    assert_selector "[data-tracker-current-summary]", text: "NGレビューがないため、このまま予約時刻に自動投稿されます（レビュー0件でも投稿）"

    capture_transition(
      filename: "03_01_review_ready_zero.png",
      title: "レビュー・予約中（レビュー 0 件・NGなし・公開予定）",
      from_status: "下書き",
      status_label: "レビュー・予約中（NGなし）",
      actor: "ボブ（参加者）",
      trigger: "日時プリセット（「1日後」）と「時間がきたとき、レビューOKなら投稿」を選択して作成する。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "フローラベルが「レビュー付き予約（NGなしで自動公開）」になる",
        "2 ステップ目に藍色の「レビュー・予約中」と「NGなし・公開予定」ピルが表示される",
        "下部サマリーで「レビュー0件でも NG がなければ自動投稿される」現行ルールを明示する"
      ]
    )

    # 2. Alice records NG review -> immediately turns orange ("NGあり・時間切れ予定")
    click_button "ログアウト"
    login_as("alice_admin", name: "Alice")
    visit project_post_path(project, post, locale: :ja)
    click_button "NG"
    assert_text "レビューを保存しました。"
    assert_selector "[data-post-status-tracker='scheduled'][data-tracker-flow='review_scheduled']"
    assert_selector "[data-tracker-review-state='blocked_ng']", text: "NGあり・時間切れ予定"
    assert_selector "[data-tracker-current-summary]", text: "NGレビューがあるため、このまま予約時刻を迎えると自動投稿されず時間切れになります"

    capture_transition(
      filename: "03_02_review_blocked_ng.png",
      title: "NG レビュー登録（NGあり・時間切れ予定へ変化）",
      from_status: "レビュー・予約中（NGなし）",
      status_label: "レビュー・予約中（NGあり）",
      actor: "アリス（管理者）",
      trigger: "レビュー担当メンバーが詳細画面（または一覧カード）で「NG」ボタンを押下する。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "ステータスは「予約中」のままだが、トラッカーの 2 ステップ目が藍色から警告色のオレンジに変化する",
        "ピルが「NGあり・時間切れ予定」に変わり、このまま時刻を迎えると公開中止になることが一目で分かる"
      ]
    )

    # 3. Scheduled time arrives with NG -> expires without posting to X
    first_scheduled_at = post.reload.scheduled_at
    travel_to(first_scheduled_at + 1.minute) do
      PublishPostJob.perform_now(post, scheduled_at: first_scheduled_at)
    end
    assert post.reload.expired?
    assert_equal 0, XApi::MockClient.instance.published_posts.size

    visit project_post_path(project, post, locale: :ja)
    assert_selector "[data-post-status-tracker='expired'][data-tracker-flow='review_scheduled']"
    assert_selector "li[data-tracker-step='expired'][data-tracker-state='warning'][aria-current='step']"
    assert_selector "[data-tracker-current-summary]", text: "NGレビューがあったため予約時刻の投稿が中止されました"

    capture_transition(
      filename: "03_03_review_expired.png",
      title: "時間切れ（NG のまま予約時刻到来で公開中止）",
      from_status: "レビュー・予約中（NGあり）",
      status_label: "時間切れ",
      actor: "システム",
      trigger: "NG レビューが残ったまま予約時刻を迎え、自動投稿ジョブが公開を中止する。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "X へは投稿されず、2 ステップ目がオレンジ色の「時間切れ」で停止する",
        "下部サマリーに中止理由が表示され、画面下部の「レビュー時間切れ履歴」にも記録が残る"
      ]
    )

    # 4. Bob edits body and reschedules -> NG automatically cleared, back to ready
    click_button "ログアウト"
    login_as("bob_writer", name: "Bob")
    visit project_post_path(project, post, locale: :ja)
    fill_in "post_body", with: "来月1日より新料金プラン（月額1,000円・税込）を提供開始します！詳細は公式サイトをご覧ください #tewaketter"
    within("form[action='#{project_post_path(project, post)}'] [data-controller='schedule-preset']") do
      click_button "3日後"
      check "edit_post_requires_review"
    end
    click_button "保存"
    assert_text "下書きを更新しました。"
    assert_text "レビューはまだありません。"
    assert_selector "[data-post-status-tracker='scheduled'][data-tracker-flow='review_scheduled']"
    assert_selector "[data-tracker-review-state='ready']", text: "NGなし・公開予定"

    capture_transition(
      filename: "03_04_review_edited_rescheduled.png",
      title: "本文修正・再予約（NG 自動解除で公開予定へ復帰）",
      from_status: "時間切れ",
      status_label: "レビュー・予約中（NGなし）",
      actor: "ボブ（参加者）",
      trigger: "指摘箇所の本文を修正し、新しい予約日時＋レビュー条件オンで「保存」を押下する。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "本文の編集によって過去の NG レビューが自動的にリセットされる",
        "ステータスが「予約中」に戻り、トラッカーも藍色の「NGなし・公開予定」へ復帰する"
      ]
    )

    # 5. Alice reviews OK on project post list card
    click_button "ログアウト"
    login_as("alice_admin", name: "Alice")
    visit project_path(project, locale: :ja)
    within("##{dom_id(post)}") do
      click_button "OK"
    end
    assert_text "レビューを保存しました。"
    assert_selector "##{dom_id(post)} [data-tracker-review-state='ready']", text: "NGなし・公開予定"
    assert_selector "##{dom_id(post)} [data-my-review='ok']", text: "自分: OK"

    capture_transition(
      filename: "03_05_review_ok_list_card.png",
      title: "OK レビュー登録（一覧カード上での状態確認）",
      from_status: "レビュー・予約中（NGなし）",
      status_label: "レビュー・予約中（OK済）",
      actor: "アリス（管理者）",
      trigger: "一覧カードの「OK」ボタン（または詳細画面の「OK」）を押下して承認する。",
      selector: "##{dom_id(post)}",
      padding: 12,
      checks: [
        "一覧カードでもコンパクト版トラッカーに「レビュー・予約中」「NGなし・公開予定」が表示される",
        "カード下部のレビュー欄に「NGなし」「自分: OK」が表示され、OK ボタンが選択済み（緑）になる"
      ],
      note: "一覧画面から詳細を開かずにワンクリックで OK / NG 判定を行うこともできます。"
    )

    # 6. Rescheduled time arrives without NG -> auto-published
    second_scheduled_at = post.reload.scheduled_at
    travel_to(second_scheduled_at + 1.minute) do
      PublishPostJob.perform_now(post, scheduled_at: second_scheduled_at)
    end
    assert post.reload.published?
    assert_equal 1, XApi::MockClient.instance.published_posts.size

    visit project_post_path(project, post, locale: :ja)
    assert_selector "[data-post-status-tracker='published'][data-tracker-flow='review_scheduled']"
    assert_selector "li[data-tracker-step='draft'][data-tracker-state='completed']"
    assert_selector "li[data-tracker-step='scheduled'][data-tracker-state='completed']"
    assert_selector "li[data-tracker-step='published'][aria-current='step']"
    assert_link "X で投稿を見る ↗"

    capture_transition(
      filename: "03_06_review_published.png",
      title: "自動公開完了（レビュー通過 → 投稿済み）",
      from_status: "レビュー・予約中（OK済）",
      status_label: "投稿済み",
      actor: "システム",
      trigger: "再予約時刻を迎え、NG レビューがないため自動で X へ公開される。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "「下書き → レビュー・予約中 → 投稿済み」の 3 ステップすべてが完了表示になる",
        "公開日時と「X で投稿を見る ↗」リンクが表示され、過去の時間切れ履歴や編集履歴も保持される"
      ]
    )

    # 7. Exception case: interrupting a review-gated schedule with "今すぐ X に投稿"
    override_post = project.posts.create!(
      author: alice,
      title: "速報：大型アップデート公開のお知らせ",
      body: "予定より早くメンテナンスが完了したため、新バージョンを今すぐ公開しました！ #tewaketter",
      tag_list: "速報, リリース",
      status: :scheduled,
      publishing_path: :scheduled,
      scheduled_at: 4.hours.from_now,
      requires_review: true,
      publisher: alice
    )

    visit project_post_path(project, override_post, locale: :ja)
    assert_selector "[data-post-status-tracker='scheduled'][data-tracker-flow='review_scheduled']"
    accept_confirm { click_button "今すぐ X に投稿" }
    assert_text "@tewaketter_pr に投稿しました。"
    assert_selector "[data-post-status-tracker='published'][data-tracker-flow='immediate']"
    assert_selector "li[data-tracker-step]", count: 2

    capture_transition(
      filename: "03_07_review_override_immediate.png",
      title: "例外：予約中から「今すぐ X に投稿」で割り込み公開",
      from_status: "レビュー・予約中（NGなし）",
      status_label: "投稿済み（手動公開）",
      actor: "アリス（管理者）",
      trigger: "レビュー付き予約で待機中の原稿から、予約時刻を待たずに「今すぐ X に投稿」を実行する。",
      selector: DETAIL_CARD_SELECTOR,
      checks: [
        "実際に実行された公開経路に合わせて、フロー表示が「予約なし（手動公開）」の 2 ステップで記録される",
        "予定されていた予約日時は解除され、即時公開の時刻と X リンクが表示される"
      ],
      note: "予約設定をしていた原稿でも「今すぐ X に投稿」を行うとレビュー判定を待たず即時送信され、公開履歴も手動公開フローとして表示されます。"
    )

    finish_guide_section!
  end

  private

  def after_teardown
    page.driver.quit
    ActionCable.server.restart
    ActionCable.server.config.cable = @old_cable_config
    super
  end

  def reorder_current_steps!(ordered_filenames)
    by_filename = @current_guide_section[:steps].index_by { |step| step[:filename] }
    @current_guide_section[:steps] = ordered_filenames.each_with_index.map do |filename, index|
      step = by_filename.fetch(filename)
      step.merge(
        number: index + 1,
        step_id: format("%s-%02d", @current_guide_section[:id], index + 1)
      )
    end
  end

  def build_project_team
    alice = User.create!(x_uid: "mock:alice_admin", username: "alice_admin", name: "Alice")
    bob = User.create!(x_uid: "mock:bob_writer", username: "bob_writer", name: "Bob")
    account = SocialAccount.create!(
      provider: :x,
      external_uid: "999002",
      username: "tewaketter_pr",
      name: "tewaketter 公式広報",
      access_token: "mock-access-token",
      refresh_token: "mock-refresh-token",
      token_expires_at: 2.hours.from_now,
      connected_by: alice
    )
    project = Project.create!(
      name: "春のリリース広報2026",
      description: "新機能リリース＋春キャンペーン公式X運用\n広報チームで告知投稿を下書き・レビュー・予約配信するためのプロジェクトです。",
      related_urls_attributes: [
        { label: "公式サイト", url: "https://example.com/spring-release" }
      ],
      hashtags: "#tewaketter #spring2026",
      creator: alice,
      social_account: account
    )
    project.memberships.create!(user: bob, role: :participant)
    [ alice, bob, project ]
  end

  def login_as(username, name:)
    visit login_path(locale: :ja)
    fill_in "Xユーザー名", with: username
    fill_in "表示名（任意）", with: name
    click_button "モックでXログイン"
    assert_text "@#{username} としてログインしました（モック）。"
  end
end
