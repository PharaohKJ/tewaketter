module ApplicationHelper
  JAPANESE_WDAYS = %w[日 月 火 水 木 金 土].freeze
  DEFAULT_SCHEDULE_STEP_SECONDS = 5.minutes.to_i

  def default_scheduled_at(reference_time = Time.current)
    Time.zone.at(((reference_time.to_i / DEFAULT_SCHEDULE_STEP_SECONDS) + 2) * DEFAULT_SCHEDULE_STEP_SECONDS)
  end

  def scheduled_at_input_value(post, reference_time = Time.current)
    time = post.scheduled_at&.in_time_zone || default_scheduled_at(reference_time)
    time.strftime("%Y-%m-%dT%H:%M")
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
        eventNameRequired: I18n.t("draft_assistant.errors.event_name_required"),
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

  def post_status_badge_class(status)
    POST_STATUS_BADGE_CLASSES.fetch(status.to_s, DEFAULT_POST_STATUS_BADGE_CLASS)
  end

  def post_status_label(status)
    I18n.t("posts.statuses.#{status}", default: status.to_s)
  end

  def post_status_badge(status, extra_class: nil)
    status_key = status.to_s
    classes = [
      "inline-flex items-center rounded-full border px-2.5 py-0.5 text-xs font-semibold",
      post_status_badge_class(status_key),
      extra_class
    ].compact.join(" ")
    content_tag(:span, post_status_label(status_key), class: classes, data: { post_status: status_key })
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
        minutes = [(diff / 60.0).round, 1].max
        future ? "in #{minutes} min#{'s' if minutes != 1}" : "#{minutes} min#{'s' if minutes != 1} ago"
      when 3600...86400
        hours = [(diff / 3600.0).round, 1].max
        future ? "in #{hours} hour#{'s' if hours != 1}" : "#{hours} hour#{'s' if hours != 1} ago"
      when 86400...2592000
        days = [(diff / 86400.0).round, 1].max
        future ? "in #{days} day#{'s' if days != 1}" : "#{days} day#{'s' if days != 1} ago"
      when 2592000...31536000
        months = [(diff / 2592000.0).round, 1].max
        future ? "in #{months} mo#{'s' if months != 1}" : "#{months} mo#{'s' if months != 1} ago"
      else
        years = [(diff / 31536000.0).round, 1].max
        future ? "in #{years} yr#{'s' if years != 1}" : "#{years} yr#{'s' if years != 1} ago"
      end
    else
      case diff
      when 0...60
        future ? "まもなく" : "たった今"
      when 60...3600
        minutes = [(diff / 60.0).round, 1].max
        future ? "#{minutes}分後" : "#{minutes}分前"
      when 3600...86400
        hours = [(diff / 3600.0).round, 1].max
        future ? "#{hours}時間後" : "#{hours}時間前"
      when 86400...2592000
        days = [(diff / 86400.0).round, 1].max
        future ? "#{days}日後" : "#{days}日前"
      when 2592000...31536000
        months = [(diff / 2592000.0).round, 1].max
        future ? "#{months}ヶ月後" : "#{months}ヶ月前"
      else
        years = [(diff / 31536000.0).round, 1].max
        future ? "#{years}年後" : "#{years}年前"
      end
    end
  end
end
