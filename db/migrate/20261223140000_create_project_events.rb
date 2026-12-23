class CreateProjectEvents < ActiveRecord::Migration[8.1]
  class MigrationProject < ApplicationRecord
    self.table_name = "projects"
  end

  class MigrationProjectEvent < ApplicationRecord
    self.table_name = "project_events"
  end

  def up
    create_table :project_events do |t|
      t.references :project, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.datetime :starts_at
      t.datetime :ends_at
      t.string :venue
      t.string :organizer
      t.string :audience
      t.string :url
      t.timestamps
    end

    add_index :project_events, [ :project_id, :starts_at ]

    MigrationProject.reset_column_information
    MigrationProjectEvent.reset_column_information

    MigrationProject.find_each do |project|
      has_event_details = project.starts_at.present? ||
        project.ends_at.present? ||
        project.venue.present? ||
        project.organizer.present? ||
        project.audience.present?
      next unless has_event_details

      MigrationProjectEvent.create!(
        project_id: project.id,
        name: project.name.to_s.strip.truncate(200, omission: ""),
        starts_at: project.starts_at,
        ends_at: project.ends_at,
        venue: project.venue.to_s.strip.presence,
        organizer: project.organizer.to_s.strip.presence,
        audience: project.audience.to_s.strip.presence
      )
    end

    remove_column :projects, :starts_at, :datetime
    remove_column :projects, :ends_at, :datetime
    remove_column :projects, :venue, :string
    remove_column :projects, :organizer, :string
    remove_column :projects, :audience, :string
  end

  def down
    add_column :projects, :starts_at, :datetime
    add_column :projects, :ends_at, :datetime
    add_column :projects, :venue, :string
    add_column :projects, :organizer, :string
    add_column :projects, :audience, :string

    MigrationProject.reset_column_information
    MigrationProjectEvent.reset_column_information

    MigrationProjectEvent.order(:project_id, :starts_at, :id).find_each do |event|
      project = MigrationProject.find_by(id: event.project_id)
      next unless project
      next if project.starts_at.present? || project.ends_at.present? || project.venue.present? || project.organizer.present? || project.audience.present?

      project.update_columns(
        starts_at: event.starts_at,
        ends_at: event.ends_at,
        venue: event.venue,
        organizer: event.organizer,
        audience: event.audience
      )
    end

    drop_table :project_events
  end
end
