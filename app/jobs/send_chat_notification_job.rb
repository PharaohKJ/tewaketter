class SendChatNotificationJob < ApplicationJob
  queue_as :default

  retry_on ChatNotifications::RetryableDeliveryError, wait: :polynomially_longer, attempts: 3 do |job, error|
    integration = ChatIntegration.find_by(id: job.arguments.first)
    integration&.record_delivery_failure!(error.message)
  end

  def perform(chat_integration_id, event, post_id: nil, actor_name: nil, detail: nil)
    integration = ChatIntegration.includes(:project).find_by(id: chat_integration_id)
    return unless integration&.subscribes_to?(event)

    post = post_id ? integration.project.posts.find_by(id: post_id) : nil
    message = ChatNotifications::Notifier.build_event_message(
      project: integration.project,
      event: event,
      post: post,
      actor_name: actor_name,
      detail: detail
    )

    ChatNotifications.client_for(integration.provider).deliver!(
      webhook_url: integration.webhook_url,
      message: message,
      provider: integration.provider
    )
    integration.record_delivery_success!
  rescue ChatNotifications::RetryableDeliveryError
    raise
  rescue ChatNotifications::DeliveryError => error
    integration&.record_delivery_failure!(error.message)
  end
end
