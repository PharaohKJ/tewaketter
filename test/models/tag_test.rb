require "test_helper"

class TagTest < ActiveSupport::TestCase
  setup do
    @author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    @project1 = Project.create!(name: "Project 1", creator: @author)
    @project2 = Project.create!(name: "Project 2", creator: @author)
  end

  test "name is required and limited to 30 characters" do
    tag = @project1.tags.build(name: "")
    assert_not tag.valid?

    tag.name = "a" * 31
    assert_not tag.valid?

    tag.name = "release"
    assert tag.valid?
  end

  test "tag name is unique per project but can exist across projects" do
    @project1.tags.create!(name: "release")

    duplicate = @project1.tags.build(name: "release")
    assert_not duplicate.valid?

    other_project_tag = @project2.tags.build(name: "release")
    assert other_project_tag.valid?
  end
end
