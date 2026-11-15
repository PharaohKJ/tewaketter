class AddTitleToPosts < ActiveRecord::Migration[8.0]
  def change
    add_column :posts, :title, :string, null: false, default: ""
    change_column_default :posts, :title, from: "", to: nil
  end
end
