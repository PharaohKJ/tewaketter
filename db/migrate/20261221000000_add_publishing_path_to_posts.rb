class AddPublishingPathToPosts < ActiveRecord::Migration[8.1]
  def change
    add_column :posts, :publishing_path, :string
  end
end
