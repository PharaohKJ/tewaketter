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
    assert_select "table", count: 0
    assert_select "[data-post-cards] article[data-post-card]", count: 3
    assert_select "details summary", text: /投稿を作成/
    assert_select "a", text: "release"
    assert_select "a", text: "news"
    assert_select "a", text: "internal"

    get project_path(@project, tag: "release")
    assert_response :success
    assert_select "[data-post-cards] article[data-post-card]", count: 1
    assert_select "h3", text: "Draft Announcement"

    get project_path(@project, status: "published")
    assert_response :success
    assert_select "[data-post-cards] article[data-post-card]", count: 1
    assert_select "h3", text: "Published Note"

    get project_path(@project, tag: "news", status: "published")
    assert_response :success
    assert_select "[data-post-cards] article[data-post-card]", count: 1
    assert_select "h3", text: "Published Note"

    get project_path(@project, tag: "release", status: "published")
    assert_response :success
    assert_select "[data-post-cards] article[data-post-card]", count: 0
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

    # Posts header and draft composer are stacked vertically (not side-by-side in one flex row)
    assert_select "[data-posts-header] h2", text: "投稿一覧"
    assert_select "[data-posts-header] details", count: 0
    assert_select "[data-draft-composer] details summary", text: /投稿を作成/
    assert_select "[data-draft-composer]" do
      assert_select "input[type='submit'][value='投稿を作成']"
      assert_select "input[type='hidden'][name='post[creation_mode]'][value='draft']"
      assert_select "button[data-preset='no_schedule'][aria-pressed='true']", text: "予約せず保存"
      assert_select "input[type='datetime-local'][name='post[scheduled_at]'][disabled]"
      assert_select "input[type='checkbox'][name='post[requires_review]'][disabled]"
      assert_select "label", text: /時間がきたとき、レビューOKなら投稿/
      assert_select "label", text: /検索用タグ/
      assert_select "span", text: /※ ハッシュタグではありません。投稿には含まれません。/
      assert_select "input[name='post[title]']"
      assert_select "textarea[name='post[body]']"
      assert_select "input[name='post[tag_list]']"
    end

    # Post card layout
    assert_select "table", count: 0
    assert_select "[data-post-cards]" do
      assert_select "article##{dom_id(post_record)}[data-post-card]" do
        assert_select "h3 a[href='#{project_post_path(@project, post_record)}']", text: "Feature Release"
        assert_select "p", text: /Launching today/
        assert_select "a", text: "release"
        assert_select "span[data-post-status='draft']", text: "下書き"
        assert_select "span", text: "@admin"
        assert_select "a[href='#{project_post_path(@project, post_record)}']", text: "詳細"
      end
    end

    # Post detail also shows search tag labels and non-hashtag notice
    get project_post_path(@project, post_record)
    assert_response :success
    assert_select "span", text: "検索用タグ:"
    assert_select "a", text: "release"
    assert_select "label", text: /検索用タグ/
    assert_select "span", text: /※ ハッシュタグではありません。投稿には含まれません。/
  end

  test "project creation and editing with description, related_urls, hashtags and admin permissions" do
    post session_path, params: { username: "admin" }

    post projects_path, params: {
      project: {
        name: "New Product Launch",
        description: "Launch campaign for Product X\nFull details about Product X",
        related_urls_attributes: {
          "0" => { label: "メインページ", url: "https://example.com/product-x" },
          "1" => { label: "資料", url: "https://example.com/docs" }
        },
        hashtags: "#ProductX #Launch",
        starts_at: "2027-03-01T09:00",
        venue: "Main Hall"
      }
    }
    assert_response :redirect
    new_project = Project.find_by!(name: "New Product Launch")
    assert_equal "Launch campaign for Product X\nFull details about Product X", new_project.description
    assert_equal [
      [ "メインページ", "https://example.com/product-x" ],
      [ "資料", "https://example.com/docs" ]
    ], new_project.related_urls.pluck(:label, :url)
    assert_equal [ "#ProductX", "#Launch" ], new_project.hashtag_list
    assert_equal Time.utc(2027, 3, 1, 0, 0, 0), new_project.starts_at.utc
    assert_equal "Main Hall", new_project.venue

    get project_path(new_project)
    assert_response :success
    assert_select "p", text: /Launch campaign for Product X/
    assert_select "[data-project-related-urls] li", text: /メインページ:/
    assert_select "a[href='https://example.com/product-x']", text: "https://example.com/product-x"
    assert_select "[data-project-related-urls] li", text: /資料:/
    assert_select "a[href='https://example.com/docs']", text: "https://example.com/docs"
    assert_select "span", text: "#ProductX"
    assert_select "a", text: "プロジェクト設定を編集"

    get projects_path
    assert_response :success
    assert_select "p", text: /Launch campaign for Product X/
    assert_select "span", text: "#ProductX"

    # Edit as admin
    get edit_project_path(new_project)
    assert_response :success
    assert_select "input[name='project[name]'][value='New Product Launch']"
    assert_select "input[name='project[summary]']", count: 0
    assert_select "textarea[name='project[description]']", text: /Launch campaign for Product X/
    assert_select "[data-assistant-reference-notice]", text: /プロジェクト画像を除くすべての項目/
    assert_select "[data-assistant-reference-notice]", text: /プロジェクト画像のみ画面表示専用/
    assert_select "input[value='メインページ']"
    assert_select "input[value='https://example.com/product-x']"
    assert_select "label[for='project_audience']", text: "対象者（想定読者・参加対象者）"
    assert_select "[data-audience-use-cases]", text: /プロジェクトの運営メンバーではなく/
    assert_select "[data-audience-use-cases] li", text: /文章生成:/
    assert_select "[data-audience-use-cases] li", text: /下書き校正:/

    first_url, second_url = new_project.related_urls.to_a
    patch project_path(new_project), params: {
      project: {
        name: "New Product Launch v2",
        description: "Updated Description",
        related_urls_attributes: {
          "0" => { id: first_url.id, label: "公式サイト", url: "https://example.com/v2", _destroy: "0" },
          "1" => { id: second_url.id, _destroy: "1" },
          "2" => { label: "参加登録", url: "https://example.com/register" }
        },
        hashtags: "#V2 #Release",
        starts_at: "2027-03-20T10:00",
        ends_at: "2027-04-10T20:00",
        venue: "オンライン開催",
        organizer: "開発チーム",
        audience: "エンジニア"
      }
    }
    assert_redirected_to project_path(new_project)
    new_project.reload
    assert_equal "New Product Launch v2", new_project.name
    assert_equal "Updated Description", new_project.description
    assert_equal [
      [ "公式サイト", "https://example.com/v2" ],
      [ "参加登録", "https://example.com/register" ]
    ], new_project.related_urls.pluck(:label, :url)
    assert_equal Time.utc(2027, 3, 20, 1, 0, 0), new_project.starts_at.utc
    assert_equal Time.utc(2027, 4, 10, 11, 0, 0), new_project.ends_at.utc
    assert_equal "オンライン開催", new_project.venue
    assert_equal "開発チーム", new_project.organizer
    assert_equal "エンジニア", new_project.audience

    get project_path(new_project)
    assert_response :success
    assert_select "header", text: /公式サイト:/
    assert_select "a[href='https://example.com/v2']"
    assert_select "header", text: /参加登録:/
    assert_select "a[href='https://example.com/register']"
    assert_select "a[href='https://example.com/docs']", count: 0
    assert_select "header", text: /オンライン開催/
    assert_select "header", text: /開発チーム/
    assert_select "header", text: /エンジニア/

    # Invalid event datetime order returns 422
    patch project_path(new_project), params: {
      project: {
        starts_at: "2027-04-10T20:00",
        ends_at: "2027-03-20T10:00"
      }
    }
    assert_response :unprocessable_entity
    assert_select "input[name='project[venue]'][value='オンライン開催']"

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

  test "project form explains target audience meaning and use cases in English" do
    post session_path, params: { username: "admin" }

    get edit_project_path(@project, locale: :en)
    assert_response :success
    assert_select "[data-assistant-reference-notice]", text: /All settings except Project Image/
    assert_select "label[for='project_audience']", text: "Target Audience (Intended Readers / Participants)"
    assert_select "[data-audience-use-cases]", text: /not the internal project members/
    assert_select "[data-audience-use-cases] li", text: /Draft generation:/
    assert_select "[data-audience-use-cases] li", text: /Proofreading:/
  end

  test "a stored project URL without a host is not rendered as a link" do
    entry = @project.related_urls.create!(label: "無効リンク", url: "https://example.com/valid")
    entry.update_column(:url, "http:/missing-host")
    post session_path, params: { username: "admin" }

    get project_path(@project)

    assert_response :success
    assert_select "a[href='http:/missing-host']", count: 0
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
    assert_select "details summary", text: /Create Post/
    assert_select "[data-post-cards] article[data-post-card]" do
      assert_select "span[data-post-status='draft']", text: "Draft"
      assert_select "a", text: "Details"
    end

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
      assert_select "article##{dom_id(scheduled_post)}" do
        assert_select "span[title='26/11/16(月) 16:00']", text: "予定: 4時間後"
      end
      assert_select "article##{dom_id(published_post)}" do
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
      assert_select "article##{dom_id(scheduled_post)}" do
        assert_select "span[title='26/11/16(月) 16:00']", text: "Scheduled: in 4 hours"
      end
      assert_select "article##{dom_id(published_post)}" do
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

  test "application uses JST and schedule form defaults to and saves JST" do
    assert_equal "Tokyo", Rails.application.config.time_zone
    assert_equal "Tokyo", Time.zone.name

    post_record = @project.posts.create!(author: @admin, title: "JST Schedule", body: "Scheduled in JST")
    post session_path, params: { username: "admin" }

    # 2026-12-05 06:56 UTC == 2026-12-05 15:56 JST
    travel_to Time.utc(2026, 12, 5, 6, 56, 0) do
      get project_post_path(@project, post_record, locale: :ja)
      assert_response :success
      assert_select "label", text: "投稿日時（JST）"
      assert_select "input[type='datetime-local'][name='post[scheduled_at]'][value='2026-12-05T16:05']"

      # Past JST datetime is rejected while keeping entered JST value and not showing cancel button
      patch schedule_project_post_path(@project, post_record, locale: :ja), params: { post: { scheduled_at: "2026-12-05T15:30" } }
      assert_response :unprocessable_entity
      assert_select "input[type='datetime-local'][name='post[scheduled_at]'][value='2026-12-05T15:30']"
      assert_select "button", text: "予約を取り消す", count: 0

      # Submit datetime-local value without timezone offset -> interpreted as JST
      assert_enqueued_with(job: PublishPostJob) do
        patch schedule_project_post_path(@project, post_record), params: { post: { scheduled_at: "2026-12-05T16:30" } }
      end
      assert_redirected_to project_post_path(@project, post_record)

      post_record.reload
      assert_equal "scheduled", post_record.status
      assert_equal Time.utc(2026, 12, 5, 7, 30, 0), post_record.scheduled_at.utc
      assert_equal "JST", post_record.scheduled_at.zone

      get project_post_path(@project, post_record, locale: :ja)
      assert_response :success
      assert_select "input[type='datetime-local'][name='post[scheduled_at]'][value='2026-12-05T16:30']"
      assert_select "p", text: /予約日時: 26\/12\/05\(土\) 16:30/

      get project_post_path(@project, post_record, locale: :en)
      assert_response :success
      assert_select "label", text: "Scheduled Time (JST)"
      assert_select "p", text: /Scheduled at: 26\/12\/05\(土\) 16:30/
    end
  end

  test "post detail clearly distinguishes scheduled status with relative delivery time and groups publish options" do
    account = SocialAccount.create!(external_uid: "9901", username: "team_official", access_token: "tok", connected_by: @admin)
    @project.update!(social_account: account)
    post_record = @project.posts.create!(author: @admin, title: "Launch Post", body: "Ready to ship")
    post session_path, params: { username: "admin" }

    travel_to Time.zone.local(2026, 12, 5, 15, 56, 0) do
      # Unscheduled draft shows clear unscheduled status and both publish options in one section
      get project_post_path(@project, post_record, locale: :ja)
      assert_response :success
      assert_select "section[data-publish-section]" do
        assert_select "h2", text: "X への投稿"
        assert_select "[data-schedule-status]", text: /未予約/
        assert_select "h3", text: "今すぐ投稿"
        assert_select "button", text: "今すぐ X に投稿"
        assert_select "h3", text: "予約投稿"
        assert_select "input[type='submit'][value='この日時で予約する']"
        assert_select "button", text: "予約を取り消す", count: 0
      end

      # Schedule for 16:30 JST (34 minutes later)
      patch schedule_project_post_path(@project, post_record, locale: :ja), params: { post: { scheduled_at: "2026-12-05T16:30" } }
      assert_redirected_to project_post_path(@project, post_record)

      get project_post_path(@project, post_record, locale: :ja)
      assert_response :success
      assert_select "section[data-publish-section]" do
        assert_select "[data-schedule-status]" do
          assert_select "span", text: "予約中"
          assert_select "span", text: "34分後に配信予定"
          assert_select "p", text: /26\/12\/05\(土\) 16:30/
          assert_select "button", text: "予約を取り消す"
        end
        assert_select "h3", text: "今すぐ投稿"
        assert_select "h3", text: "予約日時を変更"
        assert_select "input[type='submit'][value='予約日時を変更']"
      end

      # English locale displays scheduled status and relative time
      get project_post_path(@project, post_record, locale: :en)
      assert_response :success
      assert_select "section[data-publish-section]" do
        assert_select "h2", text: "Publish to X"
        assert_select "[data-schedule-status]" do
          assert_select "span", text: "Scheduled"
          assert_select "span", text: "Scheduled to publish in 34 mins"
          assert_select "button", text: "Cancel Schedule"
        end
        assert_select "h3", text: "Post Now"
        assert_select "button", text: "Post to X Now"
        assert_select "h3", text: "Change Schedule"
        assert_select "input[type='submit'][value='Update Schedule']"
      end

      # Failed reschedule keeps saved schedule in the status banner
      patch schedule_project_post_path(@project, post_record, locale: :ja), params: { post: { scheduled_at: "2026-12-05T15:00" } }
      assert_response :unprocessable_entity
      assert_select "[data-schedule-status]" do
        assert_select "span", text: "34分後に配信予定"
        assert_select "p", text: /26\/12\/05\(土\) 16:30/
        assert_select "button", text: "予約を取り消す"
      end
    end

    # Overdue scheduled post (e.g. worker stopped) indicates overdue awaiting delivery
    travel_to Time.zone.local(2026, 12, 5, 16, 35, 0) do
      get project_post_path(@project, post_record, locale: :ja)
      assert_response :success
      assert_select "[data-schedule-status]", text: /予定時刻を過ぎています（5分前・配信待ち）/
    end
  end

  test "projects support image upload, normalized variant delivery on index and show, validation error safety, and removal" do
    post session_path, params: { username: "admin" }

    file = Tempfile.new([ "workflow-project-", ".png" ])
    file.close
    MiniMagick.convert do |convert|
      convert.size "800x200"
      convert << "xc:#0f766e"
      convert << file.path
    end

    uploaded_image = Rack::Test::UploadedFile.new(file.path, "image/png")

    post projects_path, params: {
      project: {
        name: "Visual Campaign",
        summary: "With normalized cover",
        image: uploaded_image
      }
    }
    assert_response :redirect
    visual_project = Project.find_by!(name: "Visual Campaign")
    assert visual_project.image.attached?

    # Projects index renders image card and delivers a normalized 640x360 image
    get projects_path
    assert_response :success
    assert_select "ul.grid li", count: 2
    img_node = css_select("img[alt='Visual Campaign']").first
    assert_not_nil img_node
    get img_node["src"]
    follow_redirect! while response.redirect?
    assert_response :success
    delivered = MiniMagick::Image.read(response.body)
    assert_equal [ 640, 360 ], [ delivered.width, delivered.height ]

    # Project show renders normalized 160x160 header thumbnail
    get project_path(visual_project)
    assert_response :success
    thumb_node = css_select("header img[alt='Visual Campaign']").first
    assert_not_nil thumb_node
    get thumb_node["src"]
    follow_redirect! while response.redirect?
    assert_response :success
    delivered_thumb = MiniMagick::Image.read(response.body)
    assert_equal [ 160, 160 ], [ delivered_thumb.width, delivered_thumb.height ]

    # Invalid file upload fails validation without crashing edit form rendering
    invalid_file = Tempfile.new([ "invalid-", ".txt" ])
    invalid_file.write("not an image")
    invalid_file.rewind
    patch project_path(visual_project), params: {
      project: {
        image: Rack::Test::UploadedFile.new(invalid_file.path, "text/plain")
      }
    }
    assert_response :unprocessable_entity
    assert_select "p", text: /PNG・JPEG・WebP・GIF/

    # Removing image clears attachment
    patch project_path(visual_project), params: {
      project: {
        remove_image: "1"
      }
    }
    assert_redirected_to project_path(visual_project)
    assert_not visual_project.reload.image.attached?
  ensure
    file&.unlink
    invalid_file&.close
    invalid_file&.unlink
  end
end
