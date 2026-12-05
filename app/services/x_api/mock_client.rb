require "singleton"

module XApi
  class MockClient
    include Singleton

    attr_reader :published_posts, :refreshed_tokens

    def initialize
      reset!
    end

    def reset!
      @published_posts = []
      @refreshed_tokens = []
      @next_post_errors = []
      @next_refresh_errors = []
      @sequence = 0
    end

    def enqueue_post_error(*errors)
      @next_post_errors.concat(errors)
    end

    def enqueue_refresh_error(*errors)
      @next_refresh_errors.concat(errors)
    end

    def create_post(access_token:, text:)
      error = @next_post_errors.shift
      raise error if error
      raise UnauthorizedError, "Access token is missing" if access_token.blank?

      @sequence += 1
      tweet_id = (9_000_000_000_000_000_000 + @sequence).to_s
      @published_posts << { id: tweet_id, access_token: access_token, text: text }
      TweetResult.new(id: tweet_id, text: text)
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
        scope: "tweet.read tweet.write users.read offline.access"
      )
    end
  end
end
