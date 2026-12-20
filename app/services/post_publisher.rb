class PostPublisher
  def initialize(post, client: XApi.client, raise_on_rate_limit: false)
    @post = post
    @client = client
    @raise_on_rate_limit = raise_on_rate_limit
  end

  def call
    social_account = @post.project.social_account
    if social_account.nil?
      message = I18n.t("posts.publish.errors.unlinked")
      @post.mark_failed!(code: "unlinked", message: message)
      notify_failure(message)
      return false
    end

    result = publish_with_token_refresh(social_account)
    @post.mark_published!(
      at: Time.current,
      external_post_id: result.id,
      external_post_url: social_account.status_url(result.id)
    )
    ChatNotifications::Notifier.notify(project: @post.project, event: "post_published", post: @post, actor: @post.publisher)
    true
  rescue XApi::RateLimitError => error
    raise if @raise_on_rate_limit

    message = format_error_message(error)
    @post.mark_failed!(code: error.code, message: message)
    notify_failure(message)
    false
  rescue XApi::Error => error
    message = format_error_message(error)
    @post.mark_failed!(code: error.code, message: message)
    notify_failure(message)
    false
  rescue ActiveStorage::FileNotFoundError
    message = I18n.t("posts.images.missing")
    @post.mark_failed!(code: "invalid", message: message)
    notify_failure(message)
    false
  end

  private

  def notify_failure(detail)
    ChatNotifications::Notifier.notify(project: @post.project, event: "post_failed", post: @post, actor: @post.publisher, detail: detail)
  end

  def publish_with_token_refresh(social_account)
    access_token = social_account.fresh_access_token!(client: @client)
    publish_with_token(access_token)
  rescue XApi::UnauthorizedError
    refreshed_token = social_account.fresh_access_token!(
      force_refresh: true,
      failed_access_token: access_token,
      client: @client
    )
    publish_with_token(refreshed_token)
  end

  def publish_with_token(access_token)
    media_ids = @post.images.map do |image|
      @client.upload_image(access_token: access_token, media: image.download)
    end
    @client.create_post(access_token: access_token, text: @post.body, media_ids: media_ids)
  end

  def format_error_message(error)
    case error.code
    when "unauthorized"
      I18n.t("posts.publish.errors.unauthorized")
    when "duplicate"
      I18n.t("posts.publish.errors.duplicate")
    when "forbidden"
      I18n.t("posts.publish.errors.forbidden", detail: error.message)
    when "invalid"
      I18n.t("posts.publish.errors.invalid", detail: error.message)
    when "rate_limited"
      I18n.t("posts.publish.errors.rate_limited")
    else
      I18n.t("posts.publish.errors.unknown", detail: error.message)
    end
  end
end
