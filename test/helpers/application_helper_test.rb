require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  test "japanese_wday returns correct Japanese day of the week" do
    sunday = Time.zone.local(2026, 11, 15)
    monday = Time.zone.local(2026, 11, 16)
    saturday = Time.zone.local(2026, 11, 21)

    assert_equal "日", japanese_wday(sunday)
    assert_equal "月", japanese_wday(monday)
    assert_equal "土", japanese_wday(saturday)
  end

  test "format_datetime_tag colors Saturday blue, Sunday red, and weekdays normal" do
    saturday = Time.zone.local(2026, 11, 21, 15, 30)
    sunday = Time.zone.local(2026, 11, 22, 10, 0)
    monday = Time.zone.local(2026, 11, 16, 9, 15)

    sat_html = format_datetime_tag(saturday)
    assert_includes sat_html, '26/11/21<span class="text-blue-600 font-medium">(土)</span> 15:30'

    sun_html = format_datetime_tag(sunday)
    assert_includes sun_html, '26/11/22<span class="text-red-600 font-medium">(日)</span> 10:00'

    mon_html = format_datetime_tag(monday)
    assert_includes mon_html, '26/11/16<span class="text-gray-700 font-medium">(月)</span> 09:15'
  end

  test "format_datetime_tag with detail adds relative time suffix" do
    travel_to Time.zone.local(2026, 11, 16, 12, 0, 0) do
      past = Time.zone.local(2026, 11, 16, 10, 0, 0)
      future_sat = Time.zone.local(2026, 11, 21, 15, 0, 0)

      past_detail = format_datetime_tag(past, detail: true)
      assert_includes past_detail, '26/11/16<span class="text-gray-700 font-medium">(月)</span> 10:00 - 2時間前'

      future_detail = format_datetime_tag(future_sat, detail: true)
      assert_includes future_detail, '26/11/21<span class="text-blue-600 font-medium">(土)</span> 15:00 - 5日後'
    end
  end

  test "format_datetime_tag plain returns plain string without tags" do
    travel_to Time.zone.local(2026, 11, 16, 12, 0, 0) do
      saturday = Time.zone.local(2026, 11, 21, 15, 0, 0)
      assert_equal "26/11/21(土) 15:00", format_datetime_tag(saturday, plain: true)
      assert_equal "26/11/21(土) 15:00 - 5日後", format_datetime_tag(saturday, detail: true, plain: true)
    end
  end

  test "format_relative_time calculates Japanese and English relative times" do
    travel_to Time.zone.local(2026, 11, 16, 12, 0, 0) do
      now = Time.current

      # Japanese
      I18n.with_locale(:ja) do
        assert_equal "たった今", format_relative_time(now - 10.seconds)
        assert_equal "5分前", format_relative_time(now - 5.minutes)
        assert_equal "2時間前", format_relative_time(now - 2.hours)
        assert_equal "3日前", format_relative_time(now - 3.days)

        assert_equal "まもなく", format_relative_time(now + 10.seconds)
        assert_equal "10分後", format_relative_time(now + 10.minutes)
        assert_equal "3時間後", format_relative_time(now + 3.hours)
        assert_equal "4日後", format_relative_time(now + 4.days)
      end

      # English
      I18n.with_locale(:en) do
        assert_equal "just now", format_relative_time(now - 10.seconds)
        assert_equal "5 mins ago", format_relative_time(now - 5.minutes)
        assert_equal "2 hours ago", format_relative_time(now - 2.hours)
        assert_equal "3 days ago", format_relative_time(now - 3.days)

        assert_equal "in a moment", format_relative_time(now + 10.seconds)
        assert_equal "in 10 mins", format_relative_time(now + 10.minutes)
        assert_equal "in 3 hours", format_relative_time(now + 3.hours)
        assert_equal "in 4 days", format_relative_time(now + 4.days)
      end
    end
  end

  test "format_datetime_tag and japanese_wday convert UTC times into JST" do
    # 2026-11-20 16:00 UTC is 2026-11-21 01:00 JST (Saturday)
    utc_time = Time.utc(2026, 11, 20, 16, 0, 0)

    assert_equal "土", japanese_wday(utc_time)
    assert_equal "26/11/21(土) 01:00", format_datetime_tag(utc_time, plain: true)
    assert_includes format_datetime_tag(utc_time), '26/11/21<span class="text-blue-600 font-medium">(土)</span> 01:00'
  end

  test "scheduled_at_input_value defaults to a future 5-minute JST slot and formats existing times in JST" do
    # 2026-12-05 06:56 UTC == 2026-12-05 15:56 JST -> next default slot is 16:05 JST
    travel_to Time.utc(2026, 12, 5, 6, 56, 0) do
      draft = Post.new
      assert_equal "2026-12-05T16:05", scheduled_at_input_value(draft)
      assert_equal "JST", default_scheduled_at.zone
    end

    # Crosses midnight in JST: 2026-12-05 14:56 UTC == 2026-12-05 23:56 JST -> 2026-12-06T00:05 JST
    travel_to Time.utc(2026, 12, 5, 14, 56, 0) do
      draft = Post.new
      assert_equal "2026-12-06T00:05", scheduled_at_input_value(draft)
    end

    # Existing scheduled_at is formatted in JST even if passed as UTC Time
    scheduled = Post.new(scheduled_at: Time.utc(2026, 12, 5, 7, 30, 0))
    assert_equal "2026-12-05T16:30", scheduled_at_input_value(scheduled)
  end

  test "scheduled_delivery_relative_text describes future, imminent, and overdue schedules in ja and en" do
    travel_to Time.zone.local(2026, 12, 5, 16, 0, 0) do
      now = Time.current

      I18n.with_locale(:ja) do
        assert_equal "34分後に配信予定", scheduled_delivery_relative_text(now + 34.minutes)
        assert_equal "4時間後に配信予定", scheduled_delivery_relative_text(now + 4.hours)
        assert_equal "まもなく配信予定", scheduled_delivery_relative_text(now + 30.seconds)
        assert_equal "まもなく配信予定", scheduled_delivery_relative_text(now - 30.seconds)
        assert_equal "予定時刻を過ぎています（5分前・配信待ち）", scheduled_delivery_relative_text(now - 5.minutes)
      end

      I18n.with_locale(:en) do
        assert_equal "Scheduled to publish in 34 mins", scheduled_delivery_relative_text(now + 34.minutes)
        assert_equal "Scheduled to publish in 4 hours", scheduled_delivery_relative_text(now + 4.hours)
        assert_equal "Scheduled to publish shortly", scheduled_delivery_relative_text(now + 30.seconds)
        assert_equal "Scheduled to publish shortly", scheduled_delivery_relative_text(now - 30.seconds)
        assert_equal "Scheduled time passed (5 mins ago, awaiting delivery)", scheduled_delivery_relative_text(now - 5.minutes)
      end
    end
  end

  test "post status definitions cover all Post statuses with centralized labels and distinct badges" do
    assert_equal Post.statuses.keys, ApplicationHelper::POST_STATUS_BADGE_CLASSES.keys
    assert_equal Post.statuses.keys.size, ApplicationHelper::POST_STATUS_BADGE_CLASSES.values.uniq.size

    expected_ja = {
      "draft" => "下書き",
      "scheduled" => "予約中",
      "posting" => "投稿中",
      "published" => "投稿済み",
      "failed" => "投稿失敗",
      "expired" => "時間切れ"
    }
    expected_en = {
      "draft" => "Draft",
      "scheduled" => "Scheduled",
      "posting" => "Publishing",
      "published" => "Published",
      "failed" => "Failed",
      "expired" => "Expired"
    }

    I18n.with_locale(:ja) do
      expected_ja.each do |status, label|
        assert_equal label, post_status_label(status)
        badge_html = post_status_badge(status)
        assert_includes badge_html, %(data-post-status="#{status}")
        assert_includes badge_html, post_status_badge_class(status)
        assert_includes badge_html, ">#{label}</span>"
        assert_includes badge_html, "<svg"
        assert_includes badge_html, %(aria-hidden="true")
      end
      assert_equal expected_ja.map { |k, v| [ v, k ] }, post_status_options
    end

    I18n.with_locale(:en) do
      expected_en.each do |status, label|
        assert_equal label, post_status_label(status)
        badge_html = post_status_badge(status)
        assert_includes badge_html, %(data-post-status="#{status}")
        assert_includes badge_html, ">#{label}</span>"
        assert_includes badge_html, "<svg"
      end
      assert_equal expected_en.map { |k, v| [ v, k ] }, post_status_options
    end

    assert_equal ApplicationHelper::DEFAULT_POST_STATUS_BADGE_CLASS, post_status_badge_class("unknown")
    assert_equal "unknown", post_status_label("unknown")
  end

  test "post_status_icon covers all Post statuses with distinct icons and animated spinner for active posting" do
    assert_equal Post.statuses.keys, ApplicationHelper::POST_STATUS_ICON_NAMES.keys
    assert_equal Post.statuses.keys.size, ApplicationHelper::POST_STATUS_ICON_NAMES.values.uniq.size

    Post.statuses.each_key do |status|
      icon_html = post_status_icon(status)
      assert_includes icon_html, "<svg"
      assert_includes icon_html, %(aria-hidden="true")
      assert_includes icon_html, %(data-status-icon="#{ApplicationHelper::POST_STATUS_ICON_NAMES.fetch(status)}")
    end

    animated_posting_icon = post_status_icon("posting", animated: true)
    assert_includes animated_posting_icon, %(data-status-icon="spinner")
    assert_includes animated_posting_icon, "motion-safe:animate-spin"

    node_published_icon = post_status_icon("published", variant: :node)
    assert_includes node_published_icon, %(data-status-icon="check")

    fallback_icon = post_status_icon("unknown")
    assert_includes fallback_icon, %(data-status-icon="circle_dot")
  end

  test "post_status_tracker_steps maps immediate, scheduled, and review_scheduled flows without a permanent posting step" do
    immediate_sequences = {
      "draft" => [ [ "draft", :current ], [ "published", :upcoming ] ],
      "posting" => [ [ "draft", :completed ], [ "posting", :current ] ],
      "published" => [ [ "draft", :completed ], [ "published", :current ] ],
      "failed" => [ [ "draft", :completed ], [ "failed", :error ] ]
    }

    scheduled_sequences = {
      "scheduled" => [ [ "draft", :completed ], [ "scheduled", :current ], [ "published", :upcoming ] ],
      "posting" => [ [ "draft", :completed ], [ "scheduled", :completed ], [ "posting", :current ] ],
      "published" => [ [ "draft", :completed ], [ "scheduled", :completed ], [ "published", :current ] ],
      "failed" => [ [ "draft", :completed ], [ "scheduled", :completed ], [ "failed", :error ] ]
    }

    review_scheduled_sequences = {
      "scheduled" => [ [ "draft", :completed ], [ "scheduled", :current ], [ "published", :upcoming ] ],
      "expired" => [ [ "draft", :completed ], [ "expired", :warning ], [ "published", :upcoming ] ],
      "posting" => [ [ "draft", :completed ], [ "scheduled", :completed ], [ "posting", :current ] ],
      "published" => [ [ "draft", :completed ], [ "scheduled", :completed ], [ "published", :current ] ],
      "failed" => [ [ "draft", :completed ], [ "scheduled", :completed ], [ "failed", :error ] ]
    }

    I18n.with_locale(:ja) do
      immediate_sequences.each do |status, expected_steps|
        steps = post_status_tracker_steps(status, flow: :immediate)
        assert_equal 2, steps.size
        assert_equal expected_steps, steps.map { |step| [ step[:status], step[:state] ] }
        assert_equal 1, steps.count { |step| step[:current] }
        assert steps.all? { |step| step[:label].present? && step[:tooltip].present? }
        assert_equal(status == "posting", steps.any? { |step| step[:status] == "posting" })
      end

      assert post_status_tracker_steps("posting", flow: :immediate).last[:animated]

      scheduled_sequences.each do |status, expected_steps|
        steps = post_status_tracker_steps(status, flow: :scheduled)
        assert_equal 3, steps.size
        assert_equal expected_steps, steps.map { |step| [ step[:status], step[:state] ] }
        assert_equal 1, steps.count { |step| step[:current] }
        assert_equal "予約中", steps[1][:label]
        assert_equal(status == "posting", steps.any? { |step| step[:status] == "posting" })
      end

      review_scheduled_sequences.each do |status, expected_steps|
        steps = post_status_tracker_steps(status, flow: :review_scheduled)
        assert_equal 3, steps.size
        assert_equal expected_steps, steps.map { |step| [ step[:status], step[:state] ] }
        assert_equal 1, steps.count { |step| step[:current] }
        assert_equal(status == "expired" ? "時間切れ" : "レビュー・予約中", steps[1][:label])
        assert_equal(status == "posting", steps.any? { |step| step[:status] == "posting" })
      end

      # Review-gated scheduled steps expose gate states for current (:no_ng) and future (:require_ok) policies
      ready_step = post_status_tracker_steps("scheduled", flow: :review_scheduled, review_gate_state: :ready, review_policy: :no_ng)[1]
      assert_equal :current, ready_step[:state]
      assert_equal "NGなし・公開予定", ready_step[:sublabel]
      assert_equal "shield_check", ready_step[:icon_name]
      assert_includes ready_step[:tooltip], "NGレビューがないため"

      blocked_step = post_status_tracker_steps("scheduled", flow: :review_scheduled, review_gate_state: :blocked_ng, review_policy: :no_ng)[1]
      assert_equal :warning, blocked_step[:state]
      assert_equal "NGあり・時間切れ予定", blocked_step[:sublabel]
      assert_equal "exclamation_triangle", blocked_step[:icon_name]
      assert_includes blocked_step[:tooltip], "NGレビューがあるため"

      awaiting_step = post_status_tracker_steps("scheduled", flow: :review_scheduled, review_gate_state: :awaiting_ok, review_policy: :require_ok)[1]
      assert_equal :current, awaiting_step[:state]
      assert_equal "OK待ち・未承認", awaiting_step[:sublabel]
      assert_includes awaiting_step[:tooltip], "OKレビューが1件以上必要なため"

      approved_step = post_status_tracker_steps("scheduled", flow: :review_scheduled, review_gate_state: :ready, review_policy: :require_ok)[1]
      assert_equal :current, approved_step[:state]
      assert_equal "OK済・公開予定", approved_step[:sublabel]
      assert_includes approved_step[:tooltip], "OKレビューが揃っているため"

      expired_require_ok_step = post_status_tracker_steps("expired", flow: :review_scheduled, review_policy: :require_ok)[1]
      assert_includes expired_require_ok_step[:tooltip], "OK 1件以上・NGなし"

      unknown_steps = post_status_tracker_steps("unknown")
      assert_equal %i[upcoming upcoming], unknown_steps.map { |step| step[:state] }
      assert_equal 0, unknown_steps.count { |step| step[:current] }
    end

    I18n.with_locale(:en) do
      ready_step = post_status_tracker_steps("scheduled", flow: :review_scheduled, review_gate_state: :ready, review_policy: :no_ng)[1]
      assert_equal "Review & Scheduled", ready_step[:label]
      assert_equal "No NG · Ready", ready_step[:sublabel]

      blocked_step = post_status_tracker_steps("scheduled", flow: :review_scheduled, review_gate_state: :blocked_ng, review_policy: :no_ng)[1]
      assert_equal :warning, blocked_step[:state]
      assert_equal "Has NG · Will expire", blocked_step[:sublabel]

      awaiting_step = post_status_tracker_steps("scheduled", flow: :review_scheduled, review_gate_state: :awaiting_ok, review_policy: :require_ok)[1]
      assert_equal "Awaiting OK", awaiting_step[:sublabel]
      assert_includes awaiting_step[:tooltip], "At least one OK review is required"
    end
  end

  test "post_status_tracker renders flow-specific localized tracker markup in regular and compact modes" do
    I18n.with_locale(:ja) do
      draft_html = post_status_tracker("draft", flow: :immediate)
      assert_includes draft_html, %(data-post-status-tracker="draft")
      assert_includes draft_html, %(data-tracker-flow="immediate")
      assert_includes draft_html, %(grid-cols-2)
      assert_includes draft_html, "予約なし（手動公開）"
      assert_includes draft_html, "下書き"
      assert_includes draft_html, "投稿済み"
      assert_not_includes draft_html, "予約中"
      assert_not_includes draft_html, "投稿中"

      scheduled_html = post_status_tracker("scheduled", flow: :scheduled)
      assert_includes scheduled_html, %(data-post-status-tracker="scheduled")
      assert_includes scheduled_html, %(data-tracker-flow="scheduled")
      assert_includes scheduled_html, %(data-tracker-compact="false")
      assert_includes scheduled_html, %(grid-cols-3)
      assert_includes scheduled_html, %(aria-current="step")
      assert_includes scheduled_html, "時間指定で自動公開"
      assert_includes scheduled_html, "下書き"
      assert_includes scheduled_html, "予約中"
      assert_includes scheduled_html, "投稿済み"
      assert_not_includes scheduled_html, "投稿中"

      review_html = post_status_tracker("scheduled", flow: :review_scheduled, review_gate_state: :blocked_ng, compact: true)
      assert_includes review_html, %(data-tracker-flow="review_scheduled")
      assert_includes review_html, %(data-tracker-compact="true")
      assert_includes review_html, %(data-tracker-review-state="blocked_ng")
      assert_includes review_html, "レビュー付き予約（NGなしで公開）"
      assert_includes review_html, "レビュー・予約中"
      assert_includes review_html, "NGあり・時間切れ予定"

      compact_expired_html = post_status_tracker("expired", compact: true)
      assert_includes compact_expired_html, %(data-post-status-tracker="expired")
      assert_includes compact_expired_html, %(data-tracker-flow="review_scheduled")
      assert_includes compact_expired_html, %(data-tracker-step="expired")
      assert_includes compact_expired_html, %(data-tracker-state="warning")
      assert_includes compact_expired_html, "時間切れ"
    end

    I18n.with_locale(:en) do
      html = post_status_tracker("failed", flow: :immediate)
      assert_includes html, %(data-post-status-tracker="failed")
      assert_includes html, %(data-tracker-flow="immediate")
      assert_includes html, %(data-tracker-step="failed")
      assert_includes html, %(data-tracker-state="error")
      assert_includes html, "Manual publish"
      assert_includes html, "Draft"
      assert_includes html, "Failed"
    end
  end

  test "post_status_tracker_steps uses high-contrast neutral styling for upcoming labels" do
    upcoming_steps = post_status_tracker_steps("draft", flow: :scheduled).select { |step| step[:state] == :upcoming }
    assert_equal 2, upcoming_steps.size
    upcoming_steps.each do |step|
      assert_includes step[:label_class], "text-gray-600"
      assert_not_includes step[:label_class], "text-gray-400"
      assert_not_includes step[:node_class], "text-gray-300"
    end
  end

  test "post_status_tracker exposes keyboard-focusable step tooltips and accessible descriptions without title attributes" do
    I18n.with_locale(:ja) do
      html = post_status_tracker("expired", flow: :review_scheduled)
      doc = Nokogiri::HTML::DocumentFragment.parse(html)

      steps = doc.css("li[data-tracker-step]")
      assert_equal 3, steps.size

      tooltip_ids = []
      steps.each do |step_node|
        assert_nil step_node["title"], "Step <li> should not rely on native title tooltip"
        button = step_node.at_css("button[type='button']")
        assert_not_nil button, "Each tracker step should provide a keyboard-focusable button"
        described_by = button["aria-describedby"]
        assert_predicate described_by, :present?
        tooltip_ids << described_by

        tooltip = step_node.at_css("span##{described_by}[role='tooltip']")
        assert_not_nil tooltip
        assert_predicate tooltip.text.strip, :present?
      end
      assert_equal 3, tooltip_ids.uniq.size

      expired_tooltip = doc.at_css("li[data-tracker-step='expired'] [role='tooltip']")
      assert_includes expired_tooltip.text, "NGレビューがあったため予約時刻の投稿が中止されました"

      summary = doc.at_css("[data-tracker-current-summary]")
      assert_not_nil summary
      assert_includes summary.text, "NGレビューがあったため予約時刻の投稿が中止されました"

      compact_doc = Nokogiri::HTML::DocumentFragment.parse(post_status_tracker("expired", flow: :review_scheduled, compact: true))
      assert_nil compact_doc.at_css("[data-tracker-current-summary]")
      assert_equal 3, compact_doc.css("li[data-tracker-step] button[type='button'][aria-describedby]").size
    end
  end
end
