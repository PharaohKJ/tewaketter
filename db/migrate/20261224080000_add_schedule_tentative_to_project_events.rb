class AddScheduleTentativeToProjectEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :project_events, :schedule_tentative, :boolean, default: false, null: false
  end
end
