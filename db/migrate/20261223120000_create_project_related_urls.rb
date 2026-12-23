class CreateProjectRelatedUrls < ActiveRecord::Migration[8.1]
  class MigrationProject < ApplicationRecord
    self.table_name = "projects"
  end

  class MigrationProjectRelatedUrl < ApplicationRecord
    self.table_name = "project_related_urls"
  end

  def up
    create_table :project_related_urls do |t|
      t.references :project, null: false, foreign_key: true
      t.string :label, null: false
      t.string :url, null: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    add_index :project_related_urls, [ :project_id, :position ]

    MigrationProject.reset_column_information
    MigrationProjectRelatedUrl.reset_column_information

    MigrationProject.where.not(related_url: [ nil, "" ]).find_each do |project|
      url = project.related_url.to_s.strip
      next if url.blank?

      MigrationProjectRelatedUrl.create!(
        project_id: project.id,
        label: "関連URL",
        url: url,
        position: 0
      )
    end

    remove_column :projects, :related_url, :string
  end

  def down
    add_column :projects, :related_url, :string

    MigrationProject.reset_column_information
    MigrationProjectRelatedUrl.reset_column_information

    MigrationProjectRelatedUrl.order(:project_id, :position, :id).find_each do |entry|
      project = MigrationProject.find_by(id: entry.project_id)
      next unless project && project.related_url.blank?

      project.update_columns(related_url: entry.url)
    end

    drop_table :project_related_urls
  end
end
