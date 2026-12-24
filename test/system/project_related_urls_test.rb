require "test_helper"

class ProjectRelatedUrlsSystemTest < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    @user = User.create!(x_uid: "mock:admin", username: "admin", name: "Admin")

    visit login_path(locale: :ja)
    fill_in "username", with: "admin"
    find("input[type=submit]").click
    assert_text "@admin としてログインしました（モック）。"
  end

  test "admin can add, edit, and remove multiple labeled related URLs" do
    visit new_project_path(locale: :ja)
    fill_in "プロジェクト名", with: "Tewaketter 公式広報"

    within("[data-controller='related-urls']") do
      rows = all("[data-related-urls-target='row']")
      assert_equal 1, rows.size
      within(rows[0]) do
        fill_in "ラベル", with: "メインページ"
        fill_in "URL", with: "https://tewaketter.com"
      end

      click_button "＋ 関連URLを追加"
      rows = all("[data-related-urls-target='row']")
      assert_equal 2, rows.size
      within(rows[1]) do
        fill_in "ラベル", with: "参加登録"
        fill_in "URL", with: "https://tewaketter.com/register"
      end
    end

    click_button "プロジェクトを作成"
    assert_text "プロジェクトを作成しました。"

    within("[data-project-related-urls]") do
      assert_text "メインページ:"
      assert_link "https://tewaketter.com", href: "https://tewaketter.com"
      assert_text "参加登録:"
      assert_link "https://tewaketter.com/register", href: "https://tewaketter.com/register"
    end

    project = Project.find_by!(name: "Tewaketter 公式広報")
    visit edit_project_path(project, locale: :ja)

    within("[data-controller='related-urls']") do
      rows = all("[data-related-urls-target='row']")
      assert_equal 2, rows.size

      within(rows[0]) do
        fill_in "ラベル", with: "公式サイト"
      end

      within(rows[1]) do
        click_button "削除"
      end

      click_button "＋ 関連URLを追加"
      visible_rows = all("[data-related-urls-target='row']", visible: true)
      assert_equal 2, visible_rows.size
      within(visible_rows[1]) do
        fill_in "ラベル", with: "公式ブログ"
        fill_in "URL", with: "https://blog.tewaketter.com"
      end
    end

    click_button "変更を保存"
    assert_text "プロジェクト情報を更新しました。"

    within("[data-project-related-urls]") do
      assert_text "公式サイト:"
      assert_link "https://tewaketter.com", href: "https://tewaketter.com"
      assert_text "公式ブログ:"
      assert_link "https://blog.tewaketter.com", href: "https://blog.tewaketter.com"
      assert_no_text "参加登録:"
    end
  end

  test "removing a saved row with an invalid edited URL does not block form submission" do
    project = Project.create!(
      name: "削除テストプロジェクト",
      creator: @user,
      related_urls_attributes: [
        { label: "残すURL", url: "https://tewaketter.com/keep" },
        { label: "消すURL", url: "https://tewaketter.com/remove" }
      ]
    )

    visit edit_project_path(project, locale: :ja)

    within("[data-controller='related-urls']") do
      rows = all("[data-related-urls-target='row']")
      assert_equal 2, rows.size

      within(rows[1]) do
        fill_in "URL", with: "not-a-valid-url"
        click_button "削除"
      end
    end

    click_button "変更を保存"
    assert_text "プロジェクト情報を更新しました。"

    within("[data-project-related-urls]") do
      assert_text "残すURL:"
      assert_link "https://tewaketter.com/keep", href: "https://tewaketter.com/keep"
      assert_no_text "消すURL:"
    end
  end

  private

  def after_teardown
    page.driver.quit
    super
  end
end
