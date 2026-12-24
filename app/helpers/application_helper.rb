module ApplicationHelper
  JAPANESE_WDAYS = %w[日 月 火 水 木 金 土].freeze
  DEFAULT_SCHEDULE_STEP_SECONDS = 5.minutes.to_i

  def external_http_link_to(label, url)
    uri = URI.parse(url.to_s)
    return unless uri.is_a?(URI::HTTP) && uri.host.present?

    link_to label, uri.to_s, target: "_blank", rel: "noopener noreferrer", class: "font-medium text-blue-700 hover:underline"
  rescue URI::InvalidURIError
    nil
  end

  def default_scheduled_at(reference_time = Time.current)
    Time.zone.at(((reference_time.to_i / DEFAULT_SCHEDULE_STEP_SECONDS) + 2) * DEFAULT_SCHEDULE_STEP_SECONDS)
  end

  def scheduled_at_input_value(post, reference_time = Time.current)
    time = post.scheduled_at&.in_time_zone || default_scheduled_at(reference_time)
    time.strftime("%Y-%m-%dT%H:%M")
  end

  def datetime_local_input_value(time)
    time&.in_time_zone&.strftime("%Y-%m-%dT%H:%M")
  end

  def message_assistant_form_data(project, default_tab: "generate")
    {
      controller: "image-selection message-assistant",
      message_assistant_generate_url_value: generate_project_draft_assistant_path(project),
      message_assistant_proofread_url_value: proofread_project_draft_assistant_path(project),
      message_assistant_regenerate_url_value: regenerate_project_draft_assistant_path(project),
      message_assistant_default_tab_value: default_tab,
      message_assistant_configured_value: MessageApi.configured?,
      message_assistant_i18n_value: {
        locale: I18n.locale.to_s,
        generating: I18n.t("draft_assistant.status.generating"),
        proofreading: I18n.t("draft_assistant.status.proofreading"),
        regenerating: I18n.t("draft_assistant.status.regenerating"),
        applied: I18n.t("draft_assistant.status.applied"),
        notConfigured: I18n.t("draft_assistant.errors.not_configured"),
        bulletPointsRequired: I18n.t("draft_assistant.errors.bullet_points_required"),
        draftMessageRequired: I18n.t("draft_assistant.errors.draft_message_required"),
        additionalInstructionRequired: I18n.t("draft_assistant.errors.additional_instruction_required"),
        networkError: I18n.t("draft_assistant.errors.network_error"),
        resultsHeading: I18n.t("draft_assistant.results.heading", total: "%{count}"),
        proofreadHeading: I18n.t("draft_assistant.results.proofread_heading"),
        optionLabel: I18n.t("draft_assistant.results.option_label", index: "%{index}"),
        lengthBadge: I18n.t("draft_assistant.results.length_badge", length: "%{length}"),
        applyAction: I18n.t("draft_assistant.actions.apply"),
        warningsHeading: I18n.t("draft_assistant.results.warnings_heading"),
        consistencyMismatch: I18n.t("draft_assistant.warnings.consistency_mismatch"),
        consistencyMismatchWithType: I18n.t("draft_assistant.warnings.consistency_mismatch_with_type"),
        consistencyMissing: I18n.t("draft_assistant.warnings.consistency_missing"),
        consistencyMissingWithValue: I18n.t("draft_assistant.warnings.consistency_missing_with_value"),
        warningFieldLabels: {
          start_at: I18n.t("draft_assistant.warnings.fields.start_at"),
          starts_at: I18n.t("draft_assistant.warnings.fields.start_at"),
          end_at: I18n.t("draft_assistant.warnings.fields.end_at"),
          ends_at: I18n.t("draft_assistant.warnings.fields.end_at"),
          url: I18n.t("draft_assistant.warnings.fields.url")
        },
        warningValueTypeLabels: {
          date: I18n.t("draft_assistant.warnings.value_types.date"),
          time: I18n.t("draft_assistant.warnings.value_types.time"),
          url: I18n.t("draft_assistant.warnings.value_types.url")
        },
        bulletsHeading: I18n.t("draft_assistant.results.bullets_heading"),
        bulletReflected: I18n.t("draft_assistant.results.bullet_reflected"),
        bulletNotReflected: I18n.t("draft_assistant.results.bullet_not_reflected"),
        changesHeading: I18n.t("draft_assistant.results.changes_heading"),
        noChanges: I18n.t("draft_assistant.results.no_changes"),
        emptyText: I18n.t("draft_assistant.results.empty_text"),
        regenerateToggle: I18n.t("draft_assistant.actions.regenerate_toggle"),
        regenerateSubmit: I18n.t("draft_assistant.actions.regenerate_submit"),
        regeneratePlaceholder: I18n.t("draft_assistant.fields.regenerate_instruction_placeholder")
      }.to_json
    }
  end

  DEFAULT_POST_STATUS_BADGE_CLASS = "bg-gray-100 text-gray-700 border-gray-200".freeze
  POST_STATUS_BADGE_CLASSES = {
    "draft" => "bg-gray-100 text-gray-700 border-gray-200",
    "scheduled" => "bg-amber-50 text-amber-800 border-amber-300",
    "posting" => "bg-blue-50 text-blue-800 border-blue-200 animate-pulse",
    "published" => "bg-green-50 text-green-800 border-green-200",
    "failed" => "bg-red-50 text-red-800 border-red-200",
    "expired" => "bg-orange-50 text-orange-800 border-orange-300"
  }.freeze

  POST_STATUS_ICON_NAMES = {
    "draft" => "pencil",
    "scheduled" => "clock",
    "posting" => "paper_airplane",
    "published" => "check_circle",
    "failed" => "exclamation_triangle",
    "expired" => "hourglass"
  }.freeze

  POST_STATUS_TRACKER_CONNECTOR_CLASSES = {
    upcoming: "h-0.5 bg-gray-200",
    emerald: "h-0.5 bg-emerald-500",
    amber: "h-0.5 bg-amber-400",
    indigo: "h-0.5 bg-indigo-500",
    orange: "h-0.5 bg-orange-400",
    blue: "h-0.5 bg-blue-500",
    red: "h-0.5 bg-red-400"
  }.freeze

  POST_STATUS_TRACKER_ACTIVE_NODE_CLASSES = {
    "draft" => "border-2 border-slate-700 bg-slate-700 text-white ring-4 ring-slate-200",
    "scheduled" => "border-2 border-amber-500 bg-amber-500 text-white ring-4 ring-amber-100",
    "review_ready" => "border-2 border-indigo-600 bg-indigo-600 text-white ring-4 ring-indigo-100",
    "review_blocked_ng" => "border-2 border-orange-500 bg-orange-500 text-white ring-4 ring-orange-100",
    "review_awaiting_ok" => "border-2 border-amber-500 bg-amber-500 text-white ring-4 ring-amber-100",
    "posting" => "border-2 border-blue-600 bg-blue-600 text-white ring-4 ring-blue-100",
    "published" => "border-2 border-emerald-600 bg-emerald-600 text-white ring-4 ring-emerald-100",
    "failed" => "border-2 border-red-600 bg-red-600 text-white ring-4 ring-red-100",
    "expired" => "border-2 border-orange-500 bg-orange-500 text-white ring-4 ring-orange-100"
  }.freeze

  POST_STATUS_TRACKER_ACTIVE_LABEL_CLASSES = {
    "draft" => "font-bold text-slate-900",
    "scheduled" => "font-bold text-amber-900",
    "review_ready" => "font-bold text-indigo-900",
    "review_blocked_ng" => "font-bold text-orange-800",
    "review_awaiting_ok" => "font-bold text-amber-900",
    "posting" => "font-bold text-blue-800",
    "published" => "font-bold text-emerald-800",
    "failed" => "font-bold text-red-800",
    "expired" => "font-bold text-orange-800"
  }.freeze

  POST_STATUS_TRACKER_FLOW_BADGE_CLASSES = {
    immediate: "border-slate-200 bg-slate-100 text-slate-700",
    scheduled: "border-amber-200 bg-amber-50 text-amber-900",
    review_scheduled: "border-indigo-200 bg-indigo-50 text-indigo-800"
  }.freeze

  POST_STATUS_TRACKER_REVIEW_SUBLABEL_CLASSES = {
    ready: "border-indigo-200 bg-indigo-50 text-indigo-800",
    blocked_ng: "border-orange-300 bg-orange-50 text-orange-900",
    awaiting_ok: "border-amber-300 bg-amber-50 text-amber-900"
  }.freeze

  def post_status_badge_class(status)
    POST_STATUS_BADGE_CLASSES.fetch(status.to_s, DEFAULT_POST_STATUS_BADGE_CLASS)
  end

  def post_status_label(status)
    I18n.t("posts.statuses.#{status}", default: status.to_s)
  end

  def post_status_icon(status, animated: false, variant: :badge, extra_class: nil, icon_name: nil)
    status_key = status.to_s
    resolved_icon_name =
      if icon_name.present?
        icon_name.to_s
      elsif status_key == "posting" && animated
        "spinner"
      elsif status_key == "published" && variant == :node
        "check"
      else
        POST_STATUS_ICON_NAMES.fetch(status_key, "circle_dot")
      end

    classes = [ extra_class, (resolved_icon_name == "spinner" ? "motion-safe:animate-spin" : nil) ].compact.join(" ")
    tag.svg(
      post_status_icon_paths(resolved_icon_name),
      xmlns: "http://www.w3.org/2000/svg",
      viewBox: "0 0 24 24",
      fill: "none",
      stroke: "currentColor",
      "stroke-width": "2",
      "stroke-linecap": "round",
      "stroke-linejoin": "round",
      aria: { hidden: true },
      data: { status_icon: resolved_icon_name },
      class: classes.presence
    )
  end

  def post_status_badge(status, extra_class: nil)
    status_key = status.to_s
    classes = [
      "inline-flex items-center gap-1 rounded-full border px-2.5 py-0.5 text-xs font-semibold",
      post_status_badge_class(status_key),
      extra_class
    ].compact.join(" ")
    icon = post_status_icon(status_key, animated: status_key == "posting", variant: :badge, extra_class: "h-3.5 w-3.5 shrink-0")
    content_tag(:span, safe_join([ icon, post_status_label(status_key) ]), class: classes, data: { post_status: status_key })
  end

  def post_status_tracker_flow_label(flow, review_policy: PostReviewPolicy::DEFAULT_POLICY, compact: false)
    resolved_flow = normalize_delivery_flow(flow, nil)
    policy = PostReviewPolicy.new(review_policy)
    case resolved_flow
    when :immediate
      I18n.t("posts.status_tracker.flows.immediate")
    when :scheduled
      I18n.t("posts.status_tracker.flows.scheduled")
    when :review_scheduled
      key = compact ? "#{policy.mode}_compact" : policy.mode.to_s
      I18n.t("posts.status_tracker.flows.review_scheduled.#{key}")
    end
  end

  def post_status_tracker_steps(status, flow: nil, review_gate_state: :ready, review_policy: PostReviewPolicy::DEFAULT_POLICY)
    status_key = status.to_s
    resolved_flow = normalize_delivery_flow(flow, status_key)
    policy = PostReviewPolicy.new(review_policy)
    gate_state = normalize_review_gate_state(review_gate_state)
    step_specs, connector_tones = tracker_step_specs_for(status_key, resolved_flow, gate_state)

    step_specs.each_with_index.map do |(step_status, state), index|
      is_review_step = resolved_flow == :review_scheduled && step_status == "scheduled"
      is_active_review_step = is_review_step && %i[current warning].include?(state)
      label = is_review_step ? I18n.t("posts.status_tracker.steps.review_scheduled") : post_status_label(step_status)
      review_state_key = gate_state == :ready ? "ready_#{policy.mode}" : gate_state.to_s
      sublabel = is_active_review_step ? I18n.t("posts.status_tracker.review_states.#{review_state_key}") : nil
      state_label = sublabel || I18n.t("posts.status_tracker.states.#{state}", default: state.to_s)
      description = tracker_step_description(step_status, state, is_review_step:, review_state_key:, policy:)
      tooltip = I18n.locale == :ja ? "#{label}（#{state_label}）: #{description}" : "#{label} (#{state_label}): #{description}"
      style_key = is_active_review_step ? "review_#{gate_state}" : step_status
      icon_name =
        if is_review_step
          state == :warning ? "exclamation_triangle" : "shield_check"
        end

      {
        status: step_status,
        state: state,
        current: %i[current warning error].include?(state),
        animated: step_status == "posting" && state == :current,
        icon_name: icon_name,
        label: label,
        sublabel: sublabel,
        sublabel_class: is_active_review_step ? POST_STATUS_TRACKER_REVIEW_SUBLABEL_CLASSES.fetch(gate_state) : nil,
        review_gate_state: is_active_review_step ? gate_state : nil,
        state_label: state_label,
        tooltip: tooltip,
        node_class: post_status_tracker_node_class(style_key, state),
        label_class: post_status_tracker_label_class(style_key, state),
        connector_before_class: index.positive? ? POST_STATUS_TRACKER_CONNECTOR_CLASSES.fetch(connector_tones[index - 1]) : nil,
        connector_after_class: index < step_specs.size - 1 ? POST_STATUS_TRACKER_CONNECTOR_CLASSES.fetch(connector_tones[index]) : nil
      }
    end
  end

  def post_status_tracker(post_or_status, flow: nil, review_gate_state: nil, review_policy: nil, compact: false, persisted_only: false, extra_class: nil)
    if post_or_status.is_a?(Post)
      post = post_or_status
      use_persisted = persisted_only && post.persisted?
      status_key = (use_persisted ? post.status_in_database : post.status).to_s
      resolved_flow = normalize_delivery_flow(flow || post.delivery_flow(persisted_only: use_persisted), status_key)
      resolved_policy = review_policy || post.review_policy.mode
      resolved_gate_state = review_gate_state || (resolved_flow == :review_scheduled && status_key == "scheduled" ? post.review_gate_state : :ready)
    else
      status_key = post_or_status.to_s
      resolved_flow = normalize_delivery_flow(flow, status_key)
      resolved_policy = review_policy || PostReviewPolicy::DEFAULT_POLICY
      resolved_gate_state = review_gate_state || :ready
    end

    render partial: "posts/status_tracker", locals: {
      status: status_key,
      flow: resolved_flow,
      flow_label: post_status_tracker_flow_label(resolved_flow, review_policy: resolved_policy, compact: compact),
      flow_badge_class: POST_STATUS_TRACKER_FLOW_BADGE_CLASSES.fetch(resolved_flow),
      steps: post_status_tracker_steps(status_key, flow: resolved_flow, review_gate_state: resolved_gate_state, review_policy: resolved_policy),
      compact: compact,
      extra_class: extra_class
    }
  end

  def post_status_options
    Post.statuses.keys.map { |status| [ post_status_label(status), status ] }
  end

  def scheduled_delivery_relative_text(time, from_time = Time.current)
    return "" unless time

    diff_seconds = (time - from_time).round
    if diff_seconds >= 60
      I18n.t("posts.show.schedule_relative_future", relative: format_relative_time(time, from_time))
    elsif diff_seconds > -60
      I18n.t("posts.show.schedule_relative_imminent")
    else
      I18n.t("posts.show.schedule_relative_overdue", relative: format_relative_time(time, from_time))
    end
  end

  def japanese_wday(time)
    JAPANESE_WDAYS[time.in_time_zone.wday]
  end

  def format_datetime_tag(time, detail: false, plain: false)
    return "" unless time

    time = time.in_time_zone
    wday_name = japanese_wday(time)
    wday_class = case time.wday
    when 0 then "text-red-600 font-medium"
    when 6 then "text-blue-600 font-medium"
    else "text-gray-700 font-medium"
    end

    date_part = time.strftime("%y/%m/%d")
    time_part = time.strftime("%H:%M")

    if plain
      formatted = "#{date_part}(#{wday_name}) #{time_part}"
      formatted = "#{formatted} - #{format_relative_time(time)}" if detail
      formatted
    else
      wday_tag = content_tag(:span, "(#{wday_name})", class: wday_class)
      formatted = "#{date_part}#{wday_tag} #{time_part}".html_safe
      if detail
        rel = format_relative_time(time)
        formatted = "#{formatted} - #{rel}".html_safe
      end
      formatted
    end
  end

  def format_relative_time(time, from_time = Time.current)
    return "" unless time

    future = time > from_time
    diff = (time - from_time).abs.round

    if I18n.locale == :en
      case diff
      when 0...60
        future ? "in a moment" : "just now"
      when 60...3600
        minutes = [ (diff / 60.0).round, 1 ].max
        future ? "in #{minutes} min#{'s' if minutes != 1}" : "#{minutes} min#{'s' if minutes != 1} ago"
      when 3600...86400
        hours = [ (diff / 3600.0).round, 1 ].max
        future ? "in #{hours} hour#{'s' if hours != 1}" : "#{hours} hour#{'s' if hours != 1} ago"
      when 86400...2592000
        days = [ (diff / 86400.0).round, 1 ].max
        future ? "in #{days} day#{'s' if days != 1}" : "#{days} day#{'s' if days != 1} ago"
      when 2592000...31536000
        months = [ (diff / 2592000.0).round, 1 ].max
        future ? "in #{months} mo#{'s' if months != 1}" : "#{months} mo#{'s' if months != 1} ago"
      else
        years = [ (diff / 31536000.0).round, 1 ].max
        future ? "in #{years} yr#{'s' if years != 1}" : "#{years} yr#{'s' if years != 1} ago"
      end
    else
      case diff
      when 0...60
        future ? "まもなく" : "たった今"
      when 60...3600
        minutes = [ (diff / 60.0).round, 1 ].max
        future ? "#{minutes}分後" : "#{minutes}分前"
      when 3600...86400
        hours = [ (diff / 3600.0).round, 1 ].max
        future ? "#{hours}時間後" : "#{hours}時間前"
      when 86400...2592000
        days = [ (diff / 86400.0).round, 1 ].max
        future ? "#{days}日後" : "#{days}日前"
      when 2592000...31536000
        months = [ (diff / 2592000.0).round, 1 ].max
        future ? "#{months}ヶ月後" : "#{months}ヶ月前"
      else
        years = [ (diff / 31536000.0).round, 1 ].max
        future ? "#{years}年後" : "#{years}年前"
      end
    end
  end

  private

  def post_status_icon_paths(icon_name)
    case icon_name
    when "pencil"
      safe_join([
        tag.path(d: "M16.862 3.487a2.1 2.1 0 0 1 2.97 2.97L8.25 18.04 4 19.25l1.21-4.25L16.862 3.487Z"),
        tag.path(d: "M14.75 5.6 18.4 9.25")
      ])
    when "clock"
      safe_join([
        tag.circle(cx: "12", cy: "12", r: "9"),
        tag.path(d: "M12 7v5l3.5 2")
      ])
    when "paper_airplane"
      safe_join([
        tag.path(d: "M21 3 14 21l-3-7-7-3 17-8Z"),
        tag.path(d: "M21 3 11 14")
      ])
    when "spinner"
      safe_join([
        tag.circle(cx: "12", cy: "12", r: "9", class: "opacity-25"),
        tag.path(d: "M21 12a9 9 0 0 0-9-9")
      ])
    when "check_circle"
      safe_join([
        tag.circle(cx: "12", cy: "12", r: "9"),
        tag.path(d: "m8.5 12.5 2.5 2.5 4.5-5")
      ])
    when "check"
      tag.path(d: "m5 13 4 4L19 7")
    when "exclamation_triangle"
      safe_join([
        tag.path(d: "M10.3 3.9 2.8 17a2 2 0 0 0 1.7 3h15a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0Z"),
        tag.path(d: "M12 9v4"),
        tag.path(d: "M12 17h.01")
      ])
    when "hourglass"
      safe_join([
        tag.path(d: "M6 3h12"),
        tag.path(d: "M6 21h12"),
        tag.path(d: "M8 3v3.5a4 4 0 0 0 1.6 3.2L12 11.5l2.4-1.8A4 4 0 0 0 16 6.5V3"),
        tag.path(d: "M8 21v-3.5a4 4 0 0 1 1.6-3.2L12 12.5l2.4 1.8A4 4 0 0 1 16 17.5V21")
      ])
    when "shield_check"
      safe_join([
        tag.path(d: "M12 3 5 6v6c0 4.5 3 7.7 7 9 4-1.3 7-4.5 7-9V6l-7-3Z"),
        tag.path(d: "m9 12 2 2 4-4")
      ])
    else
      safe_join([
        tag.circle(cx: "12", cy: "12", r: "9"),
        tag.circle(cx: "12", cy: "12", r: "2", fill: "currentColor", stroke: "none")
      ])
    end
  end

  def normalize_delivery_flow(flow, status_key)
    case flow&.to_s
    when "immediate" then :immediate
    when "scheduled" then :scheduled
    when "review_scheduled" then :review_scheduled
    else
      case status_key
      when "scheduled" then :scheduled
      when "expired" then :review_scheduled
      else :immediate
      end
    end
  end

  def normalize_review_gate_state(review_gate_state)
    case review_gate_state&.to_sym
    when :blocked_ng then :blocked_ng
    when :awaiting_ok then :awaiting_ok
    else :ready
    end
  end

  def tracker_step_specs_for(status_key, flow, gate_state)
    case flow
    when :immediate
      case status_key
      when "draft"
        [ [ [ "draft", :current ], [ "published", :upcoming ] ], %i[upcoming] ]
      when "posting"
        [ [ [ "draft", :completed ], [ "posting", :current ] ], %i[blue] ]
      when "published"
        [ [ [ "draft", :completed ], [ "published", :current ] ], %i[emerald] ]
      when "failed"
        [ [ [ "draft", :completed ], [ "failed", :error ] ], %i[red] ]
      else
        [ [ [ "draft", :upcoming ], [ "published", :upcoming ] ], %i[upcoming] ]
      end
    when :scheduled
      case status_key
      when "draft"
        [ [ [ "draft", :current ], [ "scheduled", :upcoming ], [ "published", :upcoming ] ], %i[upcoming upcoming] ]
      when "scheduled"
        [ [ [ "draft", :completed ], [ "scheduled", :current ], [ "published", :upcoming ] ], %i[amber upcoming] ]
      when "posting"
        [ [ [ "draft", :completed ], [ "scheduled", :completed ], [ "posting", :current ] ], %i[emerald blue] ]
      when "published"
        [ [ [ "draft", :completed ], [ "scheduled", :completed ], [ "published", :current ] ], %i[emerald emerald] ]
      when "failed"
        [ [ [ "draft", :completed ], [ "scheduled", :completed ], [ "failed", :error ] ], %i[emerald red] ]
      else
        [ [ [ "draft", :upcoming ], [ "scheduled", :upcoming ], [ "published", :upcoming ] ], %i[upcoming upcoming] ]
      end
    when :review_scheduled
      case status_key
      when "draft"
        [ [ [ "draft", :current ], [ "scheduled", :upcoming ], [ "published", :upcoming ] ], %i[upcoming upcoming] ]
      when "scheduled"
        step_state, connector_tone =
          case gate_state
          when :blocked_ng then [ :warning, :orange ]
          when :awaiting_ok then [ :current, :amber ]
          else [ :current, :indigo ]
          end
        [ [ [ "draft", :completed ], [ "scheduled", step_state ], [ "published", :upcoming ] ], [ connector_tone, :upcoming ] ]
      when "expired"
        [ [ [ "draft", :completed ], [ "expired", :warning ], [ "published", :upcoming ] ], %i[orange upcoming] ]
      when "posting"
        [ [ [ "draft", :completed ], [ "scheduled", :completed ], [ "posting", :current ] ], %i[emerald blue] ]
      when "published"
        [ [ [ "draft", :completed ], [ "scheduled", :completed ], [ "published", :current ] ], %i[emerald emerald] ]
      when "failed"
        [ [ [ "draft", :completed ], [ "scheduled", :completed ], [ "failed", :error ] ], %i[emerald red] ]
      else
        [ [ [ "draft", :upcoming ], [ "scheduled", :upcoming ], [ "published", :upcoming ] ], %i[upcoming upcoming] ]
      end
    end
  end

  def tracker_step_description(step_status, state, is_review_step:, review_state_key:, policy:)
    if is_review_step
      case state
      when :completed
        I18n.t("posts.status_tracker.tooltips.review_scheduled.completed")
      when :upcoming
        I18n.t("posts.status_tracker.tooltips.review_scheduled.upcoming")
      else
        I18n.t("posts.status_tracker.tooltips.review_scheduled.#{review_state_key}")
      end
    elsif step_status == "expired" && policy.require_ok?
      I18n.t("posts.status_tracker.tooltips.expired_require_ok")
    else
      I18n.t("posts.status_tracker.tooltips.#{step_status}", default: post_status_label(step_status))
    end
  end

  def post_status_tracker_node_class(style_key, state)
    case state
    when :completed
      "border-2 border-emerald-500 bg-emerald-50 text-emerald-700"
    when :current, :warning, :error
      POST_STATUS_TRACKER_ACTIVE_NODE_CLASSES.fetch(style_key, "border-2 border-slate-700 bg-slate-700 text-white")
    else
      "border-2 border-gray-300 bg-white text-gray-500"
    end
  end

  def post_status_tracker_label_class(style_key, state)
    case state
    when :completed
      "font-medium text-emerald-800"
    when :current, :warning, :error
      POST_STATUS_TRACKER_ACTIVE_LABEL_CLASSES.fetch(style_key, "font-bold text-slate-900")
    else
      "font-normal text-gray-600"
    end
  end
end
