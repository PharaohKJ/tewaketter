require "test_helper"

class ReviewPublishingConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    uid = SecureRandom.hex(8)
    @author = User.create!(x_uid: "review-race-#{uid}", username: "review-race-#{uid}", name: "Reviewer")
    @project = Project.create!(name: "Review race", creator: @author)
    @post = @project.posts.create!(author: @author, title: "Scheduled", body: "Body", requires_review: true)
  end

  teardown do
    @project&.destroy!
    @author&.reload&.destroy!
  end

  test "publishing sees a review committed under the review lock" do
    scheduled_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: scheduled_at, by: @author)
    ready = Queue.new
    worker = nil

    travel_to scheduled_at do
      @post.with_review_lock do
        @post.post_reviews.create!(user: @author, decision: :ng)
        worker = Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            post = Post.find(@post.id)
            ready << true
            post.claim_due_for_publishing!(scheduled_at: scheduled_at)
          end
        end
        ready.pop
      end
      assert_equal false, worker.value
    end

    assert @post.reload.expired?
    assert_equal 1, @post.post_review_expirations.count
  ensure
    worker&.join
  end
end
