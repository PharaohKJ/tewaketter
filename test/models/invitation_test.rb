require "test_helper"

class InvitationTest < ActiveSupport::TestCase
  setup do
    @admin = User.create!(x_uid: "x-admin", username: "admin", name: "Admin")
    @project = Project.create!(name: "Campaign", creator: @admin)
    @invitee = User.create!(x_uid: "x-invitee", username: "invitee", name: "Invitee")
  end

  test "acceptance creates membership with invited role and consumes invitation" do
    invitation = @project.invitations.create!(inviter: @admin, role: :participant)

    invitation.accept!(@invitee)

    assert @project.member?(@invitee)
    assert_equal "participant", @project.memberships.find_by!(user: @invitee).role
    assert invitation.reload.accepted?
    assert_not invitation.pending?
  end

  test "expired invitation cannot be accepted" do
    invitation = @project.invitations.create!(inviter: @admin, expires_at: 1.minute.ago)

    assert_raises(ActiveRecord::RecordInvalid) { invitation.accept!(@invitee) }
    assert_not @project.member?(@invitee)
  end

  test "username-restricted invitation rejects another account" do
    invitation = @project.invitations.create!(inviter: @admin, invitee_username: "someone_else")

    assert_raises(ActiveRecord::RecordInvalid) { invitation.accept!(@invitee) }
    assert_not @project.member?(@invitee)
  end
end
