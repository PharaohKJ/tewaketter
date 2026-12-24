# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_24_083000) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "album_images", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "title", null: false
    t.string "thumbnail_status", default: "pending", null: false
    t.string "thumbnail_generation", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id"], name: "index_album_images_on_project_id"
  end

  create_table "chat_integrations", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "provider", null: false
    t.text "webhook_url", null: false
    t.boolean "enabled", default: true, null: false
    t.boolean "notify_on_post_created", default: true, null: false
    t.boolean "notify_on_post_scheduled", default: true, null: false
    t.boolean "notify_on_post_published", default: true, null: false
    t.boolean "notify_on_post_failed", default: true, null: false
    t.boolean "notify_on_review_ng", default: true, null: false
    t.boolean "notify_on_review_expired", default: true, null: false
    t.datetime "last_tested_at"
    t.datetime "last_notified_at"
    t.text "last_error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "provider"], name: "index_chat_integrations_on_project_id_and_provider", unique: true
    t.index ["project_id"], name: "index_chat_integrations_on_project_id"
  end

  create_table "invitations", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "inviter_id", null: false
    t.string "token", null: false
    t.integer "role", default: 1, null: false
    t.string "invitee_username"
    t.datetime "expires_at", null: false
    t.datetime "accepted_at"
    t.integer "accepted_by_id"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["accepted_by_id"], name: "index_invitations_on_accepted_by_id"
    t.index ["inviter_id"], name: "index_invitations_on_inviter_id"
    t.index ["project_id"], name: "index_invitations_on_project_id"
    t.index ["token"], name: "index_invitations_on_token", unique: true
  end

  create_table "memberships", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "user_id", null: false
    t.integer "role", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "user_id"], name: "index_memberships_on_project_id_and_user_id", unique: true
    t.index ["project_id"], name: "index_memberships_on_project_id"
    t.index ["user_id"], name: "index_memberships_on_user_id"
  end

  create_table "post_review_expirations", force: :cascade do |t|
    t.integer "post_id", null: false
    t.datetime "scheduled_at", null: false
    t.datetime "expired_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["post_id"], name: "index_post_review_expirations_on_post_id"
  end

  create_table "post_reviews", force: :cascade do |t|
    t.integer "post_id", null: false
    t.integer "user_id", null: false
    t.integer "decision", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["post_id", "user_id"], name: "index_post_reviews_on_post_id_and_user_id", unique: true
    t.index ["post_id"], name: "index_post_reviews_on_post_id"
    t.index ["user_id"], name: "index_post_reviews_on_user_id"
  end

  create_table "post_tags", force: :cascade do |t|
    t.integer "post_id", null: false
    t.integer "tag_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["post_id", "tag_id"], name: "index_post_tags_on_post_id_and_tag_id", unique: true
    t.index ["post_id"], name: "index_post_tags_on_post_id"
    t.index ["tag_id"], name: "index_post_tags_on_tag_id"
  end

  create_table "post_versions", force: :cascade do |t|
    t.integer "post_id", null: false
    t.integer "editor_id", null: false
    t.integer "version_number", null: false
    t.string "editor_name", null: false
    t.string "title", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.index ["editor_id"], name: "index_post_versions_on_editor_id"
    t.index ["post_id", "version_number"], name: "index_post_versions_on_post_id_and_version_number", unique: true
    t.index ["post_id"], name: "index_post_versions_on_post_id"
  end

  create_table "posts", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "author_id", null: false
    t.integer "assignee_id"
    t.integer "publisher_id"
    t.text "body", null: false
    t.integer "status", default: 0, null: false
    t.datetime "scheduled_at"
    t.datetime "posted_at"
    t.string "external_post_id"
    t.string "external_post_url"
    t.string "error_code"
    t.text "error_message"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "title", null: false
    t.boolean "requires_review", default: false, null: false
    t.string "publishing_path"
    t.index ["assignee_id"], name: "index_posts_on_assignee_id"
    t.index ["author_id"], name: "index_posts_on_author_id"
    t.index ["project_id", "status"], name: "index_posts_on_project_id_and_status"
    t.index ["project_id"], name: "index_posts_on_project_id"
    t.index ["publisher_id"], name: "index_posts_on_publisher_id"
    t.index ["status", "scheduled_at"], name: "index_posts_on_status_and_scheduled_at"
  end

  create_table "project_events", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "name", null: false
    t.text "description"
    t.datetime "starts_at"
    t.datetime "ends_at"
    t.string "venue"
    t.string "organizer"
    t.string "audience"
    t.string "url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "schedule_tentative", default: false, null: false
    t.text "hashtags"
    t.index ["project_id", "starts_at"], name: "index_project_events_on_project_id_and_starts_at"
    t.index ["project_id"], name: "index_project_events_on_project_id"
  end

  create_table "project_related_urls", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "label", null: false
    t.string "url", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "position"], name: "index_project_related_urls_on_project_id_and_position"
    t.index ["project_id"], name: "index_project_related_urls_on_project_id"
  end

  create_table "projects", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.integer "creator_id", null: false
    t.integer "social_account_id"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "hashtags"
    t.index ["creator_id"], name: "index_projects_on_creator_id"
    t.index ["social_account_id"], name: "index_projects_on_social_account_id"
  end

  create_table "proofreadings", force: :cascade do |t|
    t.integer "post_id", null: false
    t.integer "requester_id", null: false
    t.integer "mode", default: 1, null: false
    t.text "instruction"
    t.text "source_body", null: false
    t.text "suggested_body"
    t.text "explanation"
    t.integer "status", default: 0, null: false
    t.string "ai_model"
    t.text "error_message"
    t.datetime "applied_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["post_id"], name: "index_proofreadings_on_post_id"
    t.index ["requester_id"], name: "index_proofreadings_on_requester_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "social_accounts", force: :cascade do |t|
    t.integer "provider", default: 0, null: false
    t.string "external_uid", null: false
    t.string "username", null: false
    t.string "name"
    t.string "avatar_url"
    t.text "access_token"
    t.text "refresh_token"
    t.datetime "token_expires_at"
    t.integer "connected_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["connected_by_id"], name: "index_social_accounts_on_connected_by_id"
    t.index ["provider", "external_uid"], name: "index_social_accounts_on_provider_and_external_uid", unique: true
  end

  create_table "tags", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "name"], name: "index_tags_on_project_id_and_name", unique: true
    t.index ["project_id"], name: "index_tags_on_project_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "x_uid", null: false
    t.string "username", null: false
    t.string "name", null: false
    t.string "avatar_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["x_uid"], name: "index_users_on_x_uid", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "album_images", "projects"
  add_foreign_key "chat_integrations", "projects"
  add_foreign_key "invitations", "projects"
  add_foreign_key "invitations", "users", column: "accepted_by_id"
  add_foreign_key "invitations", "users", column: "inviter_id"
  add_foreign_key "memberships", "projects"
  add_foreign_key "memberships", "users"
  add_foreign_key "post_review_expirations", "posts"
  add_foreign_key "post_reviews", "posts"
  add_foreign_key "post_reviews", "users"
  add_foreign_key "post_tags", "posts"
  add_foreign_key "post_tags", "tags"
  add_foreign_key "post_versions", "posts"
  add_foreign_key "post_versions", "users", column: "editor_id"
  add_foreign_key "posts", "projects"
  add_foreign_key "posts", "users", column: "assignee_id"
  add_foreign_key "posts", "users", column: "author_id"
  add_foreign_key "posts", "users", column: "publisher_id"
  add_foreign_key "project_events", "projects"
  add_foreign_key "project_related_urls", "projects"
  add_foreign_key "projects", "social_accounts"
  add_foreign_key "projects", "users", column: "creator_id"
  add_foreign_key "proofreadings", "posts"
  add_foreign_key "proofreadings", "users", column: "requester_id"
  add_foreign_key "sessions", "users"
  add_foreign_key "social_accounts", "users", column: "connected_by_id"
  add_foreign_key "tags", "projects"
end
