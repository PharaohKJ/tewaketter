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
end
