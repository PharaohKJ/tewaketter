class Membership < ApplicationRecord
  belongs_to :project
  belongs_to :user

  enum :role, { admin: 0, participant: 1 }, default: :participant, validate: true

  validates :user_id, uniqueness: { scope: :project_id }
  validate :keep_at_least_one_admin, on: :update
  before_destroy :prevent_removing_last_admin

  private

  def keep_at_least_one_admin
    return unless role_in_database == "admin" && will_save_change_to_role? && role != "admin"
    return if project.memberships.admin.where.not(id:).exists?

    errors.add(:role, :last_admin)
  end

  def prevent_removing_last_admin
    return unless admin? && !destroyed_by_association
    return if project.memberships.admin.where.not(id:).exists?

    errors.add(:base, :last_admin)
    throw :abort
  end
end
