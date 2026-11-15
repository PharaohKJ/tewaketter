require "test_helper"

class DispatchDuePostsJobTest < ActiveJob::TestCase
  include ActiveJob::TestHelper

  test "enqueues jobs only for scheduled posts whose time has passed" do
    author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    project = Project.create!(name: "Campaign", creator: author)
    due_post = project.posts.create!(author:, title: "Due Post", body: "Due")
    future_post = project.posts.create!(author:, title: "Future Post", body: "Later")
    now = Time.zone.parse("2026-11-14 12:00:00")
    travel_to now do
      due_post.schedule!(at: 1.minute.from_now, by: author)
      future_post.schedule!(at: 10.minutes.from_now, by: author)
    end
    travel_to now + 2.minutes do
      assert_enqueued_with(job: PublishPostJob) do
        DispatchDuePostsJob.perform_now
      end
    end
  end
end
