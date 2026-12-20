class PublishPostJob < ApplicationJob
  queue_as :posting

  retry_on XApi::RateLimitError, wait: :polynomially_longer, attempts: 3 do |job, error|
    post = job.arguments.first
    if post.is_a?(Post) && post.reload.posting?
      message = I18n.t("posts.publish.errors.rate_limited")
      post.mark_failed!(code: error.code, message: message)
      ChatNotifications::Notifier.notify(project: post.project, event: "post_failed", post: post, actor: post.publisher, detail: message)
    end
  end

  def perform(post, scheduled_at: nil)
    return unless scheduled_at

    post.reload
    if executions == 1
      return unless post.claim_due_for_publishing!(scheduled_at: scheduled_at)

      post.reload
    end
    return unless post.posting?

    PostPublisher.new(post, raise_on_rate_limit: true).call
  end
end
