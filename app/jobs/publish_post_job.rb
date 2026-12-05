class PublishPostJob < ApplicationJob
  queue_as :posting

  retry_on XApi::RateLimitError, wait: :polynomially_longer, attempts: 3 do |job, error|
    post = job.arguments.first
    post.mark_failed!(code: error.code, message: I18n.t("posts.publish.errors.rate_limited")) if post.is_a?(Post) && post.reload.posting?
  end

  def perform(post, scheduled_at: nil)
    return unless scheduled_at

    post.reload
    if executions == 1
      return unless post.scheduled? && post.scheduled_at&.to_i == scheduled_at.to_i && post.scheduled_at <= Time.current
      return unless post.claim_for_publishing!(from: %w[scheduled])

      post.reload
    end
    return unless post.posting?

    PostPublisher.new(post, raise_on_rate_limit: true).call
  end
end
