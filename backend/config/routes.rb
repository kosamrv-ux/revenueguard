# frozen_string_literal: true

Rails.application.routes.draw do
  # Health check (no auth required — used by ECS/ALB)
  get "/health", to: "health#show"
  get "/health/ready", to: "health#ready"

  # Authentication (Devise + JWT)
  devise_for :users,
    path: "auth",
    path_names: {
      sign_in: "sign_in",
      sign_out: "sign_out",
      registration: "register"
    },
    controllers: {
      sessions: "auth/sessions",
      registrations: "auth/registrations",
      passwords: "auth/passwords"
    }

  post "/auth/refresh", to: "auth/tokens#refresh"

  # Webhooks (no JWT auth — HMAC validated per-provider)
  namespace :webhooks do
    post :stripe, to: "stripe#receive"
    post :chargebee, to: "chargebee#receive"
  end

  # API v1
  namespace :api do
    namespace :v1 do
      resources :organizations, only: %i[show update] do
        # Organization members
        resources :members, only: %i[index create destroy], controller: "organizations/members"

        # Revenue streams
        resources :revenue_streams, only: %i[index show create update destroy]

        # Billing records
        resources :billing_records, only: %i[index show] do
          collection do
            post :audit
          end
        end

        # Anomaly detections
        resources :anomalies, only: %i[index show] do
          member do
            patch :acknowledge
            patch :mark_false_positive
          end
        end

        # Alerts
        resources :alerts, only: %i[index show] do
          member do
            post :resolve
          end
        end

        # Audit reports
        resources :audit_reports, only: %i[index show create]

        # Dashboards (read-heavy, ClickHouse-backed)
        namespace :dashboards do
          get :executive
          get :revenue_waterfall
          get :cohort_retention
          get :anomaly_summary
        end
      end
    end
  end
end
