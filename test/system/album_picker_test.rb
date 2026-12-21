require "test_helper"
require_relative "../support/album_image_test_helper"
require "tempfile"

class AlbumPickerTest < ActionDispatch::SystemTestCase
  include AlbumImageTestHelper
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1000 ]

  setup do
    ActionCable.server.restart
    @old_cable_config = ActionCable.server.config.cable
    ActionCable.server.config.cable = { "adapter" => "async" }
    @user = User.create!(x_uid: "mock:album_browser", username: "album_browser", name: "Album")
    @project = Project.create!(name: "Album", creator: @user)
    project_url = project_path(@project, locale: :ja)
    visit login_path(return_to: project_url)
    fill_in "username", with: "album_browser"
    find("input[type=submit]").click
    assert_current_path project_url
    assert_selector "turbo-cable-stream-source[connected]", minimum: 2, visible: :all
    find("[data-draft-composer] summary").click
    fill_in "post_title", with: "作成中のタイトル"
    fill_in "post_body", with: "作成中の本文"
  end

  test "album upload and finished thumbnail reach the composer without losing inputs" do
    Tempfile.create([ "album-upload", ".png" ], Rails.root.join("tmp"), binmode: true) do |file|
      file.write(png_bytes)
      file.flush
      album_window = window_opened_by { click_link "画像アルバムを開く", match: :first }
      within_window album_window do
        assert_text "画像アルバム"
        fill_in "名前", with: "猫"
        attach_file "画像（PNG、JPEG、WEBP、GIF、5MB以下）", file.path
        click_button "追加"
        assert_text "画像を追加しました。"
      end
    end

    image = @project.album_images.find_by!(title: "猫")
    assert_selector "#picker_album_image_#{image.id}", text: "サムネイルを生成中です。"
    check "select_album_image_#{image.id}"
    AlbumImageThumbnailJob.perform_now(image.id, image.thumbnail_generation)
    assert_selector "#thumbnail_album_image_#{image.id} img"
    assert_checked_field "select_album_image_#{image.id}"
    assert_equal "作成中の本文", find("#post_body").value
    click_button "投稿を作成"
    assert_text "下書きを作成しました。"
    assert_equal [ image.image.blob.id ], @project.posts.last.images.map(&:blob_id)
  end

  test "replacing or deleting a selected image warns without silently changing selection" do
    image = create_album_image(@project)
    assert_selector "#picker_album_image_#{image.id}"
    check "select_album_image_#{image.id}"
    image.update!(image: { io: StringIO.new(png_bytes), filename: "new.png", content_type: "image/png" })
    assert_text "選択した画像が変更または削除されました。"
    assert_checked_field "select_album_image_#{image.id}"
    uncheck "select_album_image_#{image.id}"
    assert_no_text "選択した画像が変更または削除されました。"
    check "select_album_image_#{image.id}"
    assert_equal "#{image.id}:#{image.reload.image.blob.id}", find("#select_album_image_#{image.id}").value
    image.destroy!
    assert_text "選択した画像が変更または削除されました。"
    assert_checked_field "select_album_image_#{image.id}"
    uncheck "select_album_image_#{image.id}"
    assert_no_selector "#picker_album_image_#{image.id}"
    assert_equal "作成中のタイトル", find("#post_title").value
  end

  test "album reports an oversized image as soon as it is selected" do
    album_window = window_opened_by { click_link "画像アルバムを開く", match: :first }
    within_window album_window do
      Tempfile.create([ "large-image", ".png" ], Rails.root.join("tmp"), binmode: true) do |file|
        file.truncate(5.megabytes + 1)
        attach_file "画像（PNG、JPEG、WEBP、GIF、5MB以下）", file.path
        assert_text "画像は1枚につき5MB以下にしてください。"
        assert_not find("#album_image_image").evaluate_script("this.checkValidity()")
      end
    end
  end

  private

  def after_teardown
    page.driver.quit
    ActionCable.server.restart
    ActionCable.server.config.cable = @old_cable_config
    super
  end
end
