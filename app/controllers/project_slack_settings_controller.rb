class ProjectSlackSettingsController < ApplicationController
  include ChatIntegrationSettings

  private

  def provider_key
    :slack
  end

  def existing_integration
    @project.slack_integration
  end

  def setting_path
    project_slack_setting_path(@project)
  end
end
