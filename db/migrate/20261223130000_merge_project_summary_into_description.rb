class MergeProjectSummaryIntoDescription < ActiveRecord::Migration[8.1]
  class MigrationProject < ApplicationRecord
    self.table_name = "projects"
  end

  def up
    MigrationProject.reset_column_information

    MigrationProject.where.not(summary: [ nil, "" ]).find_each do |project|
      summary_text = project.summary.to_s.strip
      next if summary_text.blank?

      description_text = project.description.to_s.strip
      merged = if description_text.blank?
        summary_text
      elsif description_text == summary_text || description_text.start_with?("#{summary_text}\n")
        description_text
      else
        "#{summary_text}\n#{description_text}"
      end

      project.update_columns(description: merged)
    end

    remove_column :projects, :summary, :text
  end

  def down
    add_column :projects, :summary, :text
  end
end
