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

  test "publishing_path tracks immediate vs scheduled delivery across transitions" do
    assert_nil @post.publishing_path
    assert_not @post.scheduled_publishing_path?

    assert @post.claim_for_publishing!
    @post.reload
    assert_equal "immediate", @post.publishing_path
    assert_not @post.scheduled_publishing_path?

    @post.mark_failed!(code: "invalid", message: "Bad")
    assert_equal "immediate", @post.reload.publishing_path
    assert_not @post.scheduled_publishing_path?

    @post.update!(body: "Edited after failure")
    assert_equal "draft", @post.reload.status
    assert_nil @post.publishing_path

    run_at = 1.hour.from_now.change(usec: 0)
    @post.schedule!(at: run_at, by: @author)
    assert_equal "scheduled", @post.publishing_path
    assert @post.scheduled_publishing_path?

    @post.cancel_schedule!
    assert_nil @post.reload.publishing_path
    assert_not @post.scheduled_publishing_path?

    @post.schedule!(at: run_at, by: @author)
    travel_to(run_at) { assert @post.claim_due_for_publishing!(scheduled_at: run_at) }
    assert_equal "scheduled", @post.reload.publishing_path
    assert @post.scheduled_publishing_path?

    @post.mark_published!
    assert_equal "scheduled", @post.reload.publishing_path
    assert @post.scheduled_publishing_path?

    # Manual immediate publish ahead of schedule overrides publishing_path to immediate and clears scheduled_at
    early_post = @project.posts.create!(author: @author, title: "Early", body: "Body")
    early_post.schedule!(at: 2.hours.from_now.change(usec: 0), by: @author)
    assert early_post.claim_for_publishing!
    early_post.reload
    assert_equal "immediate", early_post.publishing_path
    assert_nil early_post.scheduled_at
    assert_not early_post.scheduled_publishing_path?

    # Legacy posting record with scheduled_at but nil publishing_path falls back to scheduled
    legacy_posting = @project.posts.create!(author: @author, title: "Legacy", body: "Body", status: :posting, scheduled_at: 1.minute.ago)
    assert legacy_posting.scheduled_publishing_path?
  end
end
