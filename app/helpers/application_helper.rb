module ApplicationHelper
  JAPANESE_WDAYS = %w[日 月 火 水 木 金 土].freeze

  def japanese_wday(time)
    JAPANESE_WDAYS[time.wday]
  end

  def format_datetime_tag(time, detail: false, plain: false)
    return "" unless time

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
