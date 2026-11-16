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
end
