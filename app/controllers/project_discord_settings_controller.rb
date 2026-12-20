class ProjectDiscordSettingsController < ApplicationController
  include ChatIntegrationSettings

  private

  def provider_key
    :discord
  end

  def existing_integration
    @project.discord_integration
  end

  def setting_path
    project_discord_setting_path(@project)
  end
end
