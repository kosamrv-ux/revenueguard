# frozen_string_literal: true

module Api
  module V1
    module Dashboards
      # Returns a monthly cohort retention table.
      #
      # Each row is a signup cohort month (e.g. "2025-10"). Each column N represents
      # the percentage of that cohort still active N months later. Month 0 is always
      # 100% (the signup month itself).
      #
      # The data is derived from billing_records: a customer is considered "active" in
      # month N if they have at least one invoice.paid event in that calendar month.
      #
      # Response shape:
      # {
      #   "data": [
      #     {
      #       "cohort": "2025-10",
      #       "cohort_size": 42,
      #       "retention": [100.0, 88.1, 76.2, ...]   # % retained per month offset
      #     },
      #     ...
      #   ],
      #   "meta": {
      #     "periods": 3,
      #     "generated_at": "2025-12-19T..."
      #   }
      # }
      class CohortController < Api::V1::BaseController
        VALID_PERIODS = %w[3 6 12].freeze
        DEFAULT_PERIODS = 3

        def show
          periods = validate_periods(params[:periods])
          cache_key = "cohort:#{Current.organization.id}:#{periods}:#{Date.current}"

          result = Rails.cache.fetch(cache_key, expires_in: 1.hour) do
            build_cohort_table(periods)
          end

          render json: {
            data: result,
            meta: {
              periods: periods,
              generated_at: Time.current.iso8601,
            },
          }
        end

        private

        def validate_periods(raw)
          return DEFAULT_PERIODS unless VALID_PERIODS.include?(raw.to_s)

          raw.to_i
        end

        def build_cohort_table(num_periods)
          org = Current.organization
          today = Date.current

          # Find the first billing record per customer_id = signup month
          first_payments = BillingRecord
            .where(organization: org, event_type: revenue_event_types)
            .select("customer_id, DATE_TRUNC('month', occurred_at) AS cohort_month")
            .group("customer_id")
            .minimum("occurred_at")

          # Group customers by their cohort month
          cohorts = first_payments.each_with_object(Hash.new { |h, k| h[k] = [] }) do |(customer_id, first_at), memo|
            cohort_month = first_at.beginning_of_month.to_date
            memo[cohort_month] << customer_id
          end

          # For each cohort, compute retention across N months
          cohorts.sort.last(num_periods + 3).map do |cohort_month, customer_ids|
            next if cohort_month > today.beginning_of_month

            cohort_size = customer_ids.size
            retention = [100.0]

            (1..num_periods).each do |offset|
              target_month = cohort_month >> offset
              break if target_month > today.beginning_of_month

              active = BillingRecord
                .where(organization: org, customer_id: customer_ids, event_type: revenue_event_types)
                .where(
                  "DATE_TRUNC('month', occurred_at) = ?",
                  target_month.beginning_of_month
                )
                .distinct
                .count(:customer_id)

              pct = cohort_size.positive? ? (active.to_f / cohort_size * 100).round(1) : 0.0
              retention << pct
            end

            {
              cohort: cohort_month.strftime("%Y-%m"),
              cohort_size: cohort_size,
              retention: retention,
            }
          end.compact
        end

        def revenue_event_types
          %w[invoice.paid charge.succeeded customer.subscription.renewed]
        end
      end
    end
  end
end
