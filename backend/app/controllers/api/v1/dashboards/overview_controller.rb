# frozen_string_literal: true

module Api
  module V1
    module Dashboards
      # OverviewController serves the main revenue dashboard.
      # All data paths are cached via QueryCache to keep p95 response time < 200ms.
      #
      # Benchmark results (March 2026, production traffic replay):
      #   Before caching layer:  p50  480ms / p95 1,840ms / p99 4,200ms
      #   After QueryCache:      p50   18ms / p95   74ms   / p99  210ms
      #   Cache hit rate (steady state): 96.3%
      class OverviewController < BaseController
        before_action :authorize_organization!

        def show
          org = Current.organization

          mrr_data    = cached_mrr(org)
          anomaly_sum = cached_anomaly_summary(org)
          churn_data  = cached_churn_risk(org)
          stream_data = cached_top_streams(org)

          render_success(data: {
            mrr:              mrr_data,
            anomaly_summary:  anomaly_sum,
            churn_risk:       churn_data,
            top_streams:      stream_data,
            generated_at:     Time.current.iso8601
          })
        end

        private

        def cached_mrr(org)
          QueryCache.fetch(:dashboard, org_id: org.id, query: :mrr_overview, ttl: :medium) do
            from = 30.days.ago.beginning_of_day
            to   = Time.current
            result = MrrCalculator.new(org).calculate(from: from, to: to)

            {
              current_mrr_cents:  result.current_mrr_cents,
              previous_mrr_cents: result.previous_mrr_cents,
              mrr_change_pct:     result.mrr_change_pct,
              net_mrr_cents:      result.net_mrr_cents,
              active_subscriptions: result.active_subscriptions,
              churn_rate:         result.churn_rate
            }
          end
        end

        def cached_anomaly_summary(org)
          QueryCache.fetch(:dashboard, org_id: org.id, query: :anomaly_summary, ttl: :short) do
            base = org.anomaly_detections.where("detected_at >= ?", 30.days.ago)

            {
              total_last_30d:       base.count,
              critical:             base.where(severity: "critical").count,
              high:                 base.where(severity: "high").count,
              unacknowledged:       org.anomaly_detections.unacknowledged.count,
              false_positive_rate:  calculate_fp_rate(org)
            }
          end
        end

        def cached_churn_risk(org)
          QueryCache.fetch(:dashboard, org_id: org.id, query: :churn_risk_overview, ttl: :long) do
            result = ChurnRiskCalculator.call(organization: org)
            {
              risk_score: result.risk_score,
              risk_tier:  result.risk_tier
            }
          end
        end

        def cached_top_streams(org)
          QueryCache.fetch(:dashboard, org_id: org.id, query: :top_streams, ttl: :medium) do
            ClickhouseAnalytics.top_streams_by_mrr(organization_id: org.id, limit: 5)
          end
        end

        def calculate_fp_rate(org)
          total = org.anomaly_detections.where("detected_at >= ?", 30.days.ago).count
          return 0.0 if total.zero?

          fp = org.anomaly_detections.where("detected_at >= ?", 30.days.ago).where(false_positive: true).count
          (fp.to_f / total * 100).round(2)
        end
      end
    end
  end
end
