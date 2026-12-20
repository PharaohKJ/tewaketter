require "test_helper"

class PostStatusDisplayTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(x_uid: "mock:status_user", username: "status_user", name: "Status User")
    @project = Project.create!(name: "Status Project", creator: @user)
    post session_path, params: { username: "status_user" }
  end

  test "post list displays shared localized status badges for every status in ja and en" do
    posts = {
      draft: @project.posts.create!(author: @user, title: "Draft Post", body: "Draft body", status: :draft),
      scheduled: @project.posts.create!(author: @user, title: "Scheduled Post", body: "Scheduled body", status: :scheduled, scheduled_at: 2.hours.from_now),
      posting: @project.posts.create!(author: @user, title: "Posting Post", body: "Posting body", status: :posting),
      published: @project.posts.create!(author: @user, title: "Published Post", body: "Published body", status: :published, posted_at: 1.hour.ago),
      failed: @project.posts.create!(author: @user, title: "Failed Post", body: "Failed body", status: :failed, error_message: "Error"),
      expired: @project.posts.create!(author: @user, title: "Expired Post", body: "Expired body", status: :expired)
    }

    expected_ja = {
      draft: "下書き",
      scheduled: "予約中",
      posting: "投稿中",
      published: "投稿済み",
      failed: "投稿失敗",
      expired: "時間切れ"
    }

    get project_path(@project, locale: :ja)
    assert_response :success
    expected_ja.each do |status, label|
      post_record = posts.fetch(status)
      assert_select "##{dom_id(post_record)} [data-post-status='#{status}']", text: label
      assert_select "a[href='#{project_path(@project, status: status)}']", text: label
    end

    expected_en = {
      draft: "Draft",
      scheduled: "Scheduled",
      posting: "Publishing",
      published: "Published",
      failed: "Failed",
      expired: "Expired"
    }

    get project_path(@project, locale: :en)
    assert_response :success
    expected_en.each do |status, label|
      post_record = posts.fetch(status)
      assert_select "##{dom_id(post_record)} [data-post-status='#{status}']", text: label
    end
  end
end
