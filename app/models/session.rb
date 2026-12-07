class Session < ApplicationRecord
  TTL = 30.days
  REFRESH_INTERVAL = 1.day

  belongs_to :user

  scope :active, -> { where(updated_at: TTL.ago..) }

  def refresh_due?
    updated_at < REFRESH_INTERVAL.ago
  end
end
