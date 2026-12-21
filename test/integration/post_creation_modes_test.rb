require "test_helper"

class PostCreationModesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = User.create!(x_uid: "mock:modes", username: "modes", name: "Modes")
    @project = Project.create!(name: "Modes", creator: @user)
    post session_path, params: { username: "modes" }
  end

  test "creates a scheduled post with or without review" do
    %w[scheduled review_scheduled].each do |mode|
      assert_enqueued_with(job: PublishPostJob) do
        post project_posts_path(@project), params: { post: { title: "Title", body: "Body", creation_mode: mode, scheduled_at: 1.hour.from_now.iso8601 } }
      end
      assert_response :redirect
      record = @project.posts.last
      assert record.scheduled?
      assert_equal(mode == "review_scheduled", record.requires_review?)
    end
  end

  test "does not create a scheduled post with a missing or past time" do
    [ "", 1.hour.ago.iso8601 ].each do |time|
      assert_no_difference("Post.count") do
        post project_posts_path(@project), params: { post: { title: "Title", body: "Body", creation_mode: "review_scheduled", scheduled_at: time } }
      end
      assert_response :unprocessable_entity
    end
  end

  test "members can change their review and outsiders cannot review" do
    record = @project.posts.create!(author: @user, title: "Title", body: "Body")
    post project_post_review_path(@project, record), params: { decision: "ng" }
    assert_equal "ng", record.post_reviews.find_by!(user: @user).decision
    post project_post_review_path(@project, record), params: { decision: "ok" }
    assert_equal "ok", record.post_reviews.find_by!(user: @user).decision
    assert_equal 1, record.post_reviews.count

    post session_path, params: { username: "outsider" }
    post project_post_review_path(@project, record), params: { decision: "ng" }
    assert_redirected_to projects_path
    assert_equal 1, record.post_reviews.count
  end

  test "editing content clears reviews but failed validation does not" do
    record = @project.posts.create!(author: @user, title: "Title", body: "Body")
    post project_post_review_path(@project, record), params: { decision: "ng" }
    patch project_post_path(@project, record), params: { post: { title: "", body: "Changed" } }
    assert_response :unprocessable_entity
    assert_equal 1, record.post_reviews.count

    patch project_post_path(@project, record), params: { post: { title: "Title", body: "Changed", creation_mode: "draft" } }
    assert_response :redirect
    assert_equal 0, record.post_reviews.count
  end

  test "an expired post can be edited while its expiration remains visible" do
    record = @project.posts.create!(author: @user, title: "Title", body: "Body", requires_review: true)
    record.post_reviews.create!(user: @user, decision: :ng)
    run_at = 1.hour.from_now.change(usec: 0)
    record.schedule!(at: run_at, by: @user)
    travel_to(run_at) { PublishPostJob.perform_now(record, scheduled_at: run_at) }
    assert record.reload.expired?

    patch project_post_path(@project, record), params: { post: { title: "Edited", body: "Body", creation_mode: "draft" } }
    assert_response :redirect
    assert record.reload.draft?
    assert_empty record.post_reviews
    assert_equal 1, record.post_review_expirations.count
    get project_post_path(@project, record)
    assert_select "h2", text: "レビュー時間切れ履歴"
    assert_select "li", text: /時間切れ：/
  end

  test "creates a scheduled post with or without review via checkbox parameter" do
    [
      [ "0", false ],
      [ "1", true ]
    ].each do |requires_review, expected|
      assert_enqueued_with(job: PublishPostJob) do
        post project_posts_path(@project), params: {
          post: {
            title: "Title",
            body: "Body",
            creation_mode: "scheduled",
            requires_review: requires_review,
            scheduled_at: 1.hour.from_now.iso8601
          }
        }
      end
      assert_response :redirect
      record = @project.posts.order(:id).last
      assert record.scheduled?
      assert_equal expected, record.requires_review?
    end
  end

  test "saving as draft ignores scheduled_at and requires_review parameters" do
    post project_posts_path(@project), params: {
      post: {
        title: "Draft Title",
        body: "Draft Body",
        creation_mode: "draft",
        requires_review: "1",
        scheduled_at: 1.hour.from_now.iso8601
      }
    }
    assert_response :redirect
    record = @project.posts.order(:id).last
    assert record.draft?
    assert_nil record.scheduled_at
    assert_not record.requires_review?
  end

  test "updates requires_review flag on a scheduled post and preserves form state on validation error" do
    run_at = 2.hours.from_now.change(sec: 0)
    record = @project.posts.create!(author: @user, title: "Title", body: "Body", status: :scheduled, scheduled_at: run_at, requires_review: true, publisher: @user)

    get project_post_path(@project, record, locale: :ja)
    assert_response :success
    assert_select "fieldset[data-delivery-mode='scheduled']" do
      assert_select "button[data-preset='no_schedule'][aria-pressed='false']", text: "予約せず保存"
      assert_select "input[type='datetime-local'][name='post[scheduled_at]']:not([disabled])"
      assert_select "input[type='checkbox'][name='post[requires_review]'][checked]:not([disabled])"
    end

    patch project_post_path(@project, record, locale: :ja), params: {
      post: {
        title: "Title",
        body: "Body",
        creation_mode: "scheduled",
        requires_review: "0",
        scheduled_at: 3.hours.from_now.change(sec: 0).strftime("%Y-%m-%dT%H:%M")
      }
    }
    assert_response :redirect
    assert record.reload.scheduled?
    assert_not record.requires_review?

    patch project_post_path(@project, record, locale: :ja), params: {
      post: {
        title: "Title",
        body: "Body",
        creation_mode: "scheduled",
        requires_review: "1",
        scheduled_at: 1.hour.ago.strftime("%Y-%m-%dT%H:%M")
      }
    }
    assert_response :unprocessable_entity
    assert_select "fieldset[data-delivery-mode='scheduled']" do
      assert_select "input[type='hidden'][name='post[creation_mode]'][value='scheduled']"
      assert_select "input[type='datetime-local'][name='post[scheduled_at]']:not([disabled])"
      assert_select "input[type='checkbox'][name='post[requires_review]'][checked]:not([disabled])"
    end
  end

  test "renders localized delivery controls on new post form in Japanese and English" do
    get project_path(@project, locale: :ja)
    assert_response :success
    assert_select "[data-draft-composer] fieldset[data-delivery-mode='draft']" do
      assert_select "button[data-preset='no_schedule'][aria-pressed='true']", text: "予約せず保存"
      assert_select "input[type='datetime-local'][disabled]"
      assert_select "input[type='checkbox'][name='post[requires_review]'][disabled]"
      assert_select "label", text: /時間がきたとき、レビューOKなら投稿/
    end

    get project_path(@project, locale: :en)
    assert_response :success
    assert_select "[data-draft-composer] fieldset[data-delivery-mode='draft']" do
      assert_select "button[data-preset='no_schedule'][aria-pressed='true']", text: "Save without scheduling"
      assert_select "input[type='datetime-local'][disabled]"
      assert_select "input[type='checkbox'][name='post[requires_review]'][disabled]"
      assert_select "label", text: /Publish at the specified time if reviews are OK/
    end
  end

  test "cannot reschedule an expired post at its old time" do
    record = @project.posts.create!(author: @user, title: "Title", body: "Body", requires_review: true)
    record.post_reviews.create!(user: @user, decision: :ng)
    run_at = 1.hour.from_now.change(usec: 0)
    record.schedule!(at: run_at, by: @user)
    travel_to(run_at) do
      PublishPostJob.perform_now(record, scheduled_at: run_at)
      patch project_post_path(@project, record), params: { post: { title: "Title", body: "Body", creation_mode: "review_scheduled", scheduled_at: run_at.iso8601 } }
    end
    assert_response :unprocessable_entity
    assert record.reload.expired?
  end
end
