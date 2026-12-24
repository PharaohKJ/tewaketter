# 既存データ（publishing_path 未設定の非下書き投稿）の互換・保全は不要とし、切り捨ててよい前提のマイグレーション。
class DiscardLegacyPostsWithoutPublishingPath < ActiveRecord::Migration[8.1]
  def up
    legacy_post_ids = select_values("SELECT id FROM posts WHERE status != 0 AND publishing_path IS NULL")
    return if legacy_post_ids.empty?

    id_list = legacy_post_ids.map(&:to_i).join(",")
    execute("DELETE FROM active_storage_attachments WHERE record_type = 'Post' AND record_id IN (#{id_list})")
    execute("DELETE FROM post_versions WHERE post_id IN (#{id_list})")
    execute("DELETE FROM post_tags WHERE post_id IN (#{id_list})")
    execute("DELETE FROM post_reviews WHERE post_id IN (#{id_list})")
    execute("DELETE FROM post_review_expirations WHERE post_id IN (#{id_list})")
    execute("DELETE FROM proofreadings WHERE post_id IN (#{id_list})")
    execute("DELETE FROM posts WHERE id IN (#{id_list})")
  end

  def down
    # 既存データは切り捨て許容のため、削除済みレコードの復元は行わない。
  end
end
