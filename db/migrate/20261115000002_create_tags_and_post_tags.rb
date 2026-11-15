class CreateTagsAndPostTags < ActiveRecord::Migration[8.0]
  def change
    create_table :tags do |t|
      t.references :project, null: false, foreign_key: true
      t.string :name, null: false

      t.timestamps
    end

    add_index :tags, [ :project_id, :name ], unique: true

    create_table :post_tags do |t|
      t.references :post, null: false, foreign_key: true
      t.references :tag, null: false, foreign_key: true

      t.timestamps
    end

    add_index :post_tags, [ :post_id, :tag_id ], unique: true
  end
end
