class CreatePostVersions < ActiveRecord::Migration[8.0]
  def change
    create_table :post_versions do |t|
      t.references :post, null: false, foreign_key: true
      t.references :editor, null: false, foreign_key: { to_table: :users }
      t.integer :version_number, null: false
      t.string :editor_name, null: false
      t.string :title, null: false
      t.text :body, null: false

      t.datetime :created_at, null: false
    end

    add_index :post_versions, [ :post_id, :version_number ], unique: true
  end
end
