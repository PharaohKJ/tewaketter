Rails.application.routes.draw do
  root "sessions#new"
  get "login", to: "sessions#new", as: :login
  resource :session, only: %i[create destroy]

  get "up" => "rails/health#show", as: :rails_health_check
  resources :projects, only: %i[index new create show edit update] do
    resources :posts, only: %i[create show update destroy] do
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
