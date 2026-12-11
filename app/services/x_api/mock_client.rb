require "singleton"

module XApi
  class MockClient
    include Singleton
    include ImageArguments

    attr_reader :published_posts, :refreshed_tokens, :uploaded_images

    def initialize
      reset!
    end

    def reset!
      @published_posts = []
      @refreshed_tokens = []
      @uploaded_images = []
      @next_post_errors = []
      @next_refresh_errors = []
      @next_upload_errors = []
      @sequence = 0
    end

    def enqueue_post_error(*errors)
      @next_post_errors.concat(errors)
    end

    def enqueue_refresh_error(*errors)
      @next_refresh_errors.concat(errors)
    end

    def enqueue_upload_error(*errors)
      @next_upload_errors.concat(errors)
    end

    def create_post(access_token:, text:, media_ids: nil)
      error = @next_post_errors.shift
      raise error if error
      raise UnauthorizedError, "Access token is missing" if access_token.blank?
      validate_media_ids!(media_ids)

      @sequence += 1
      tweet_id = (9_000_000_000_000_000_000 + @sequence).to_s
      post = { id: tweet_id, access_token: access_token, text: text }
      post[:media_ids] = media_ids.dup if media_ids.present?
      @published_posts << post
      TweetResult.new(id: tweet_id, text: text)
    end

    def upload_image(access_token:, media:)
      error = @next_upload_errors.shift
      raise error if error
      raise UnauthorizedError, "Access token is missing" if access_token.blank?
      validate_image!(media)

      @sequence += 1
      media_id = (8_000_000_000_000_000_000 + @sequence).to_s
      @uploaded_images << { id: media_id, access_token: access_token, media: media.dup }
      media_id
    end

    def refresh_access_token(refresh_token:)
      error = @next_refresh_errors.shift
      raise error if error
      raise UnauthorizedError, "Refresh token is missing" if refresh_token.blank?

      @sequence += 1
      @refreshed_tokens << refresh_token
      TokenResult.new(
        access_token: "mock-refreshed-access-token-#{@sequence}",
        refresh_token: "mock-refreshed-refresh-token-#{@sequence}",
        expires_in: 7200,
        scope: "tweet.read tweet.write users.read offline.access media.write"
      )
    end
  end
end
