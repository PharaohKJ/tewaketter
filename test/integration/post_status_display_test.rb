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
      assert_select "##{dom_id(post_record)} [data-post-status='#{status}']", text: label do
        assert_select "svg[aria-hidden='true'][data-status-icon]", count: 1
      end
      assert_select "##{dom_id(post_record)} [data-post-status-tracker='#{status}'][data-tracker-compact='true']" do
        assert_select "li[data-tracker-step]", count: 4
        assert_select "li[data-tracker-step='#{status}'][aria-current='step']", count: 1 do
          assert_select "[data-tracker-label]", text: label
          assert_select "svg[aria-hidden='true'][data-status-icon]", count: 1
        end
      end
      assert_select "a[href='#{project_path(@project, status: status)}']", text: label do
        assert_select "svg[aria-hidden='true'][data-status-icon]", count: 1
      end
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
      assert_select "##{dom_id(post_record)} [data-post-status-tracker='#{status}'][data-tracker-compact='true']" do
        assert_select "li[data-tracker-step='#{status}'][aria-current='step'] [data-tracker-label]", text: label
      end
    end
  end

  test "post detail displays shared status badge and label for every status in ja and en" do
    posts = {
      draft: @project.posts.create!(author: @user, title: "Draft Detail", body: "Body", status: :draft),
      scheduled: @project.posts.create!(author: @user, title: "Scheduled Detail", body: "Body", status: :scheduled, scheduled_at: 2.hours.from_now),
      posting: @project.posts.create!(author: @user, title: "Posting Detail", body: "Body", status: :posting),
      published: @project.posts.create!(author: @user, title: "Published Detail", body: "Body", status: :published, posted_at: 1.hour.ago),
      failed: @project.posts.create!(author: @user, title: "Failed Detail", body: "Body", status: :failed, error_message: "API error"),
      expired: @project.posts.create!(author: @user, title: "Expired Detail", body: "Body", status: :expired)
    }

    expected_states = {
      draft: %w[current upcoming upcoming upcoming],
      scheduled: %w[completed current upcoming upcoming],
      posting: %w[completed unknown current upcoming],
      published: %w[completed unknown completed current],
      failed: %w[completed unknown error upcoming],
      expired: %w[completed warning upcoming upcoming]
    }

    {
      ja: { draft: "下書き", scheduled: "予約中", posting: "投稿中", published: "投稿済み", failed: "投稿失敗", expired: "時間切れ" },
      en: { draft: "Draft", scheduled: "Scheduled", posting: "Publishing", published: "Published", failed: "Failed", expired: "Expired" }
    }.each do |locale, labels|
      labels.each do |status, label|
        post_record = posts.fetch(status)
        get project_post_path(@project, post_record, locale: locale)
        assert_response :success
        assert_select "span[data-post-status='#{status}']", text: label do
          assert_select "svg[aria-hidden='true'][data-status-icon]", count: 1
        end
        assert_select "[data-post-status-tracker='#{status}'][data-tracker-compact='false']" do
          assert_select "li[data-tracker-step]", count: 4
          assert_select "li[data-tracker-step='#{status}'][aria-current='step']", count: 1 do
            assert_select "[data-tracker-label]", text: label
            assert_select "svg[aria-hidden='true'][data-status-icon]", count: 1
          end
          rendered_states = css_select("li[data-tracker-step]").map { |node| node["data-tracker-state"] }
          assert_equal expected_states.fetch(status), rendered_states
          css_select("li[data-tracker-state='upcoming'] [data-tracker-label]").each do |label_node|
            assert_includes label_node["class"], "text-gray-600"
            assert_not_includes label_node["class"], "text-gray-400"
          end
        end
        expected_status_text = locale == :ja ? /状態: #{Regexp.escape(label)}/ : /Status: #{Regexp.escape(label)}/
        assert_select "p", text: expected_status_text
        if status == :expired
          assert_select "[data-schedule-status] span", text: label
        end
      end
    end
  end

  test "post detail reflects status transitions after schedule, cancel, edit, expire, and publish" do
    account = SocialAccount.create!(
      external_uid: "status-acc-1",
      username: "status_pr",
      access_token: "tok",
      connected_by: @user
    )
    @project.update!(social_account: account)

    post_record = @project.posts.create!(author: @user, title: "Transition Post", body: "Initial body")

    get project_post_path(@project, post_record, locale: :ja)
    assert_select "span[data-post-status='draft']", text: "下書き"
    assert_select "[data-post-status-tracker='draft'] li[data-tracker-step='draft'][aria-current='step']"

    scheduled_at = 2.hours.from_now.change(sec: 0)
    patch schedule_project_post_path(@project, post_record, locale: :ja), params: { post: { scheduled_at: scheduled_at.strftime("%Y-%m-%dT%H:%M") } }
    follow_redirect!
    assert_select "span[data-post-status='scheduled']", text: "予約中"
    assert_select "[data-post-status-tracker='scheduled'] li[data-tracker-step='scheduled'][aria-current='step']"

    delete schedule_project_post_path(@project, post_record, locale: :ja)
    follow_redirect!
    assert_select "span[data-post-status='draft']", text: "下書き"
    assert_select "[data-post-status-tracker='draft'] li[data-tracker-step='draft'][aria-current='step']"

    post_record.reload.update!(status: :failed, error_code: "invalid", error_message: "Bad text")
    get project_post_path(@project, post_record, locale: :ja)
    assert_select "span[data-post-status='failed']", text: "投稿失敗"
    assert_select "[data-post-status-tracker='failed'] li[data-tracker-step='failed'][data-tracker-state='error'][aria-current='step']"

    patch project_post_path(@project, post_record, locale: :ja), params: { post: { title: "Transition Post", body: "Fixed body" } }
    follow_redirect!
    assert_select "span[data-post-status='draft']", text: "下書き"
    assert_select "[data-post-status-tracker='draft'] li[data-tracker-step='draft'][aria-current='step']"

    review_time = 1.hour.from_now.change(sec: 0)
    post_record.reload.update!(status: :scheduled, scheduled_at: review_time, requires_review: true)
    post_record.post_reviews.create!(user: @user, decision: :ng)
    travel_to(review_time + 1.minute) do
      PublishPostJob.perform_now(post_record, scheduled_at: review_time)
    end
    get project_post_path(@project, post_record, locale: :ja)
    assert_select "span[data-post-status='expired']", text: "時間切れ"
    assert_select "[data-post-status-tracker='expired'] li[data-tracker-step='expired'][data-tracker-state='warning'][aria-current='step']"

    patch project_post_path(@project, post_record, locale: :ja), params: { post: { title: "Transition Post", body: "Ready to publish", creation_mode: "draft" } }
    follow_redirect!
    assert_select "span[data-post-status='draft']", text: "下書き"
    assert_select "[data-post-status-tracker='draft'] li[data-tracker-step='draft'][aria-current='step']"

    post publish_project_post_path(@project, post_record, locale: :ja)
    follow_redirect!
    assert_select "span[data-post-status='published']", text: "投稿済み"
    assert_select "[data-post-status-tracker='published']" do
      assert_select "li[data-tracker-step='draft'][data-tracker-state='completed']", count: 1
      assert_select "li[data-tracker-step='scheduled'][data-tracker-state='skipped']", count: 1
      assert_select "li[data-tracker-step='posting'][data-tracker-state='completed']", count: 1
      assert_select "li[data-tracker-step='published'][data-tracker-state='current'][aria-current='step']", count: 1
    end
  end

  test "tracker distinguishes immediate publications from scheduled publications across posting, failed, and published states" do
    account = SocialAccount.create!(
      external_uid: "status-path-acc",
      username: "status_path_pr",
      access_token: "tok",
      connected_by: @user
    )
    @project.update!(social_account: account)

    # 1. Immediate publish success: draft -> publish -> published (scheduled skipped)
    immediate_published = @project.posts.create!(author: @user, title: "Immediate Published", body: "Body")
    post publish_project_post_path(@project, immediate_published, locale: :ja)
    follow_redirect!
    assert_select "[data-post-status-tracker='published'] li[data-tracker-step='scheduled'][data-tracker-state='skipped']", count: 1

    # 2. Immediate publish failure: draft -> publish (error) -> failed (scheduled skipped)
    immediate_failed = @project.posts.create!(author: @user, title: "Immediate Failed", body: "Body")
    XApi::MockClient.instance.enqueue_post_error(XApi::Error.new("Bad request", code: "invalid"))
    post publish_project_post_path(@project, immediate_failed, locale: :ja)
    follow_redirect!
    assert_select "[data-post-status-tracker='failed'] li[data-tracker-step='scheduled'][data-tracker-state='skipped']", count: 1

    # 3. Immediate publish in progress (posting): claim_for_publishing! marks scheduled skipped
    immediate_posting = @project.posts.create!(author: @user, title: "Immediate Posting", body: "Body")
    assert immediate_posting.claim_for_publishing!
    get project_post_path(@project, immediate_posting, locale: :ja)
    assert_select "[data-post-status-tracker='posting'] li[data-tracker-step='scheduled'][data-tracker-state='skipped']", count: 1

    # 4. Scheduled publish success: scheduled -> PublishPostJob -> published (scheduled completed)
    run_at = 1.hour.from_now.change(usec: 0)
    scheduled_published = @project.posts.create!(author: @user, title: "Scheduled Published", body: "Body")
    scheduled_published.schedule!(at: run_at, by: @user)
    travel_to(run_at) { PublishPostJob.perform_now(scheduled_published, scheduled_at: run_at) }
    get project_post_path(@project, scheduled_published, locale: :ja)
    assert_select "[data-post-status-tracker='published'] li[data-tracker-step='scheduled'][data-tracker-state='completed']", count: 1

    # 5. Scheduled publish failure: scheduled -> PublishPostJob (error) -> failed (scheduled completed)
    scheduled_failed = @project.posts.create!(author: @user, title: "Scheduled Failed", body: "Body")
    scheduled_failed.schedule!(at: run_at, by: @user)
    XApi::MockClient.instance.enqueue_post_error(XApi::Error.new("Forbidden", code: "forbidden"))
    travel_to(run_at) { PublishPostJob.perform_now(scheduled_failed, scheduled_at: run_at) }
    get project_post_path(@project, scheduled_failed, locale: :ja)
    assert_select "[data-post-status-tracker='failed'] li[data-tracker-step='scheduled'][data-tracker-state='completed']", count: 1

    # 6. Scheduled publish in progress (posting): claim_due_for_publishing! marks scheduled completed
    scheduled_posting = @project.posts.create!(author: @user, title: "Scheduled Posting", body: "Body")
    scheduled_posting.schedule!(at: run_at, by: @user)
    travel_to(run_at) { assert scheduled_posting.claim_due_for_publishing!(scheduled_at: run_at) }
    get project_post_path(@project, scheduled_posting, locale: :ja)
    assert_select "[data-post-status-tracker='posting'] li[data-tracker-step='scheduled'][data-tracker-state='completed']", count: 1

    # 7. Scheduled post published immediately ahead of schedule skips scheduling
    early_immediate = @project.posts.create!(author: @user, title: "Early Immediate", body: "Body")
    early_immediate.schedule!(at: 2.hours.from_now.change(usec: 0), by: @user)
    post publish_project_post_path(@project, early_immediate, locale: :ja)
    follow_redirect!
    assert_select "[data-post-status-tracker='published'] li[data-tracker-step='scheduled'][data-tracker-state='skipped']", count: 1

    # 8. Legacy terminal records (nil publishing_path and nil scheduled_at) render scheduling neutrally as unknown
    legacy_published = @project.posts.create!(author: @user, title: "Legacy Published", body: "Body", status: :published, posted_at: 1.day.ago)
    legacy_failed = @project.posts.create!(author: @user, title: "Legacy Failed", body: "Body", status: :failed, error_message: "Error")
    get project_post_path(@project, legacy_published, locale: :ja)
    assert_select "[data-post-status-tracker='published'] li[data-tracker-step='scheduled'][data-tracker-state='unknown']", count: 1
    assert_select "[data-post-status-tracker='published'] li[data-tracker-step='scheduled'] [role='tooltip']", text: /記録なし/

    get project_post_path(@project, legacy_failed, locale: :en)
    assert_select "[data-post-status-tracker='failed'] li[data-tracker-step='scheduled'][data-tracker-state='unknown']", count: 1
    assert_select "[data-post-status-tracker='failed'] li[data-tracker-step='scheduled'] [role='tooltip']", text: /Not recorded/

    # 9. Compact list cards reflect each post's publishing path accurately (including legacy unknown records)
    get project_path(@project, locale: :ja)
    assert_response :success
    assert_select "##{dom_id(immediate_published)} [data-post-status-tracker='published'] li[data-tracker-step='scheduled'][data-tracker-state='skipped']", count: 1
    assert_select "##{dom_id(immediate_failed)} [data-post-status-tracker='failed'] li[data-tracker-step='scheduled'][data-tracker-state='skipped']", count: 1
    assert_select "##{dom_id(immediate_posting)} [data-post-status-tracker='posting'] li[data-tracker-step='scheduled'][data-tracker-state='skipped']", count: 1
    assert_select "##{dom_id(scheduled_published)} [data-post-status-tracker='published'] li[data-tracker-step='scheduled'][data-tracker-state='completed']", count: 1
    assert_select "##{dom_id(scheduled_failed)} [data-post-status-tracker='failed'] li[data-tracker-step='scheduled'][data-tracker-state='completed']", count: 1
    assert_select "##{dom_id(scheduled_posting)} [data-post-status-tracker='posting'] li[data-tracker-step='scheduled'][data-tracker-state='completed']", count: 1
    assert_select "##{dom_id(early_immediate)} [data-post-status-tracker='published'] li[data-tracker-step='scheduled'][data-tracker-state='skipped']", count: 1
    assert_select "##{dom_id(legacy_published)} [data-post-status-tracker='published'] li[data-tracker-step='scheduled'][data-tracker-state='unknown']", count: 1
    assert_select "##{dom_id(legacy_failed)} [data-post-status-tracker='failed'] li[data-tracker-step='scheduled'][data-tracker-state='unknown']", count: 1
  end

  test "post detail tracker keeps persisted status when edit validation fails" do
    post_record = @project.posts.create!(author: @user, title: "Draft Post", body: "Body")

    patch project_post_path(@project, post_record, locale: :ja), params: {
      post: {
        title: "Draft Post",
        body: "Body",
        creation_mode: "scheduled",
        scheduled_at: 1.hour.ago.strftime("%Y-%m-%dT%H:%M")
      }
    }
    assert_response :unprocessable_entity
    assert_select "span[data-post-status='draft']", text: "下書き"
    assert_select "[data-post-status-tracker='draft'] li[data-tracker-step='draft'][aria-current='step']"

    scheduled_failed = @project.posts.create!(author: @user, title: "Failed Scheduled", body: "Body", status: :failed, publishing_path: :scheduled, error_message: "Error")
    patch project_post_path(@project, scheduled_failed, locale: :ja), params: {
      post: {
        title: "",
        body: "Body",
        creation_mode: "draft"
      }
    }
    assert_response :unprocessable_entity
    assert_select "[data-post-status-tracker='failed'] li[data-tracker-step='scheduled'][data-tracker-state='completed']", count: 1

    legacy_failed = @project.posts.create!(author: @user, title: "Legacy Failed", body: "Body", status: :failed, error_message: "Error")
    patch project_post_path(@project, legacy_failed, locale: :ja), params: {
      post: {
        title: "Legacy Failed",
        body: "Body",
        creation_mode: "scheduled",
        scheduled_at: 1.hour.ago.strftime("%Y-%m-%dT%H:%M")
      }
    }
    assert_response :unprocessable_entity
    assert_select "[data-post-status-tracker='failed'] li[data-tracker-step='scheduled'][data-tracker-state='unknown']", count: 1
  end

  test "tracker step descriptions are keyboard-accessible with unique tooltip IDs across list cards and visible summary on detail" do
    expired_post = @project.posts.create!(author: @user, title: "Expired Card", body: "Body", status: :expired)
    failed_post = @project.posts.create!(author: @user, title: "Failed Card", body: "Body", status: :failed, error_message: "API error")

    get project_path(@project, locale: :ja)
    assert_response :success
    assert_select "li[data-tracker-step][title]", count: 0

    described_by_ids = css_select("[data-post-status-tracker] li[data-tracker-step] button[type='button']").map { |btn| btn["aria-describedby"] }
    assert_equal 8, described_by_ids.size
    assert_equal 8, described_by_ids.compact.uniq.size
    described_by_ids.each do |tooltip_id|
      assert_select "##{tooltip_id}[role='tooltip']", count: 1
    end

    assert_select "##{dom_id(expired_post)} li[data-tracker-step='expired'] [role='tooltip']", text: /NGレビューがあったため予約時刻の投稿が中止されました/
    assert_select "##{dom_id(failed_post)} li[data-tracker-step='failed'] [role='tooltip']", text: /X への投稿に失敗しました/

    get project_post_path(@project, expired_post, locale: :ja)
    assert_response :success
    assert_select "li[data-tracker-step][title]", count: 0
    assert_select "[data-post-status-tracker='expired'] [data-tracker-current-summary]", text: /NGレビューがあったため予約時刻の投稿が中止されました/
  end
end
