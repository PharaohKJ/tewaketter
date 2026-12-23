require "test_helper"

class ProjectEventTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(x_uid: "mock:owner", username: "owner", name: "Owner")
    @project = Project.create!(name: "Community X", creator: @user)
  end

  test "validates required name, field lengths, url format, and datetime order" do
    event = @project.events.new(name: "   ")
    assert_not event.valid?
    assert_includes event.errors.attribute_names, :name

    event.name = "a" * (ProjectEvent::MAX_NAME_LENGTH + 1)
    assert_not event.valid?
    assert_includes event.errors.attribute_names, :name

    event.name = "Kickoff Meetup"
    event.description = "a" * (ProjectEvent::MAX_DESCRIPTION_LENGTH + 1)
    assert_not event.valid?
    assert_includes event.errors.attribute_names, :description

    event.description = "説明文"
    event.venue = "a" * (ProjectEvent::MAX_VENUE_LENGTH + 1)
    assert_not event.valid?
    assert_includes event.errors.attribute_names, :venue

    event.venue = "オンライン"
    event.organizer = "a" * (ProjectEvent::MAX_ORGANIZER_LENGTH + 1)
    assert_not event.valid?
    assert_includes event.errors.attribute_names, :organizer

    event.organizer = "運営チーム"
    event.audience = "a" * (ProjectEvent::MAX_AUDIENCE_LENGTH + 1)
    assert_not event.valid?
    assert_includes event.errors.attribute_names, :audience

    event.audience = "初めて参加する方"
    event.url = "http:/missing-host"
    assert_not event.valid?
    assert_includes event.errors.attribute_names, :url

    event.url = "https://example.com/events/kickoff"
    event.starts_at = Time.zone.parse("2027-04-10T10:00")
    event.ends_at = Time.zone.parse("2027-03-20T10:00")
    assert_not event.valid?
    assert_includes event.errors.attribute_names, :ends_at

    event.ends_at = event.starts_at
    assert event.valid?

    event.ends_at = Time.zone.parse("2027-04-10T12:00")
    assert event.valid?
  end

  test "supports multiple events per project ordered by starts_at with undated events last" do
    tbd = @project.events.create!(name: "日程未定イベント")
    later = @project.events.create!(name: "本祭", starts_at: Time.zone.parse("2027-06-01T10:00"))
    earlier = @project.events.create!(name: "キックオフ", starts_at: Time.zone.parse("2027-05-01T19:00"))

    assert_equal [ earlier.id, later.id, tbd.id ], @project.events.ordered.pluck(:id)
  end

  test "defaults schedule_tentative to false and allows marking an event schedule as tentative" do
    event = @project.events.create!(name: "仮決めイベント")
    assert_equal false, event.schedule_tentative?

    event.update!(schedule_tentative: true)
    assert_equal true, event.reload.schedule_tentative?
  end

  test "validates hashtags length and parses hashtag_list consistently" do
    event = @project.events.new(name: "懇親会", hashtags: "a" * (ProjectEvent::MAX_HASHTAGS_LENGTH + 1))
    assert_not event.valid?
    assert_includes event.errors.attribute_names, :hashtags

    event.hashtags = "BuriKaigi懇親会, #懇親会  #BuriKaigi懇親会 #"
    assert event.valid?
    assert_equal [ "#BuriKaigi懇親会", "#懇親会" ], event.hashtag_list
  end
end
