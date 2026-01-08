# frozen_string_literal: true

module Api
  module V1
    module Dashboards
      # GET /api/v1/organizations/:organization_id/dashboards/forecast
      #
      # Returns a short-term MRR forecast (up to 6 months) with confidence
      # intervals, plus churn risk and billing health signals for the org.
      class ForecastsController < BaseController
        before_action :authorize_organization!

        def show
          org = Current.organization

          forecast_result = RevenueForecaster.new(
            organization: org,
            horizon_months: horizon_months_param,
            alpha: params[:alpha]&.to_f || 0.3,
            beta: params[:beta]&.to_f || 0.1
          ).call

          churn_result = ChurnRiskCalculator.call(organization: org)

          render json: {
            data: {
              forecast: forecast_result.forecast.map(&:to_h),
              churn_risk: {
                score: churn_result.risk_score,
                tier: churn_result.risk_tier,
                signals: churn_result.signals
              },
              model_params: forecast_result.model_params,
              history_months_used: forecast_result.history_months_used
            },
            meta: {
              organization_id: org.id,
              horizon_months: horizon_months_param,
              generated_at: Time.current.iso8601
            }
          }
        end

        private

        def horizon_months_param
          [[params[:horizon_months].to_i, 1].max, 6].min
        end
      end
    end
  end
end
