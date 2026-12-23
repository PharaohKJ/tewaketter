class AddHashtagsToProjectEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :project_events, :hashtags, :text
  end
end
