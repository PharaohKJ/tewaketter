require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  test "creator becomes the project's first administrator" do
    creator = User.create!(x_uid: "x-creator", username: "creator", name: "Creator")

    project = Project.create!(name: "Campaign", creator:)

    assert_equal [ creator ], project.members
    assert project.admin?(creator)
  end

  test "last administrator cannot leave the project without an administrator" do
    creator = User.create!(x_uid: "x-admin", username: "admin", name: "Admin")
    project = Project.create!(name: "Campaign", creator:)
    membership = project.memberships.find_by!(user: creator)

    assert_not membership.destroy
    assert_equal 1, project.memberships.admin.count
  end

  test "validates description, related_urls and hashtags length and url format" do
    creator = User.create!(x_uid: "x-admin", username: "admin", name: "Admin")
    project = Project.new(name: "Campaign", creator:)

    project.description = "a" * (Project::MAX_DESCRIPTION_LENGTH + 1)
    assert_not project.valid?
    assert_includes project.errors.attribute_names, :description

    project.description = "Valid description"
    project.related_urls.build(label: "メインページ", url: "not-a-valid-url")
    assert_not project.valid?
    assert_includes project.related_urls.first.errors.attribute_names, :url

    project.related_urls.first.url = "http:/missing-host"
    assert_not project.valid?
    assert_includes project.related_urls.first.errors.attribute_names, :url

    project.related_urls.first.label = ""
    project.related_urls.first.url = "https://tewaketter.com"
    assert_not project.valid?
    assert_includes project.related_urls.first.errors.attribute_names, :label

    project.related_urls.first.label = "メインページ"
    project.hashtags = "#tewaketter, #release marketing"
    assert project.valid?
    assert_equal [ "#tewaketter", "#release", "#marketing" ], project.hashtag_list
  end

  test "supports multiple related URLs with label pairs, ignores blank new rows, enforces limit, and supports destroy" do
    creator = User.create!(x_uid: "x-urls", username: "url_admin", name: "URL Admin")
    project = Project.create!(
      name: "Multi URL Project",
      creator:,
      related_urls_attributes: {
        "0" => { label: "メインページ", url: "https://tewaketter.com" },
        "1" => { label: "", url: "" },
        "2" => { label: "参加申込", url: "https://tewaketter.com/apply" }
      }
    )

    assert_equal [
      [ "メインページ", "https://tewaketter.com", 0 ],
      [ "参加申込", "https://tewaketter.com/apply", 1 ]
    ], project.reload.related_urls.pluck(:label, :url, :position)
    assert_equal "https://tewaketter.com", project.primary_related_url

    first_entry = project.related_urls.first
    assert project.update(
      related_urls_attributes: {
        "0" => { id: first_entry.id, _destroy: "1" },
        "1" => { label: "公式ブログ", url: "https://blog.tewaketter.com" }
      }
    )
    assert_equal [
      [ "参加申込", "https://tewaketter.com/apply", 0 ],
      [ "公式ブログ", "https://blog.tewaketter.com", 1 ]
    ], project.reload.related_urls.pluck(:label, :url, :position)

    extra_project = Project.new(name: "Too Many URLs", creator:)
    (Project::MAX_RELATED_URLS_COUNT + 1).times do |i|
      extra_project.related_urls.build(label: "Link #{i}", url: "https://example.com/#{i}")
    end
    assert_not extra_project.valid?
    assert_includes extra_project.errors.attribute_names, :related_urls
  end

  test "validates event detail lengths and datetime order" do
    creator = User.create!(x_uid: "x-event-admin", username: "event_admin", name: "Event Admin")
    project = Project.new(name: "Event Campaign", creator:)

    project.venue = "a" * (Project::MAX_VENUE_LENGTH + 1)
    assert_not project.valid?
    assert_includes project.errors.attribute_names, :venue

    project.venue = "オンライン"
    project.organizer = "a" * (Project::MAX_ORGANIZER_LENGTH + 1)
    assert_not project.valid?
    assert_includes project.errors.attribute_names, :organizer

    project.organizer = "運営チーム"
    project.audience = "a" * (Project::MAX_AUDIENCE_LENGTH + 1)
    assert_not project.valid?
    assert_includes project.errors.attribute_names, :audience

    project.audience = "開発者"
    project.starts_at = Time.zone.parse("2027-04-10T10:00")
    project.ends_at = Time.zone.parse("2027-03-20T10:00")
    assert_not project.valid?
    assert_includes project.errors.attribute_names, :ends_at

    project.ends_at = project.starts_at
    assert project.valid?

    project.ends_at = Time.zone.parse("2027-04-10T20:00")
    assert project.valid?
    assert project.event_details_present?
  end

  test "attaches project image and normalizes card and thumb variants to fixed dimensions" do
    creator = User.create!(x_uid: "x-img-owner", username: "imgowner", name: "Image Owner")
    project = Project.create!(name: "Visual Project", creator:)

    # Wide landscape image (900x300) -> normalized to 640x360 card and 160x160 thumb
    with_generated_png(width: 900, height: 300) do |file|
      project.image.attach(io: file, filename: "wide.png", content_type: "image/png")
      assert project.valid?
      project.save!
    end

    assert project.displayable_image?

    card_variant = project.image.variant(:card).processed
    card_image = MiniMagick::Image.read(card_variant.download)
    assert_equal [ 640, 360 ], [ card_image.width, card_image.height ]

    thumb_variant = project.image.variant(:thumb).processed
    thumb_image = MiniMagick::Image.read(thumb_variant.download)
    assert_equal [ 160, 160 ], [ thumb_image.width, thumb_image.height ]

    # Tall portrait image (200x600) -> also normalized to exact 640x360 and 160x160
    with_generated_png(width: 200, height: 600) do |file|
      project.image.attach(io: file, filename: "tall.png", content_type: "image/png")
      project.save!
    end

    card_variant_tall = project.image.variant(:card).processed
    card_image_tall = MiniMagick::Image.read(card_variant_tall.download)
    assert_equal [ 640, 360 ], [ card_image_tall.width, card_image_tall.height ]
  end

  test "rejects unsupported project image content types and oversized files" do
    creator = User.create!(x_uid: "x-img-invalid", username: "imginvalid", name: "Invalid")
    project = Project.create!(name: "Validation Project", creator:)

    project.image.attach(io: StringIO.new("plain text"), filename: "fake.png", content_type: "image/png")
    assert_not project.valid?
    assert_includes project.errors.attribute_names, :image
    assert_not project.displayable_image?

    project2 = Project.new(name: "Oversized Project", creator:)
    with_generated_png(width: 64, height: 64) do |file|
      project2.image.attach(io: file, filename: "huge.png", content_type: "image/png")
      project2.image.blob.byte_size = Project::MAX_IMAGE_BYTE_SIZE + 1
      assert_not project2.valid?
      assert_includes project2.errors.attribute_names, :image
    end
  end

  test "remove_image purges attached image only when saved without a new upload" do
    creator = User.create!(x_uid: "x-img-rm", username: "imgrm", name: "Remove")
    project = Project.create!(name: "Removable Project", creator:)

    with_generated_png(width: 400, height: 400) do |file|
      project.image.attach(io: file, filename: "square.png", content_type: "image/png")
      project.save!
    end
    assert project.reload.image.attached?

    # Invalid update does not remove image
    assert_not project.update(name: "", remove_image: "1")
    assert project.reload.image.attached?

    # Replacing image while remove_image is checked keeps the new image
    with_generated_png(width: 500, height: 500) do |file|
      assert project.update(image: { io: file, filename: "replacement.png", content_type: "image/png" }, remove_image: "1")
    end
    assert project.reload.image.attached?
    assert_equal "replacement.png", project.image.filename.to_s

    # Valid update with remove_image purges the image
    assert project.update(remove_image: "1")
    assert_not project.reload.image.attached?
  end

  private

  def with_generated_png(width:, height:)
    file = Tempfile.new([ "project-test-", ".png" ])
    file.close
    MiniMagick.convert do |convert|
      convert.size "#{width}x#{height}"
      convert << "xc:#2563eb"
      convert << file.path
    end
    File.open(file.path, "rb") { |io| yield io }
  ensure
    file&.unlink
  end
end
