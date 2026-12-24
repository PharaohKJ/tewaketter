Rails.application.routes.draw do
  root "sessions#new"
  get "login", to: "sessions#new", as: :login
  resource :session, only: %i[create destroy]
  get "auth/twitter2/callback", to: "sessions#callback"
  get "auth/failure", to: "sessions#failure"

  get "up" => "rails/health#show", as: :rails_health_check
  resources :projects, only: %i[index new create show edit update] do
    resource :social_account, only: :destroy, controller: "project_social_accounts"
    resource :discord_setting, only: %i[show update destroy], controller: "project_discord_settings" do
      post :test
    end
    resource :slack_setting, only: %i[show update destroy], controller: "project_slack_settings" do
      post :test
    end
    resource :draft_assistant, only: [], controller: "draft_assistants" do
      post :generate
      post :proofread
      post :regenerate
    end
    resources :album_images, only: %i[index create edit update destroy]
    resources :events, controller: "project_events", only: %i[index new create edit update destroy]
    resources :posts, only: %i[create show update destroy] do
      resource :review, only: :create, controller: "post_reviews"
      member do
        post :publish
        patch :schedule
        delete :schedule, action: :cancel_schedule
      end
    end
    resources :invitations, only: %i[new create destroy]
  end
  post "projects/:project_id/posts/:post_id/proofreadings", to: "proofreadings#create", as: :project_post_proofreadings
  post "projects/:project_id/posts/:post_id/proofreadings/:proofreading_id/apply", to: "proofreadings#apply", as: :project_post_apply_proofreading
  get "invites/:token", to: "invitations#show", as: :invite
  post "invites/:token/accept", to: "invitations#accept", as: :accept_invite
end
