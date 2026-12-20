class CreateChatIntegrations < ActiveRecord::Migration[8.1]
  def change
    create_table :chat_integrations do |t|
      t.references :project, null: false, foreign_key: true
      t.integer :provider, null: false
      t.text :webhook_url, null: false
      t.boolean :enabled, null: false, default: true
      t.boolean :notify_on_post_created, null: false, default: true
      t.boolean :notify_on_post_scheduled, null: false, default: true
      t.boolean :notify_on_post_published, null: false, default: true
      t.boolean :notify_on_post_failed, null: false, default: true
      t.boolean :notify_on_review_ng, null: false, default: true
      t.boolean :notify_on_review_expired, null: false, default: true
      t.datetime :last_tested_at
      t.datetime :last_notified_at
      t.text :last_error_message

      t.timestamps
    end

    add_index :chat_integrations, [ :project_id, :provider ], unique: true
  end
end
