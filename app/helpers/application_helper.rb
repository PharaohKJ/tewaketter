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
    skipped: "h-0 border-t-2 border-dashed border-gray-300",
    neutral: "h-0.5 bg-gray-300",
    emerald: "h-0.5 bg-emerald-500",
    amber: "h-0.5 bg-amber-400",
    orange: "h-0.5 bg-orange-400",
    blue: "h-0.5 bg-blue-500",
    red: "h-0.5 bg-red-400"
  }.freeze

  POST_STATUS_TRACKER_ACTIVE_NODE_CLASSES = {
    "draft" => "border-2 border-slate-700 bg-slate-700 text-white ring-4 ring-slate-200",
    "scheduled" => "border-2 border-amber-500 bg-amber-500 text-white ring-4 ring-amber-100",
    "posting" => "border-2 border-blue-600 bg-blue-600 text-white ring-4 ring-blue-100",
    "published" => "border-2 border-emerald-600 bg-emerald-600 text-white ring-4 ring-emerald-100",
    "failed" => "border-2 border-red-600 bg-red-600 text-white ring-4 ring-red-100",
    "expired" => "border-2 border-orange-500 bg-orange-500 text-white ring-4 ring-orange-100"
  }.freeze

  POST_STATUS_TRACKER_ACTIVE_LABEL_CLASSES = {
    "draft" => "font-bold text-slate-900",
    "scheduled" => "font-bold text-amber-900",
    "posting" => "font-bold text-blue-800",
    "published" => "font-bold text-emerald-800",
    "failed" => "font-bold text-red-800",
    "expired" => "font-bold text-orange-800"
  }.freeze

  def post_status_badge_class(status)
    POST_STATUS_BADGE_CLASSES.fetch(status.to_s, DEFAULT_POST_STATUS_BADGE_CLASS)
  end

  def post_status_label(status)
    I18n.t("posts.statuses.#{status}", default: status.to_s)
  end

  def post_status_icon(status, animated: false, variant: :badge, extra_class: nil)
    status_key = status.to_s
    icon_name =
      if status_key == "posting" && animated
        "spinner"
      elsif status_key == "published" && variant == :node
        "check"
      else
        POST_STATUS_ICON_NAMES.fetch(status_key, "circle_dot")
      end

    classes = [ extra_class, (icon_name == "spinner" ? "motion-safe:animate-spin" : nil) ].compact.join(" ")
    tag.svg(
      post_status_icon_paths(icon_name),
      xmlns: "http://www.w3.org/2000/svg",
      viewBox: "0 0 24 24",
      fill: "none",
      stroke: "currentColor",
      "stroke-width": "2",
      "stroke-linecap": "round",
      "stroke-linejoin": "round",
      aria: { hidden: true },
      data: { status_icon: icon_name },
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

  def post_status_tracker_steps(status, publishing_path: :unknown)
    status_key = status.to_s
    resolved_path = normalize_publishing_path(publishing_path)
    step_specs, connector_tones =
      case status_key
      when "draft"
        [
          [ [ "draft", :current ], [ "scheduled", :upcoming ], [ "posting", :upcoming ], [ "published", :upcoming ] ],
          %i[upcoming upcoming upcoming]
        ]
      when "scheduled"
        [
          [ [ "draft", :completed ], [ "scheduled", :current ], [ "posting", :upcoming ], [ "published", :upcoming ] ],
          %i[amber upcoming upcoming]
        ]
      when "expired"
        [
          [ [ "draft", :completed ], [ "expired", :warning ], [ "posting", :upcoming ], [ "published", :upcoming ] ],
          %i[orange upcoming upcoming]
        ]
      when "posting"
        case resolved_path
        when :scheduled
          [
            [ [ "draft", :completed ], [ "scheduled", :completed ], [ "posting", :current ], [ "published", :upcoming ] ],
            %i[emerald blue upcoming]
          ]
        when :immediate
          [
            [ [ "draft", :completed ], [ "scheduled", :skipped ], [ "posting", :current ], [ "published", :upcoming ] ],
            %i[skipped skipped upcoming]
          ]
        else
          [
            [ [ "draft", :completed ], [ "scheduled", :unknown ], [ "posting", :current ], [ "published", :upcoming ] ],
            %i[neutral neutral upcoming]
          ]
        end
      when "failed"
        case resolved_path
        when :scheduled
          [
            [ [ "draft", :completed ], [ "scheduled", :completed ], [ "failed", :error ], [ "published", :upcoming ] ],
            %i[emerald red upcoming]
          ]
        when :immediate
          [
            [ [ "draft", :completed ], [ "scheduled", :skipped ], [ "failed", :error ], [ "published", :upcoming ] ],
            %i[skipped skipped upcoming]
          ]
        else
          [
            [ [ "draft", :completed ], [ "scheduled", :unknown ], [ "failed", :error ], [ "published", :upcoming ] ],
            %i[neutral neutral upcoming]
          ]
        end
      when "published"
        case resolved_path
        when :scheduled
          [
            [ [ "draft", :completed ], [ "scheduled", :completed ], [ "posting", :completed ], [ "published", :current ] ],
            %i[emerald emerald emerald]
          ]
        when :immediate
          [
            [ [ "draft", :completed ], [ "scheduled", :skipped ], [ "posting", :completed ], [ "published", :current ] ],
            %i[skipped skipped emerald]
          ]
        else
          [
            [ [ "draft", :completed ], [ "scheduled", :unknown ], [ "posting", :completed ], [ "published", :current ] ],
            %i[neutral neutral emerald]
          ]
        end
      else
        [
          [ [ "draft", :upcoming ], [ "scheduled", :upcoming ], [ "posting", :upcoming ], [ "published", :upcoming ] ],
          %i[upcoming upcoming upcoming]
        ]
      end

    step_specs.each_with_index.map do |(step_status, state), index|
      label = post_status_label(step_status)
      state_label = I18n.t("posts.status_tracker.states.#{state}", default: state.to_s)
      description =
        if step_status == "scheduled" && state == :skipped
          I18n.t("posts.status_tracker.tooltips.scheduled_skipped", default: label)
        elsif step_status == "scheduled" && state == :unknown
          I18n.t("posts.status_tracker.tooltips.scheduled_unknown", default: label)
        else
          I18n.t("posts.status_tracker.tooltips.#{step_status}", default: label)
        end
      tooltip = I18n.locale == :ja ? "#{label}（#{state_label}）: #{description}" : "#{label} (#{state_label}): #{description}"

      {
        status: step_status,
        state: state,
        current: %i[current warning error].include?(state),
        animated: step_status == "posting" && state == :current,
        label: label,
        state_label: state_label,
        tooltip: tooltip,
        node_class: post_status_tracker_node_class(step_status, state),
        label_class: post_status_tracker_label_class(step_status, state),
        connector_before_class: index.positive? ? POST_STATUS_TRACKER_CONNECTOR_CLASSES.fetch(connector_tones[index - 1]) : nil,
        connector_after_class: index < step_specs.size - 1 ? POST_STATUS_TRACKER_CONNECTOR_CLASSES.fetch(connector_tones[index]) : nil
      }
    end
  end

  def post_status_tracker(status, publishing_path: :unknown, compact: false, extra_class: nil)
    status_key = status.to_s
    render partial: "posts/status_tracker", locals: {
      status: status_key,
      steps: post_status_tracker_steps(status_key, publishing_path: publishing_path),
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
    else
      safe_join([
        tag.circle(cx: "12", cy: "12", r: "9"),
        tag.circle(cx: "12", cy: "12", r: "2", fill: "currentColor", stroke: "none")
      ])
    end
  end

  def normalize_publishing_path(publishing_path)
    case publishing_path&.to_s
    when "scheduled" then :scheduled
    when "immediate" then :immediate
    else :unknown
    end
  end

  def post_status_tracker_node_class(step_status, state)
    case state
    when :completed
      "border-2 border-emerald-500 bg-emerald-50 text-emerald-700"
    when :skipped
      "border-2 border-dashed border-gray-300 bg-gray-100 text-gray-500"
    when :unknown
      "border-2 border-gray-300 bg-gray-50 text-gray-600"
    when :current, :warning, :error
      POST_STATUS_TRACKER_ACTIVE_NODE_CLASSES.fetch(step_status, "border-2 border-slate-700 bg-slate-700 text-white")
    else
      "border-2 border-gray-300 bg-white text-gray-500"
    end
  end

  def post_status_tracker_label_class(step_status, state)
    case state
    when :completed
      "font-medium text-emerald-800"
    when :skipped, :unknown
      "font-normal text-gray-600"
    when :current, :warning, :error
      POST_STATUS_TRACKER_ACTIVE_LABEL_CLASSES.fetch(step_status, "font-bold text-slate-900")
    else
      "font-normal text-gray-600"
    end
  end
end
