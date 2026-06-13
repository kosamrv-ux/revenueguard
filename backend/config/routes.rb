# frozen_string_literal: true

Rails.application.routes.draw do
  # Internal metrics endpoint (not exposed on public ALB)
  get "/metrics", to: "metrics#show"

  # Health check (no auth required — used by ECS/ALB)
  get "/health",       to: "health#show"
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
    post :stripe,    to: "stripe#receive"
    post :chargebee, to: "chargebee#receive"
  end

  # SAML SSO
  scope "/auth/saml" do
    get  ":org/init",     to: "auth/saml#init"
    post ":org/callback", to: "auth/saml#callback"
    get  ":org/metadata", to: "auth/saml#metadata"
  end

  # API v2
  namespace :api do
    namespace :v2 do
      resources :organizations, only: [] do
        resources :anomalies, only: %i[index show] do
          member do
            patch :acknowledge
            patch :mark_false_positive
          end
        end
        resources :billing_records, only: %i[index show]
        resources :revenue_streams,  only: %i[index show create update destroy]
        resources :alerts,           only: %i[index show] do
          member { post :resolve }
        end
        resources :audit_reports, only: %i[index show create]
        namespace :dashboards do
          get :executive
          get :revenue_waterfall
          get :cohort_retention
          get :anomaly_summary
          get :forecast
        end
      end
    end
  end

  # API v1
  namespace :api do
    namespace :v1 do
      resources :organizations, only: %i[show update] do
        # Organization members
        resources :members, only: %i[index create destroy], controller: "organizations/members"

        # Revenue streams (with bulk import)
        resources :revenue_streams, only: %i[index show create update destroy] do
          collection do
            post :import
          end
        end

        # Billing records
        resources :billing_records, only: %i[index show] do
          collection do
            post :audit
          end
        end

        # Billing reconciliation (async — returns audit report ID)
        resources :reconciliations, only: %i[create show]

        # Churn risk
        resource :churn_risk, only: :show, controller: "churn_risks" do
          collection do
            get :streams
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

        # Enterprise: API keys
        resources :api_keys, only: %i[index show create destroy] do
          member do
            post :rotate
          end
        end

        # Enterprise: webhook endpoints
        resources :webhook_endpoints, only: %i[index show create update destroy] do
          member do
            post :disable
            post :enable
            post :test
          end
        end

        # Enterprise: audit log viewer
        resources :audit_logs, only: %i[index show]

        # Workspaces
        resources :workspaces, only: %i[index show create update destroy] do
          member do
            post :archive
          end
        end

        # Dashboards (read-heavy, ClickHouse-backed)
        namespace :dashboards do
          get :executive
          get :revenue_waterfall
          get :cohort_retention
          get :anomaly_summary
          get :forecast

          # ClickHouse analytics
          namespace :analytics do
            get :monthly_revenue
            get :anomaly_rate
            get :top_streams
            get :payment_failure_heatmap
          end
        end
      end
    end
  end
end
