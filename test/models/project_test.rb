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

  test "validates summary, related_url and hashtags length and url format" do
    creator = User.create!(x_uid: "x-admin", username: "admin", name: "Admin")
    project = Project.new(name: "Campaign", creator:)

    project.summary = "a" * 501
    assert_not project.valid?
    assert_includes project.errors.attribute_names, :summary

    project.summary = "Valid summary"
    project.related_url = "not-a-valid-url"
    assert_not project.valid?
    assert_includes project.errors.attribute_names, :related_url

    project.related_url = "https://example.com/project"
    project.hashtags = "#tewaketter, #release marketing"
    assert project.valid?

    assert_equal [ "#tewaketter", "#release", "#marketing" ], project.hashtag_list
  end
end
