# 既存データの互換・保全は不要とし、統合後に上限を超える既存データは切り捨てる前提のマイグレーション。
class MergeProjectSummaryIntoDescription < ActiveRecord::Migration[8.1]
  MAX_DESCRIPTION_LENGTH = 2000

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

      project.update_columns(description: merged.truncate(MAX_DESCRIPTION_LENGTH, omission: ""))
    end

    remove_column :projects, :summary, :text
  end

  def down
    # 既存データは切り捨て許容のため、summary の内容復元は行わない。
    add_column :projects, :summary, :text
  end
end
