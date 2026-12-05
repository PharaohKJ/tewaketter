require "test_helper"

class WorkflowsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @admin = User.create!(x_uid: "mock:admin", username: "admin", name: "Admin")
    @project = Project.create!(name: "Campaign", creator: @admin)
  end

  test "application branding displays tewaketter across pages" do
    get login_path
    assert_response :success
    assert_select "title", text: /tewaketter/
    assert_select "h1", text: "tewaketter"
    assert_no_match(/手分けッター/, response.body)

    post session_path, params: { username: "admin" }
    get projects_path
    assert_response :success
    assert_select "title", text: /tewaketter/
    assert_select "nav a", text: "tewaketter"
    assert_no_match(/手分けッター/, response.body)
  end

  test "mock X login creates an account and project creation adds its creator as admin" do
    post session_path, params: { username: "new_user", name: "New User" }
    user = User.find_by!(x_uid: "mock:new_user")
    assert_response :redirect

    assert_difference("Project.count", 1) do
      post projects_path, params: { project: { name: "New Project", description: "Team work" } }
    end
    assert_redirected_to project_path(Project.last)
    assert Project.last.admin?(user)
  end

  test "invited user can join a project through a single-use link" do
    invitation = @project.invitations.create!(inviter: @admin, role: :participant)
    post session_path, params: { username: "joiner" }

    get invite_path(invitation.token)
    assert_response :success
    assert_difference("Membership.count", 1) do
      post accept_invite_path(invitation.token)
    end

    assert_redirected_to project_path(@project)
    assert_equal "participant", @project.memberships.find_by!(user: User.find_by!(username: "joiner")).role
    assert invitation.reload.accepted?
  end

  test "only administrators can create project invitations" do
    post session_path, params: { username: "admin" }
    assert_difference("Invitation.count", 1) do
      post project_invitations_path(@project), params: { invitation: { role: "participant" } }
    end
    assert_equal "participant", Invitation.last.role

    participant = User.create!(x_uid: "mock:participant", username: "participant", name: "Participant")
    @project.memberships.create!(user: participant, role: :participant)
    post session_path, params: { username: "participant" }
    assert_no_difference("Invitation.count") do
      post project_invitations_path(@project), params: { invitation: { role: "admin" } }
    end
  end

  test "project members are shown with avatars and invitations have a separate admin page" do
    member = User.create!(x_uid: "mock:member", username: "member", name: "Member", avatar_url: "https://example.com/avatar.png")
    @project.memberships.create!(user: member, role: :participant)
    post session_path, params: { username: "admin" }

    get project_path(@project)
    assert_response :success
    assert_select "a[href='/projects/#{@project.id}/invitations/new']", text: /メンバーを招待/
    assert_select "form[action='/projects/#{@project.id}/invitations']", count: 0
    assert_select "img[src='https://example.com/avatar.png']", count: 1
    assert_select "img[src*='default-avatar']", count: 1
    assert_select "[autofocus]", count: 0

    get "/projects/#{@project.id}/invitations/new"
    assert_response :success
    assert_select "form[action='/projects/#{@project.id}/invitations'][autocomplete='off']" do
      assert_select "input[name='invitation[recipient_handle]'][autocomplete='off']"
      assert_select "[autofocus]", count: 0
    end
  end

  test "invitation management is restricted to administrators" do
    participant = User.create!(x_uid: "mock:participant", username: "participant", name: "Participant")
    @project.memberships.create!(user: participant, role: :participant)
    invitation = @project.invitations.create!(inviter: @admin)
    post session_path, params: { username: "participant" }
    get project_path(@project)
    assert_response :success
    assert_select "a[href='/projects/#{@project.id}/invitations/new']", count: 0
    get "/projects/#{@project.id}/invitations/new"
    assert_redirected_to project_path(@project)
    delete project_invitation_path(@project, invitation)
    assert_redirected_to project_path(@project)
    assert_not invitation.reload.revoked?

    post session_path, params: { username: "stranger" }
    get "/projects/#{@project.id}/invitations/new"
    assert_redirected_to projects_path
  end

  test "invitation management retains links and invalid form values" do
    post session_path, params: { username: "admin" }
    post project_invitations_path(@project), params: { invitation: { role: "participant", recipient_handle: "@invited" } }
    invitation = Invitation.last
    assert_redirected_to "/projects/#{@project.id}/invitations/new"
    assert_equal "invited", invitation.invitee_username

    follow_redirect!
    assert_select "a[href='#{invite_path(invitation.token)}']"
    assert_select "form[action='#{project_invitation_path(@project, invitation)}']"

    post project_invitations_path(@project), params: { invitation: { role: "participant", recipient_handle: "a" * 16 } }
    assert_response :unprocessable_entity
    assert_select "input[name='invitation[recipient_handle]'][value='#{'a' * 16}']"

    delete project_invitation_path(@project, invitation)
    assert_redirected_to "/projects/#{@project.id}/invitations/new"
    assert invitation.reload.revoked?
  end

  test "an invitation created with a recipient accepts only that account" do
    post session_path, params: { username: "admin" }
    post project_invitations_path(@project), params: { invitation: { role: "participant", recipient_handle: "@invited" } }
    invitation = Invitation.last

    post session_path, params: { username: "other" }
    assert_no_difference("Membership.count") { post accept_invite_path(invitation.token) }
    assert_redirected_to invite_path(invitation.token)
    assert invitation.reload.pending?

    post session_path, params: { username: "invited" }
    assert_difference("Membership.count", 1) { post accept_invite_path(invitation.token) }
    assert_redirected_to project_path(@project)
    assert invitation.reload.accepted?
  end

  test "mock login rejects external return destinations" do
    post session_path, params: { username: "return_user", return_to: "https://example.org/" }

    assert_redirected_to projects_path
  end

  test "non-member cannot view project drafts" do
    post session_path, params: { username: "stranger" }

    get project_path(@project)

    assert_redirected_to projects_path
  end

  test "creating draft requires title and displays SNS exclusion notice" do
    post session_path, params: { username: "admin" }

    get project_path(@project)
    assert_response :success
    assert_select "label", text: /タイトル/
    assert_select "span", text: /※ タイトルはSNSには投稿されません/
    assert_select "label", text: /本文の下書き/

    assert_no_difference("Post.count") do
      post project_posts_path(@project), params: { post: { title: "", body: "Body only" } }
    end
    assert_response :unprocessable_entity

    assert_difference("Post.count", 1) do
      post project_posts_path(@project), params: { post: { title: "Draft 1", body: "Hello X" } }
    end
    assert_redirected_to project_path(@project)
    post_record = @project.posts.last
    assert_equal "Draft 1", post_record.title
    assert_equal "Hello X", post_record.body

    get project_post_path(@project, post_record)
    assert_response :success
    assert_select "h1", text: "Draft 1"
    assert_select "p", text: "Hello X"
    assert_select "span", text: /※ タイトルはSNSには投稿されません/
  end

  test "editing a draft creates a new version with editor name and displays version history" do
    editor = User.create!(x_uid: "mock:editor", username: "editor", name: "Editor Member")
    @project.memberships.create!(user: editor, role: :participant)

    post session_path, params: { username: "admin" }
    post project_posts_path(@project), params: { post: { title: "Initial Title", body: "Initial Body" } }
    post_record = @project.posts.last
    assert_equal 1, post_record.versions.count
    assert_equal "Admin", post_record.versions.first.editor_name

    post session_path, params: { username: "editor" }
    patch project_post_path(@project, post_record), params: { post: { title: "Updated Title", body: "Updated Body" } }
    assert_redirected_to project_post_path(@project, post_record)

    post_record.reload
    assert_equal 2, post_record.versions.count
    v2 = post_record.versions.last
    assert_equal 2, v2.version_number
    assert_equal "Editor Member", v2.editor_name
    assert_equal "Updated Title", v2.title
    assert_equal "Updated Body", v2.body

    get project_post_path(@project, post_record)
    assert_response :success
    assert_select "h2", text: /編集履歴/
    assert_select "span", text: /第 1 版 \(v1\)/
    assert_select "span", text: /第 2 版 \(v2\)/
    assert_select "span", text: /変更者: Admin/
    assert_select "span", text: /変更者: Editor Member/
  end

  test "creating draft and requesting proofreading enqueues mock job" do
    post session_path, params: { username: "admin" }
    assert_difference("Post.count", 1) do
      post project_posts_path(@project), params: { post: { title: "Proofread Test", body: "Hello X" } }
    end
    post_record = @project.posts.last

    assert_enqueued_with(job: ProofreadJob) do
      post project_post_proofreadings_path(@project, post_record), params: { proofreading: { mode: "typo" } }
    end
    assert_equal 1, post_record.proofreadings.count
  end

  test "all project members publish through the project's single connected X account with body only" do
    participant = User.create!(x_uid: "mock:member", username: "member", name: "Member")
    @project.memberships.create!(user: participant, role: :participant)

    # Without a connected X account, publishing is rejected and the draft stays intact
    unlinked_post = @project.posts.create!(author: @admin, title: "Internal Title", body: "Not yet linked")
    post session_path, params: { username: "admin" }
    post publish_project_post_path(@project, unlinked_post)
    assert_redirected_to project_post_path(@project, unlinked_post)
    assert_equal "draft", unlinked_post.reload.status
    assert_empty XApi::MockClient.instance.published_posts

    # Connect one destination X account to the project
    account = SocialAccount.create!(
      external_uid: "9001",
      username: "project_official",
      name: "Project Official",
      access_token: "project-x-token",
      refresh_token: "project-x-refresh",
      token_expires_at: 2.hours.from_now,
      connected_by: @admin
    )
    @project.update!(social_account: account)

    # Admin publishes a draft -> sent to @project_official with body only (no internal title)
    admin_post = @project.posts.create!(author: @admin, title: "Secret Internal Title", body: "Hello from admin")
    post publish_project_post_path(@project, admin_post)
    assert_redirected_to project_post_path(@project, admin_post)
    admin_post.reload
    assert_equal "published", admin_post.status
    assert_equal @admin, admin_post.publisher
    assert_not_nil admin_post.posted_at
    assert_equal "https://x.com/project_official/status/#{admin_post.external_post_id}", admin_post.external_post_url

    # Participant publishes another draft -> sent through the exact same @project_official account
    participant_post = @project.posts.create!(author: participant, title: "Member Internal Title", body: "Hello from member")
    post session_path, params: { username: "member" }
    post publish_project_post_path(@project, participant_post)
    assert_redirected_to project_post_path(@project, participant_post)
    participant_post.reload
    assert_equal "published", participant_post.status
    assert_equal participant, participant_post.publisher
    assert_equal "https://x.com/project_official/status/#{participant_post.external_post_id}", participant_post.external_post_url

    assert_equal 2, XApi::MockClient.instance.published_posts.size
    assert_equal [ "Hello from admin", "Hello from member" ], XApi::MockClient.instance.published_posts.map { |p| p[:text] }
    assert_equal [ "project-x-token", "project-x-token" ], XApi::MockClient.instance.published_posts.map { |p| p[:access_token] }

    get project_post_path(@project, participant_post)
    assert_response :success
    assert_select "a[href='#{participant_post.external_post_url}']", text: /X で投稿を見る/
  end

  test "scheduling enqueues a delayed job and cancellation returns the post to draft" do
    post_record = @project.posts.create!(author: @admin, title: "Scheduled Title", body: "Scheduled")
    post session_path, params: { username: "admin" }
    scheduled_at = 1.hour.from_now.change(sec: 0)

    assert_enqueued_with(job: PublishPostJob) do
      patch schedule_project_post_path(@project, post_record), params: { post: { scheduled_at: scheduled_at.iso8601 } }
    end
    assert_equal "scheduled", post_record.reload.status

    delete schedule_project_post_path(@project, post_record)
    assert_equal "draft", post_record.reload.status
    assert_nil post_record.scheduled_at
  end

  test "posts can be tagged, and project show filters posts by tag and status" do
    post session_path, params: { username: "admin" }

    post project_posts_path(@project), params: { post: { title: "Draft Announcement", body: "Release coming", tag_list: "release, news" } }
    post project_posts_path(@project), params: { post: { title: "Draft Internal", body: "Internal notes", tag_list: "internal" } }
    published_post = @project.posts.create!(author: @admin, title: "Published Note", body: "Already live", status: :published, tag_list: "news")

    get project_path(@project)
    assert_response :success
    assert_select "table", count: 1
    assert_select "tbody tr", count: 3
    assert_select "details summary", text: /下書きを作成/
    assert_select "a", text: "#release"
    assert_select "a", text: "#news"
    assert_select "a", text: "#internal"

    get project_path(@project, tag: "release")
    assert_response :success
    assert_select "tbody tr", count: 1
    assert_select "h3", text: "Draft Announcement"

    get project_path(@project, status: "published")
    assert_response :success
    assert_select "tbody tr", count: 1
    assert_select "h3", text: "Published Note"

    get project_path(@project, tag: "news", status: "published")
    assert_response :success
    assert_select "tbody tr", count: 1
    assert_select "h3", text: "Published Note"

    get project_path(@project, tag: "release", status: "published")
    assert_response :success
    assert_select "tbody tr", count: 0
    assert_select "p", text: /該当する投稿はありません/
  end

  test "project show redesign renders compact header, admin panel, draft toggle, and post table" do
    post_record = @project.posts.create!(author: @admin, title: "Feature Release", body: "Launching today", tag_list: "release")
    post session_path, params: { username: "admin" }

    get project_path(@project)
    assert_response :success

    # Compact header and members
    assert_select "header" do
      assert_select "h1", text: "Campaign"
      assert_select "details summary", text: /設定・管理/
      assert_select "a[href='#{edit_project_path(@project)}']", text: "プロジェクト設定を編集"
      assert_select "a[href='#{new_project_invitation_path(@project)}']", text: "メンバーを招待"
      assert_select "img[title*='Admin']"
    end

    # Draft composer toggle
    assert_select "details summary", text: /下書きを作成/
    assert_select "input[name='post[title]']"
    assert_select "textarea[name='post[body]']"
    assert_select "input[name='post[tag_list]']"

    # Post table layout
    assert_select "table" do
      assert_select "thead th", text: /タイトル \/ 本文/
      assert_select "thead th", text: /タグ/
      assert_select "thead th", text: /ステータス/
      assert_select "thead th", text: /予定 \/ 公開日時/
      assert_select "thead th", text: /作成者/
      assert_select "thead th", text: /操作/
      assert_select "tbody tr##{dom_id(post_record)}" do
        assert_select "h3", text: "Feature Release"
        assert_select "p", text: /Launching today/
        assert_select "a", text: "#release"
        assert_select "span", text: /draft/
        assert_select "a[href='#{project_post_path(@project, post_record)}']", text: "詳細"
      end
    end
  end

  test "project creation and editing with summary, related_url, hashtags and admin permissions" do
    post session_path, params: { username: "admin" }

    post projects_path, params: {
      project: {
        name: "New Product Launch",
        summary: "Launch campaign for Product X",
        description: "Full details about Product X",
        related_url: "https://example.com/product-x",
        hashtags: "#ProductX #Launch"
      }
    }
    assert_response :redirect
    new_project = Project.find_by!(name: "New Product Launch")
    assert_equal "Launch campaign for Product X", new_project.summary
    assert_equal "https://example.com/product-x", new_project.related_url
    assert_equal [ "#ProductX", "#Launch" ], new_project.hashtag_list

    get project_path(new_project)
    assert_response :success
    assert_select "p", text: "Launch campaign for Product X"
    assert_select "a[href='https://example.com/product-x']", text: "https://example.com/product-x"
    assert_select "span", text: "#ProductX"
    assert_select "a", text: "プロジェクト設定を編集"

    get projects_path
    assert_response :success
    assert_select "p", text: "Launch campaign for Product X"
    assert_select "span", text: "#ProductX"

    # Edit as admin
    get edit_project_path(new_project)
    assert_response :success
    assert_select "input[name='project[name]'][value='New Product Launch']"
    assert_select "input[name='project[summary]'][value='Launch campaign for Product X']"

    patch project_path(new_project), params: {
      project: {
        name: "New Product Launch v2",
        summary: "Updated Summary",
        related_url: "https://example.com/v2",
        hashtags: "#V2 #Release"
      }
    }
    assert_redirected_to project_path(new_project)
    new_project.reload
    assert_equal "New Product Launch v2", new_project.name
    assert_equal "Updated Summary", new_project.summary
    assert_equal "https://example.com/v2", new_project.related_url

    # Non-admin cannot edit
    participant = User.create!(x_uid: "mock:member", username: "member", name: "Member")
    new_project.memberships.create!(user: participant, role: :participant)
    post session_path, params: { username: "member" }

    get edit_project_path(new_project)
    assert_redirected_to project_path(new_project)

    patch project_path(new_project), params: { project: { name: "Hacked" } }
    assert_redirected_to project_path(new_project)
    assert_equal "New Product Launch v2", new_project.reload.name
  end

  test "i18n supports english locale switching and renders english resources" do
    @project.posts.create!(author: @admin, title: "English Post", body: "Draft content")

    get login_path(locale: :en)
    assert_response :success
    assert_select "title", text: /Log in · tewaketter/
    assert_select "h1", text: "tewaketter"
    assert_select "p", text: /Log in with your X account/
    assert_select "label", text: "X Username"
    assert_select "label", text: "Display Name (Optional)"
    assert_select "input[type='submit'][value='Mock X Log in']"

    post session_path(locale: :en), params: { username: "admin" }
    assert_response :redirect
    follow_redirect!
    assert_select "p", text: /Logged in as @admin \(Mock\)\./

    get projects_path(locale: :en)
    assert_response :success
    assert_select "title", text: /Projects · tewaketter/
    assert_select "h1", text: "Projects"
    assert_select "a", text: "New Project"
    assert_select "button", text: "Log out"

    get project_path(@project, locale: :en)
    assert_response :success
    assert_select "a", text: "← Projects"
    assert_select "details summary", text: /Settings & Manage/
    assert_select "a[href*='#{edit_project_path(@project)}']", text: "Edit Project Settings"
    assert_select "a[href*='#{new_project_invitation_path(@project)}']", text: "Invite Member"
    assert_select "details summary", text: /Create Draft/
    assert_select "thead th", text: /Title \/ Body/
    assert_select "thead th", text: /Tags/
    assert_select "thead th", text: /Status/
    assert_select "thead th", text: /Scheduled \/ Published Date/
    assert_select "thead th", text: /Author/
    assert_select "thead th", text: /Actions/

    # Switch back to Japanese
    get project_path(@project, locale: :ja)
    assert_response :success
    assert_select "a", text: "← プロジェクト一覧"
    assert_select "details summary", text: /設定・管理/
  end

  test "date and time displays are formatted as 2-digit year month day weekday and relative time" do
    travel_to Time.zone.local(2026, 11, 16, 12, 0, 0) do
      fixed_scheduled = Time.zone.local(2026, 11, 16, 16, 0, 0) # 4 hours future
      fixed_published = Time.zone.local(2026, 11, 16, 10, 0, 0) # 2 hours past
      scheduled_post = @project.posts.create!(
        author: @admin,
        title: "Scheduled Announcement",
        body: "Will publish soon",
        scheduled_at: fixed_scheduled,
        status: :scheduled
      )
      published_post = @project.posts.create!(
        author: @admin,
        title: "Published Story",
        body: "Already live",
        posted_at: fixed_published,
        status: :published
      )
      invitation = @project.invitations.create!(
        inviter: @admin,
        role: :participant,
        expires_at: fixed_scheduled + 7.days
      )

      post session_path, params: { username: "admin" }

      # Japanese locale (ja) - List screen shows relative time
      get project_path(@project, locale: :ja)
      assert_response :success
      assert_select "tbody tr##{dom_id(scheduled_post)}" do
        assert_select "span[title='26/11/16(月) 16:00']", text: "予定: 4時間後"
      end
      assert_select "tbody tr##{dom_id(published_post)}" do
        assert_select "span[title='26/11/16(月) 10:00']", text: "公開: 2時間前"
      end

      # Japanese locale (ja) - Detail screen shows full datetime and relative suffix
      get project_post_path(@project, published_post, locale: :ja)
      assert_response :success
      assert_select "p", text: /公開日時: 26\/11\/16\(月\) 10:00 - 2時間前/
      assert_select "span.text-gray-700", text: "(月)"
      assert_select "span", text: "26/11/16(月) 12:00 - たった今"

      # Invitation list screen shows relative expiry
      get new_project_invitation_path(@project, locale: :ja)
      assert_response :success
      assert_select "p", text: /期限: 7日後/

      # Weekend post test (Saturday & Sunday styling)
      saturday_post = @project.posts.create!(
        author: @admin,
        title: "Saturday Special",
        body: "Weekend content",
        posted_at: Time.zone.local(2026, 11, 14, 18, 0, 0), # Saturday
        status: :published
      )
      sunday_post = @project.posts.create!(
        author: @admin,
        title: "Sunday Special",
        body: "Sunday content",
        posted_at: Time.zone.local(2026, 11, 15, 10, 0, 0), # Sunday
        status: :published
      )

      get project_post_path(@project, saturday_post, locale: :ja)
      assert_response :success
      assert_select "span.text-blue-600", text: "(土)"

      get project_post_path(@project, sunday_post, locale: :ja)
      assert_response :success
      assert_select "span.text-red-600", text: "(日)"

      # English locale (en)
      get project_path(@project, locale: :en)
      assert_response :success
      assert_select "tbody tr##{dom_id(scheduled_post)}" do
        assert_select "span[title='26/11/16(月) 16:00']", text: "Scheduled: in 4 hours"
      end
      assert_select "tbody tr##{dom_id(published_post)}" do
        assert_select "span[title='26/11/16(月) 10:00']", text: "Published: 2 hours ago"
      end

      get project_post_path(@project, published_post, locale: :en)
      assert_response :success
      assert_select "p", text: /Published at: 26\/11\/16\(月\) 10:00 - 2 hours ago/

      get new_project_invitation_path(@project, locale: :en)
      assert_response :success
      assert_select "p", text: /Expires: in 7 days/
    end
  end
end
