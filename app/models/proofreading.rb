class Proofreading < ApplicationRecord
  belongs_to :post
  belongs_to :requester, class_name: "User"

  enum :mode, { typo: 0, readable: 1, shorten: 2, engaging: 3, custom: 4 }, default: :readable, prefix: true, validate: true
  enum :status, { pending: 0, succeeded: 1, failed: 2 }, default: :pending, validate: true

  validates :source_body, presence: true
  validates :instruction, presence: true, if: :mode_custom?

  def stale? = post.body != source_body

  def apply!
    with_lock do
      raise ActiveRecord::RecordInvalid, self unless succeeded? && suggested_body.present?
      post.with_review_lock do
        post.reload
        if stale?
          errors.add(:base, :stale)
          raise ActiveRecord::RecordInvalid, self
        end

        post.update!(body: suggested_body)
        update!(applied_at: Time.current)
      end
    end
  end
end
