class AddDetailsToProjects < ActiveRecord::Migration[8.0]
  def change
    add_column :projects, :summary, :text
    add_column :projects, :related_url, :string
    add_column :projects, :hashtags, :text
  end
end
