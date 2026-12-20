module ChatNotifications
  class Notifier
    EVENT_COLORS = {
      "post_created" => 0x2563EB,
      "post_scheduled" => 0xD97706,
      "post_published" => 0x16A34A,
      "post_failed" => 0xDC2626,
      "review_ng" => 0xEA580C,
      "review_expired" => 0xEA580C,
      "test" => 0x4F46E5
    }.freeze

    class << self
      def notify(project:, event:, post: nil, actor: nil, detail: nil)
        return unless project

        project.chat_integrations.active.find_each do |integration|
          next unless integration.subscribes_to?(event)

          SendChatNotificationJob.perform_later(
            integration.id,
            event.to_s,
            post_id: post&.id,
            actor_name: format_actor(actor),
            detail: detail
          )
        end
      rescue StandardError => error
        Rails.logger.error("[ChatNotifications::Notifier] Failed to enqueue #{event}: #{error.class}: #{error.message}")
      end

      def send_test!(integration, actor: nil)
        message = build_test_message(project: integration.project, actor_name: format_actor(actor))
        ChatNotifications.client_for(integration.provider).deliver!(
          webhook_url: integration.webhook_url,
          message: message,
          provider: integration.provider
        )
        integration.record_delivery_success!(tested: true)
        true
      rescue ChatNotifications::Error => error
        integration.record_delivery_failure!(error.message, tested: true)
        raise
      end

      def build_event_message(project:, event:, post: nil, actor_name: nil, detail: nil)
        event_key = event.to_s
        title = I18n.t("chat_integrations.notifications.#{event_key}.title", project: project.name, default: "[#{project.name}] #{event_key}")
        body = build_body(event_key: event_key, post: post, detail: detail)
        fields = build_fields(project: project, post: post, actor_name: actor_name, detail: detail)

        Message.new(
          event: event_key,
          title: title,
          body: body,
          color: EVENT_COLORS.fetch(event_key, 0x374151),
          fields: fields,
          timestamp: Time.current
        )
      end

      def build_test_message(project:, actor_name: nil)
        fields = [
          { name: I18n.t("chat_integrations.notifications.fields.project"), value: project.name, inline: true }
        ]
        if actor_name.present?
          fields << { name: I18n.t("chat_integrations.notifications.fields.actor"), value: actor_name, inline: true }
        end

        Message.new(
          event: "test",
          title: I18n.t("chat_integrations.notifications.test.title", project: project.name),
          body: I18n.t("chat_integrations.notifications.test.body"),
          color: EVENT_COLORS.fetch("test"),
          fields: fields,
          timestamp: Time.current
        )
      end

      private

      def build_body(event_key:, post:, detail:)
        lines = []
        if post
          lines << "#{I18n.t('chat_integrations.notifications.fields.post_title')}: #{post.title}"
          lines << post.body.to_s.truncate(200)
        end
        lines << detail if detail.present?
        lines.presence&.join("\n\n") || I18n.t("chat_integrations.notifications.#{event_key}.body", default: "")
      end

      def build_fields(project:, post:, actor_name:, detail:)
        fields = [
          { name: I18n.t("chat_integrations.notifications.fields.project"), value: project.name, inline: true }
        ]
        if post
          fields << {
            name: I18n.t("chat_integrations.notifications.fields.status"),
            value: I18n.t("posts.statuses.#{post.status}", default: post.status.to_s),
            inline: true
          }
          if post.scheduled_at.present?
            fields << {
              name: I18n.t("chat_integrations.notifications.fields.scheduled_at"),
              value: post.scheduled_at.in_time_zone.strftime("%Y/%m/%d %H:%M JST"),
              inline: true
            }
          end
          if (post_url = post.safe_external_post_url)
            fields << {
              name: I18n.t("chat_integrations.notifications.fields.x_url"),
              value: post_url,
              inline: false
            }
          end
        end
        if actor_name.present?
          fields << {
            name: I18n.t("chat_integrations.notifications.fields.actor"),
            value: actor_name,
            inline: true
          }
        end
        if detail.present? && post.present?
          fields << {
            name: I18n.t("chat_integrations.notifications.fields.detail"),
            value: detail.to_s.truncate(300),
            inline: false
          }
        end
        fields
      end

      def format_actor(actor)
        return nil unless actor

        name = actor.name.presence
        username = actor.username.presence
        if name && username
          "#{name} (@#{username})"
        else
          name || (username ? "@#{username}" : nil)
        end
      end
    end
  end
end
