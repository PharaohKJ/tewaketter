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

  def post_status_badge_class(status)
    case status.to_s
    when "draft" then "bg-gray-100 text-gray-700 border-gray-200"
    when "scheduled" then "bg-amber-50 text-amber-800 border-amber-300"
    when "posting" then "bg-blue-50 text-blue-800 border-blue-200 animate-pulse"
    when "published" then "bg-green-50 text-green-800 border-green-200"
    when "failed", "expired" then "bg-red-50 text-red-800 border-red-200"
    else "bg-gray-100 text-gray-700 border-gray-200"
    end
  end

  def post_status_label(status)
    I18n.t("posts.statuses.#{status}", default: status.to_s)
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
