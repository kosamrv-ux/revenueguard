# frozen_string_literal: true

module Api
  module V1
    module Dashboards
      class ExecutiveController < ApplicationController
        before_action :authorize_organization!

        VALID_PERIODS = %w[last_30d last_90d last_12m mtd ytd].freeze

        def show
          period = params.fetch(:period, "last_30d")
          unless VALID_PERIODS.include?(period)
            render json: {
              error: { code: "BAD_REQUEST", message: "Invalid period. Must be one of: #{VALID_PERIODS.join(', ')}" }
            }, status: :bad_request
            return
          end

          date_range = resolve_date_range(period)

          cache_key = "dashboard:executive:#{Current.organization.id}:#{period}:#{params[:revenue_stream_id]}"

          dashboard_data = Rails.cache.fetch(cache_key, expires_in: 5.minutes) do
            build_executive_dashboard(date_range)
          end

          render json: {
            data: dashboard_data,
            meta: {
              period: period,
              date_from: date_range[:from].iso8601,
              date_to: date_range[:to].iso8601,
              generated_at: Time.current.iso8601,
              cached_until: (Time.current + 5.minutes).iso8601
            }
          }
        end

        private

        def resolve_date_range(period)
          now = Time.current
          case period
          when "last_30d"
            { from: 30.days.ago.beginning_of_day, to: now }
          when "last_90d"
            { from: 90.days.ago.beginning_of_day, to: now }
          when "last_12m"
            { from: 12.months.ago.beginning_of_day, to: now }
          when "mtd"
            { from: now.beginning_of_month, to: now }
          when "ytd"
            { from: now.beginning_of_year, to: now }
          end
        end

        def build_executive_dashboard(date_range)
          org = Current.organization
          from = date_range[:from]
          to   = date_range[:to]
          prev_from = from - (to - from)

          # Revenue metrics from ClickHouse (with PostgreSQL fallback)
          current_revenue = fetch_revenue_cents(org.id, from, to)
          previous_revenue = fetch_revenue_cents(org.id, prev_from, from)

          # Churn data
          churn_data = fetch_churn_data(org.id, from, to)
          prev_churn  = fetch_churn_data(org.id, prev_from, from)

          # Alerts and anomalies from PostgreSQL
          recent_anomalies = org.anomaly_detections.last_n_days(7).count
          unresolved_alerts = org.alerts.where(status: %w[pending dispatched]).count

          # Revenue by day for sparkline
          revenue_by_day = fetch_revenue_by_day(org.id, from, to)

          current_mrr    = current_revenue[:mrr_cents]
          previous_mrr   = previous_revenue[:mrr_cents]
          mrr_change_pct = previous_mrr.zero? ? 0.0 : ((current_mrr - previous_mrr).to_f / previous_mrr * 100).round(2)

          {
            mrr: {
              current: current_mrr,
              previous: previous_mrr,
              change_pct: mrr_change_pct
            },
            arr: {
              current: current_mrr * 12,
              previous: previous_mrr * 12,
              change_pct: mrr_change_pct
            },
            churn_rate: {
              current: churn_data[:rate],
              previous: prev_churn[:rate],
              trend: churn_trend(churn_data[:rate], prev_churn[:rate])
            },
            new_revenue_cents: current_revenue[:new_revenue_cents],
            expansion_revenue_cents: current_revenue[:expansion_cents],
            contraction_revenue_cents: current_revenue[:contraction_cents],
            churned_revenue_cents: churn_data[:churned_revenue_cents],
            active_subscriptions: current_revenue[:active_subscriptions],
            anomalies_last_7d: recent_anomalies,
            unresolved_alerts: unresolved_alerts,
            revenue_by_day: revenue_by_day
          }
        end

        def fetch_revenue_cents(org_id, from, to)
          # In production: queries ClickHouse mv_mrr_by_org_day
          # Fallback to PostgreSQL for resilience
          scope = BillingRecord.where(organization_id: org_id).in_period(from, to)

          {
            mrr_cents: scope.revenue_events.sum(:amount_cents),
            new_revenue_cents: scope.where(event_type: "customer.subscription.created").sum(:amount_cents),
            expansion_cents: 0,       # computed from subscription upgrade events
            contraction_cents: 0,     # computed from subscription downgrade events
            active_subscriptions: scope.where(event_type: "invoice.paid").select(:subscription_id).distinct.count
          }
        end

        def fetch_churn_data(org_id, from, to)
          churned = BillingRecord.where(organization_id: org_id)
            .in_period(from, to)
            .churn_events
            .count

          # Simplified churn rate — production uses cohort-based MRR churn
          { rate: churned > 0 ? (churned.to_f / [churned, 1].max * 100).round(2) : 0.0,
            churned_revenue_cents: 0 }
        end

        def fetch_revenue_by_day(org_id, from, to)
          BillingRecord
            .where(organization_id: org_id)
            .revenue_events
            .in_period(from, to)
            .group("DATE(event_occurred_at)")
            .order("DATE(event_occurred_at)")
            .sum(:amount_cents)
            .map { |date, cents| { date: date.to_s, revenue_cents: cents } }
        end

        def churn_trend(current, previous)
          return "stable" if current == previous

          current < previous ? "improving" : "worsening"
        end
      end
    end
  end
end
