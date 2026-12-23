require "test_helper"

class PostTest < ActiveSupport::TestCase
  setup do
    @author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    @project = Project.create!(name: "Campaign", creator: @author)
    @post = @project.posts.create!(author: @author, title: "Draft Title", body: "A draft")
  end

  test "title is required" do
    @post.title = ""
    assert_not @post.valid?
    assert_includes @post.errors.attribute_names, :title
  end

  test "title is limited to 100 characters" do
    @post.title = "a" * 101
    assert_not @post.valid?
    assert_includes @post.errors.attribute_names, :title
  end

  test "body is limited to 280 characters" do
    @post.body = "a" * 281
    assert_not @post.valid?
    assert_includes @post.errors.attribute_names, :body
  end

  test "assignee must be a project member" do
    outsider = User.create!(x_uid: "x-outsider", username: "outsider", name: "Outsider")
    @post.assignee = outsider

    assert_not @post.valid?
  end

  test "only one caller can claim a post for publishing" do
    assert @post.claim_for_publishing!
    assert_not @post.claim_for_publishing!
    assert_equal "posting", @post.reload.status
  end

  test "scheduled posts require a future time" do
    @post.status = :scheduled
    @post.scheduled_at = 1.minute.ago

    assert_not @post.valid?
    assert_includes @post.errors.attribute_names, :scheduled_at
  end

  test "editing a failed post resets it to a draft" do
    @post.update!(status: :failed, error_code: "invalid", error_message: "retry")

    @post.update!(body: "Corrected draft")

    assert_equal "draft", @post.status
    assert_nil @post.error_code
    assert_nil @post.error_message
  end

  test "transitioning a failed post to draft or scheduled clears stale error details only after valid save" do
    @post.update!(status: :failed, publishing_path: :immediate, error_code: "rate_limited", error_message: "Rate limit exceeded")

    assert_not @post.update(status: :draft, title: "")
    assert_equal "rate_limited", @post.reload.error_code
    assert_equal "Rate limit exceeded", @post.error_message

    @post.update!(status: :draft, body: "Recovered draft")
    assert_equal "draft", @post.reload.status
    assert_nil @post.error_code
    assert_nil @post.error_message
  end

  test "tag_list parses comma and space separated names and manages tags" do
    @post.tag_list = "news, #release  feature, news"
    @post.save!

    assert_equal 3, @post.tags.count
    assert_equal %w[news release feature].sort, @post.tags.pluck(:name).sort
    assert_equal 3, @project.tags.count

    @post.tag_list = "announcement"
    @post.save!

    assert_equal [ "announcement" ], @post.reload.tags.pluck(:name)
  end

  test "editing title or body clears reviews only after a successful update" do
    @post.post_reviews.create!(user: @author, decision: :ng)
    assert_not @post.update(title: "")
    assert_equal 1, @post.post_reviews.count

    @post.reload.update!(title: "Changed")
    assert_empty @post.post_reviews.reload

    @post.post_reviews.create!(user: @author, decision: :ok)
    @post.update!(body: "Changed body")
    assert_empty @post.post_reviews.reload
  end

  test "other edits keep reviews and expiration history" do
    @post.post_reviews.create!(user: @author, decision: :ok)
    @post.post_review_expirations.create!(scheduled_at: 1.day.ago, expired_at: Time.current)
    @post.update!(assignee: @author)
    assert_equal 1, @post.post_reviews.count

    @post.update!(body: "New body")
    assert_equal 1, @post.post_review_expirations.count
  end

  test "clear_reviews! clears reviews and keeps expiration history" do
    @post.post_reviews.create!(user: @author, decision: :ok)
    @post.post_review_expirations.create!(scheduled_at: 1.day.ago, expired_at: Time.current)
    @post.clear_reviews!
    assert_empty @post.post_reviews.reload
    assert_equal 1, @post.post_review_expirations.count
  end

  test "reviews are unique per user and reject invalid decisions" do
    @post.post_reviews.create!(user: @author, decision: :ok)
    duplicate = @post.post_reviews.new(user: @author, decision: :ng)
    assert_not duplicate.valid?
    invalid = @post.post_reviews.new(user: @author, decision: :invalid)
    assert_not invalid.valid?
  end

  test "reviews cannot be added or changed after publishing is claimed" do
    review = @post.post_reviews.create!(user: @author, decision: :ok)
    assert @post.claim_for_publishing!
    assert_raises(ActiveRecord::RecordInvalid) { review.update!(decision: :ng) }
    other_user = User.create!(x_uid: "x-other", username: "other", name: "Other")
    assert_raises(ActiveRecord::RecordInvalid) { @post.post_reviews.create!(user: other_user, decision: :ng) }
  end

  test "review lock rolls back attachment changes and review clearing together" do
    @post.post_reviews.create!(user: @author, decision: :ok)
    assert_raises(RuntimeError) do
      @post.with_review_lock do
        @post.clear_reviews!
        @post.update!(assignee: @author)
        raise "rollback"
      end
    end

    assert_nil @post.reload.assignee
    assert_equal 1, @post.post_reviews.count
  end

  test "stale post cannot clear reviews after publishing is claimed" do
    @post.post_reviews.create!(user: @author, decision: :ng)
    assert @post.claim_for_publishing!

    assert_raises(ActiveRecord::RecordInvalid) { @post.clear_reviews! }
    assert_equal 1, @post.post_reviews.count
  end

  test "stale content edits cannot overwrite a publishing claim" do
    stale_post = Post.find(@post.id)
    assert @post.claim_for_publishing!

    assert_raises(ActiveRecord::StaleObjectError) { stale_post.update!(body: "Changed") }
    assert_equal "A draft", @post.reload.body
  end

  test "publishing_path and delivery_flow track immediate, scheduled, and review_scheduled flows across transitions" do
    assert_nil @post.publishing_path
    assert_equal :immediate, @post.resolved_publishing_path
    assert_equal :immediate, @post.delivery_flow

    assert @post.claim_for_publishing!
    @post.reload
    assert_equal "immediate", @post.publishing_path
    assert_equal :immediate, @post.resolved_publishing_path
    assert_equal :immediate, @post.delivery_flow

    @post.mark_failed!(code: "invalid", message: "Bad")
    assert_equal "immediate", @post.reload.publishing_path
    assert_equal :immediate, @post.resolved_publishing_path
    assert_equal :immediate, @post.delivery_flow

    @post.update!(body: "Edited after failure")
    assert_equal "draft", @post.reload.status
    assert_nil @post.publishing_path
    assert_equal :immediate, @post.delivery_flow

    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)
    assert_equal "scheduled", @post.publishing_path
    assert_equal :scheduled, @post.resolved_publishing_path
    assert_equal :scheduled, @post.delivery_flow

    @post.cancel_schedule!
    assert_nil @post.reload.publishing_path
    assert_equal :immediate, @post.delivery_flow

    @post.schedule!(at: run_at, by: @author)
    travel_to(run_at) { assert @post.claim_due_for_publishing!(scheduled_at: run_at) }
    assert_equal "scheduled", @post.reload.publishing_path
    assert_equal :scheduled, @post.resolved_publishing_path
    assert_equal :scheduled, @post.delivery_flow

    @post.mark_published!
    assert_equal "scheduled", @post.reload.publishing_path
    assert_equal :scheduled, @post.resolved_publishing_path
    assert_equal :scheduled, @post.delivery_flow

    # Review-gated scheduled post uses :review_scheduled flow and retains it through publish/expire
    review_post = @project.posts.create!(author: @author, title: "Review Scheduled", body: "Body", requires_review: true)
    assert_equal :immediate, review_post.delivery_flow # Still draft until scheduled
    review_post.schedule!(at: 2.hours.from_now.change(usec: 0), by: @author)
    assert_equal :review_scheduled, review_post.delivery_flow

    # Manual immediate publish ahead of schedule overrides publishing_path to immediate and uses :immediate flow
    early_post = @project.posts.create!(author: @author, title: "Early", body: "Body", requires_review: true)
    early_post.schedule!(at: 2.hours.from_now.change(usec: 0), by: @author)
    assert early_post.claim_for_publishing!
    early_post.reload
    assert_equal "immediate", early_post.publishing_path
    assert_nil early_post.scheduled_at
    assert_equal :immediate, early_post.resolved_publishing_path
    assert_equal :immediate, early_post.delivery_flow

    # Non-draft records always normalize and persist a concrete publishing_path (no :unknown legacy state)
    direct_published = @project.posts.create!(author: @author, title: "Direct Pub", body: "Body", status: :published, posted_at: 1.day.ago)
    assert_equal "immediate", direct_published.publishing_path
    assert_equal :immediate, direct_published.delivery_flow

    direct_review_published = @project.posts.create!(author: @author, title: "Direct Review Pub", body: "Body", status: :published, requires_review: true, posted_at: 1.day.ago)
    assert_equal "scheduled", direct_review_published.publishing_path
    assert_equal :review_scheduled, direct_review_published.delivery_flow

    direct_expired = @project.posts.create!(author: @author, title: "Direct Exp", body: "Body", status: :expired)
    assert_equal "scheduled", direct_expired.publishing_path
    assert_equal :review_scheduled, direct_expired.delivery_flow

    # persisted_only: true preserves database flow when unsaved edits fail validation
    scheduled_failed = @project.posts.create!(author: @author, title: "Failed Sched", body: "Body", status: :failed, publishing_path: :scheduled, requires_review: true, error_message: "Err")
    scheduled_failed.assign_attributes(status: :draft, publishing_path: nil, requires_review: false)
    assert_equal :immediate, scheduled_failed.delivery_flow
    assert_equal :review_scheduled, scheduled_failed.delivery_flow(persisted_only: true)
  end

  test "review_gate_state and review_publishable? reflect project review policy with loaded and unloaded reviews" do
    reviewer = User.create!(x_uid: "x-rev-gate", username: "rev_gate", name: "Rev Gate")
    @project.memberships.create!(user: reviewer, role: :participant)

    # Default :no_ng policy
    assert_equal :no_ng, @post.review_policy.mode
    assert_equal :ready, @post.review_gate_state
    assert @post.review_publishable?(query: true)

    @post.post_reviews.create!(user: @author, decision: :ok)
    assert_equal :ready, @post.reload.review_gate_state
    assert @post.review_publishable?(query: true)

    @post.post_reviews.create!(user: reviewer, decision: :ng)
    loaded_post = Post.includes(:post_reviews).find(@post.id)
    assert loaded_post.post_reviews.loaded?
    assert_equal :blocked_ng, loaded_post.review_gate_state
    assert_not loaded_post.review_publishable?
    assert_not loaded_post.review_publishable?(query: true)
  end
end
