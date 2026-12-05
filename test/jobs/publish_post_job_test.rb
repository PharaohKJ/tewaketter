require "test_helper"

class PublishPostJobTest < ActiveJob::TestCase
  setup do
    @author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    @social_account = SocialAccount.create!(
      external_uid: "4242",
      username: "scheduled_x",
      name: "Scheduled X",
      access_token: "scheduled-access-token",
      refresh_token: "scheduled-refresh-token",
      token_expires_at: 2.hours.from_now,
      connected_by: @author
    )
    @project = Project.create!(name: "Campaign", creator: @author, social_account: @social_account)
    @post = @project.posts.create!(author: @author, title: "Scheduled Title", body: "Scheduled message")
  end

  test "publishes a current scheduled post via XApi client when its scheduled time arrives" do
    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)

    travel_to run_at do
      PublishPostJob.perform_now(@post, scheduled_at: run_at)
    end

    @post.reload
    assert_equal "published", @post.status
    assert_not_nil @post.posted_at
    assert_not_nil @post.external_post_id
    assert_equal "https://x.com/scheduled_x/status/#{@post.external_post_id}", @post.external_post_url
    assert_equal 1, XApi::MockClient.instance.published_posts.size
    assert_equal "Scheduled message", XApi::MockClient.instance.published_posts.first[:text]
  end

  test "marks scheduled post as failed when project has no connected X account" do
    @project.update!(social_account: nil)
    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)

    travel_to run_at do
      PublishPostJob.perform_now(@post, scheduled_at: run_at)
    end

    @post.reload
    assert_equal "failed", @post.status
    assert_equal "unlinked", @post.error_code
  end

  test "retries on rate limit and marks failed after attempts are exhausted" do
    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)
    XApi::MockClient.instance.enqueue_post_error(
      XApi::RateLimitError.new("Limit 1"),
      XApi::RateLimitError.new("Limit 2"),
      XApi::RateLimitError.new("Limit 3")
    )

    travel_to run_at do
      perform_enqueued_jobs do
        PublishPostJob.perform_later(@post, scheduled_at: run_at)
      end
    end

    @post.reload
    assert_equal "failed", @post.status
    assert_equal "rate_limited", @post.error_code
  end

  test "a stale job does not publish after schedule changes or is cancelled" do
    first_time = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: first_time, by: @author)
    second_time = 2.hours.from_now
    @post.schedule!(at: second_time, by: @author)

    travel_to 3.hours.from_now do
      PublishPostJob.perform_now(@post, scheduled_at: first_time)
    end
    assert_equal "scheduled", @post.reload.status

    @post.cancel_schedule!
    travel_to 4.hours.from_now do
      PublishPostJob.perform_now(@post, scheduled_at: second_time)
    end
    assert_equal "draft", @post.reload.status
  end
end
