require "test_helper"

class PublishPostJobTest < ActiveJob::TestCase
  setup do
    @author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    @project = Project.create!(name: "Campaign", creator: @author)
    @post = @project.posts.create!(author: @author, title: "Scheduled Title", body: "Scheduled message")
  end

  test "publishes a current scheduled post when its scheduled time arrives" do
    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)

    travel_to run_at do
      PublishPostJob.perform_now(@post, scheduled_at: run_at)
    end

    assert_equal "published", @post.reload.status
    assert_not_nil @post.posted_at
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
