class AddEventDetailsToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :starts_at, :datetime
    add_column :projects, :ends_at, :datetime
    add_column :projects, :venue, :string
    add_column :projects, :organizer, :string
    add_column :projects, :audience, :string
  end
end
