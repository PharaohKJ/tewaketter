class Invitation < ApplicationRecord
  belongs_to :project
  belongs_to :inviter, class_name: "User"
  belongs_to :accepted_by, class_name: "User", optional: true

  has_secure_token :token
  enum :role, { admin: 0, participant: 1 }, default: :participant, validate: true

  normalizes :invitee_username, with: ->(username) { username.to_s.strip.delete_prefix("@").downcase.presence }

  validates :expires_at, presence: true
  validates :invitee_username, length: { maximum: 15 }, allow_nil: true

  before_validation :set_default_expiration, on: :create

  scope :pending, -> { where(accepted_at: nil, revoked_at: nil).where("expires_at > ?", Time.current) }

  def accepted? = accepted_at.present?
  def revoked? = revoked_at.present?
  def expired? = expires_at <= Time.current
  def pending? = !accepted? && !revoked? && !expired?

  def accept!(user)
    with_lock do
      raise ActiveRecord::RecordInvalid, self unless pending?
      if invitee_username.present? && invitee_username != user.username
        errors.add(:base, "This invitation is for another X account")
        raise ActiveRecord::RecordInvalid, self
      end

      project.memberships.find_or_create_by!(user:) { |membership| membership.role = role }
      update!(accepted_at: Time.current, accepted_by: user)
    end
  end

  def revoke!
    update!(revoked_at: Time.current) if pending?
  end

  private

  def set_default_expiration
    self.expires_at ||= 7.days.from_now
  end
end
