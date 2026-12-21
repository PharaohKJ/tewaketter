class CreateAlbumImages < ActiveRecord::Migration[8.1]
  def change
    create_table :album_images do |t|
      t.references :project, null: false, foreign_key: true
      t.string :title, null: false
      t.string :thumbnail_status, null: false, default: "pending"
      t.string :thumbnail_generation, null: false
      t.timestamps
    end
  end
end
