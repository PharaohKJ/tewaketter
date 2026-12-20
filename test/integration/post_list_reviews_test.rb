require "test_helper"

class PostListReviewsTest < ActionDispatch::IntegrationTest
  setup do
    @alice = User.create!(x_uid: "mock:alice_rev", username: "alice_rev", name: "Alice")
    @bob = User.create!(x_uid: "mock:bob_rev", username: "bob_rev", name: "Bob")
    @carol = User.create!(x_uid: "mock:carol_rev", username: "carol_rev", name: "Carol")
    @project = Project.create!(name: "Review Board", creator: @alice)
    @project.memberships.create!(user: @bob, role: :participant)
    @project.memberships.create!(user: @carol, role: :participant)
  end

  test "list displays first NG reviewer, current user review, and updates review from list preserving filters" do
    draft = @project.posts.create!(
      author: @alice,
      title: "Campaign Post",
      body: "Body text",
      tag_list: "launch",
      status: :scheduled,
      scheduled_at: 1.day.from_now,
      requires_review: true
    )

    post session_path, params: { username: "alice_rev" }
    get project_path(@project, locale: :ja)
    assert_response :success
    assert_select "##{dom_id(draft)}" do
      assert_select "[data-no-ng]", text: "NGなし"
      assert_select "[data-my-review='none']", text: "自分: 未レビュー"
      assert_select "[data-list-review-actions] button", text: "OK"
      assert_select "[data-list-review-actions] button", text: "NG"
    end

    # Alice marks NG from the filtered list screen -> redirects back to filtered project list
    post project_post_review_path(@project, draft, locale: :ja), params: {
      decision: "ng",
      from: "project",
      tag: "launch",
      status: "scheduled"
    }
    assert_redirected_to project_path(@project, tag: "launch", status: "scheduled")
    follow_redirect!
    assert_select "##{dom_id(draft)}" do
      assert_select "[data-first-ng-reviewer]", text: "NG: Alice"
      assert_select "[data-my-review='ng']", text: "自分: NG"
    end

    # Bob logs in later and also marks NG -> first NG reviewer remains Alice, while Bob sees his own NG
    travel_to 5.minutes.from_now do
      post session_path, params: { username: "bob_rev" }
      get project_path(@project, locale: :ja)
      assert_select "##{dom_id(draft)}" do
        assert_select "[data-first-ng-reviewer]", text: "NG: Alice"
        assert_select "[data-my-review='none']", text: "自分: 未レビュー"
      end

      post project_post_review_path(@project, draft, locale: :ja), params: { decision: "ng", from: "project" }
      assert_redirected_to project_path(@project)
      follow_redirect!
      assert_select "##{dom_id(draft)}" do
        assert_select "[data-first-ng-reviewer]", text: "NG: Alice"
        assert_select "[data-my-review='ng']", text: "自分: NG"
      end
    end

    # Alice switches from NG to OK -> first NG reviewer updates to Bob, and Alice sees her own OK
    travel_to 10.minutes.from_now do
      post session_path, params: { username: "alice_rev" }
      post project_post_review_path(@project, draft, locale: :ja), params: { decision: "ok", from: "project" }
      assert_redirected_to project_path(@project)
      follow_redirect!
      assert_select "##{dom_id(draft)}" do
        assert_select "[data-first-ng-reviewer]", text: "NG: Bob"
        assert_select "[data-my-review='ok']", text: "自分: OK"
      end

      # English locale displays localized review indicators
      get project_path(@project, locale: :en)
      assert_select "##{dom_id(draft)}" do
        assert_select "[data-first-ng-reviewer]", text: "NG: Bob"
        assert_select "[data-my-review='ok']", text: "My review: OK"
      end
    end
  end

  test "published and posting posts do not render list review buttons and reject review updates" do
    published = @project.posts.create!(author: @alice, title: "Live", body: "Published body", status: :published, posted_at: 1.hour.ago)
    posting = @project.posts.create!(author: @alice, title: "Sending", body: "Posting body", status: :posting)

    post session_path, params: { username: "alice_rev" }
    get project_path(@project, locale: :ja)
    assert_response :success
    assert_select "##{dom_id(published)} [data-list-review-actions]", count: 0
    assert_select "##{dom_id(posting)} [data-list-review-actions]", count: 0

    post project_post_review_path(@project, published, locale: :ja), params: { decision: "ng", from: "project" }
    assert_redirected_to project_path(@project)
    assert_empty published.post_reviews.reload
  end

  test "review submitted from detail page still redirects to detail page" do
    draft = @project.posts.create!(author: @alice, title: "Detail Review", body: "Body")
    post session_path, params: { username: "alice_rev" }

    post project_post_review_path(@project, draft, locale: :ja), params: { decision: "ok" }
    assert_redirected_to project_post_path(@project, draft)
    assert_equal "ok", draft.post_reviews.find_by!(user: @alice).decision
  end
end
