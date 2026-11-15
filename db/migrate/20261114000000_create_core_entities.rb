class CreateCoreEntities < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :x_uid, null: false
      t.string :username, null: false
      t.string :name, null: false
      t.string :avatar_url
      t.timestamps
    end
    add_index :users, :x_uid, unique: true

    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :ip_address
      t.string :user_agent
      t.timestamps
    end

    create_table :social_accounts do |t|
      t.integer :provider, null: false, default: 0
      t.string :external_uid, null: false
      t.string :username, null: false
      t.string :name
      t.string :avatar_url
      t.text :access_token
      t.text :refresh_token
      t.datetime :token_expires_at
      t.references :connected_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :social_accounts, [ :provider, :external_uid ], unique: true

    create_table :projects do |t|
      t.string :name, null: false
      t.text :description
      t.references :creator, null: false, foreign_key: { to_table: :users }
      t.references :social_account, foreign_key: true
      t.datetime :archived_at
      t.timestamps
    end

    create_table :memberships do |t|
      t.references :project, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.integer :role, null: false, default: 1
      t.timestamps
    end
    add_index :memberships, [ :project_id, :user_id ], unique: true

    create_table :invitations do |t|
      t.references :project, null: false, foreign_key: true
      t.references :inviter, null: false, foreign_key: { to_table: :users }
      t.string :token, null: false
      t.integer :role, null: false, default: 1
      t.string :invitee_username
      t.datetime :expires_at, null: false
      t.datetime :accepted_at
      t.references :accepted_by, foreign_key: { to_table: :users }
      t.datetime :revoked_at
      t.timestamps
    end
    add_index :invitations, :token, unique: true

    create_table :posts do |t|
      t.references :project, null: false, foreign_key: true
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.references :assignee, foreign_key: { to_table: :users }
      t.references :publisher, foreign_key: { to_table: :users }
      t.text :body, null: false
      t.integer :status, null: false, default: 0
      t.datetime :scheduled_at
      t.datetime :posted_at
      t.string :external_post_id
      t.string :external_post_url
      t.string :error_code
      t.text :error_message
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end
    add_index :posts, [ :project_id, :status ]
    add_index :posts, [ :status, :scheduled_at ]

    create_table :proofreadings do |t|
      t.references :post, null: false, foreign_key: true
      t.references :requester, null: false, foreign_key: { to_table: :users }
      t.integer :mode, null: false, default: 1
      t.text :instruction
      t.text :source_body, null: false
      t.text :suggested_body
      t.text :explanation
      t.integer :status, null: false, default: 0
      t.string :ai_model
      t.text :error_message
      t.datetime :applied_at
      t.timestamps
    end
  end
end
