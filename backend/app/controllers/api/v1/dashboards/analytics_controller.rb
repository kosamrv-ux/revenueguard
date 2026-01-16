# frozen_string_literal: true

module Api
  module V1
    module Dashboards
      # ClickHouse-backed analytics endpoints for time-series revenue data.
      # Results are cached for 5 minutes to avoid hammering ClickHouse.
      class AnalyticsController < BaseController
        before_action :authorize_organization!

        # GET /api/v1/organizations/:id/dashboards/analytics/monthly_revenue
        def monthly_revenue
          data = cached("monthly_revenue:#{org.id}:#{months}") do
            ClickhouseAnalytics.monthly_revenue_by_stream(
              organization_id: org.id,
              months: months
            )
          end
          render json: { data: data, meta: { months: months, organization_id: org.id } }
        end

        # GET /api/v1/organizations/:id/dashboards/analytics/anomaly_rate
        def anomaly_rate
          data = cached("anomaly_rate:#{org.id}:#{weeks}") do
            ClickhouseAnalytics.anomaly_rate_over_time(
              organization_id: org.id,
              weeks: weeks
            )
          end
          render json: { data: data, meta: { weeks: weeks } }
        end

        # GET /api/v1/organizations/:id/dashboards/analytics/top_streams
        def top_streams
          data = cached("top_streams:#{org.id}") do
            ClickhouseAnalytics.top_streams_by_mrr(organization_id: org.id)
          end
          render json: { data: data }
        end

        # GET /api/v1/organizations/:id/dashboards/analytics/payment_failure_heatmap
        def payment_failure_heatmap
          data = cached("failure_heatmap:#{org.id}") do
            ClickhouseAnalytics.payment_failure_heatmap(organization_id: org.id)
          end
          render json: { data: data }
        end

        private

        def org = Current.organization

        def months = [[params[:months].to_i, 1].max, 24].min.then { |m| m.positive? ? m : 12 }

        def weeks = [[params[:weeks].to_i, 1].max, 52].min.then { |w| w.positive? ? w : 12 }

        def cached(key, &block)
          Rails.cache.fetch("analytics:#{key}", expires_in: 5.minutes, &block)
        end
      end
    end
  end
end
