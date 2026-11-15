class DispatchDuePostsJob < ApplicationJob
  queue_as :posting

  def perform
    Post.scheduled.where("scheduled_at <= ?", Time.current).find_each do |post|
      PublishPostJob.perform_later(post, scheduled_at: post.scheduled_at)
    end
  end
end
