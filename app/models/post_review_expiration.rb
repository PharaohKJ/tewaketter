class PostReviewExpiration < ApplicationRecord
  belongs_to :post, inverse_of: :post_review_expirations

  validates :scheduled_at, :expired_at, presence: true
end
