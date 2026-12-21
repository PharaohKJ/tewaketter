class AddPostReviews < ActiveRecord::Migration[8.1]
  def change
    add_column :posts, :requires_review, :boolean, null: false, default: false

    create_table :post_reviews do |t|
      t.references :post, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.integer :decision, null: false
      t.timestamps
    end
    add_index :post_reviews, [ :post_id, :user_id ], unique: true

    create_table :post_review_expirations do |t|
      t.references :post, null: false, foreign_key: true
      t.datetime :scheduled_at, null: false
      t.datetime :expired_at, null: false
      t.timestamps
    end
  end
end
