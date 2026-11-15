class PublishPostJob < ApplicationJob
  queue_as :posting

  def perform(post, scheduled_at: nil)
    return unless scheduled_at

    post.reload
    return unless post.scheduled? && post.scheduled_at&.to_i == scheduled_at.to_i && post.scheduled_at <= Time.current
    return unless post.claim_for_publishing!(from: %w[scheduled])

    post.reload
    return unless post.posting?

    post.mark_published!
  end
end
