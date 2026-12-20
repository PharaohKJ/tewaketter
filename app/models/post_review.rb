class PostReview < ApplicationRecord
  belongs_to :post, inverse_of: :post_reviews
  belongs_to :user

  enum :decision, { ok: 0, ng: 1 }, validate: true

  validates :user_id, uniqueness: { scope: :post_id }
  validate :post_cannot_change, on: :update

  broadcasts_refreshes_to ->(review) { [ review.post.project, :posts ] }

  before_save :lock_reviewable_post!
  before_destroy :lock_reviewable_post!

  private

  def post_cannot_change
    errors.add(:post, :invalid) if will_save_change_to_post_id?
  end

  def lock_reviewable_post!
    post.with_review_lock { }
  end
end
