# frozen_string_literal: true

module Api
  module V1
    # ChurnRisksController serves pre-computed churn risk scores from the
    # churn_risk_scores table (upserted by ComputeChurnRiskAllOrgsJob nightly).
    #
    # Refactored April 2026:
    #   - Reads from ChurnRiskScore table instead of computing on demand
    #   - Added cursor-based pagination via PaginationHelpers
    #   - Added bulk export action with AuditLogging
    #   - Filters: risk_tier, min_score, customer_id, stale
    class ChurnRisksController < BaseController
      include PaginationHelpers
      include AuditLogging
      include InputSanitization

      before_action :authorize_organization!

      def index
        scope = churn_risk_scope.then { |s| apply_filters(s) }
        render_paginated(scope, serializer: :serialize_churn_risk, cursor_column: :score)
      end

      def show
        score = churn_risk_scope.find_by!(customer_id: params[:customer_id])
        render json: { data: serialize_churn_risk(score, detailed: true) }
      end

      def export
        scores  = churn_risk_scope.then { |s| apply_filters(s) }.to_a
        audit_bulk_export(resource_type: "churn_risk_scores", record_count: scores.size)

        send_data generate_csv(scores),
          type:     "text/csv",
          filename: "churn_risks_#{Current.organization.slug}_#{Date.current}.csv"
      end

      private

      def churn_risk_scope
        Current.organization.churn_risk_scores.order(score: :desc)
      end

      def apply_filters(scope)
        scope = scope.for_tier(params[:risk_tier]) if params[:risk_tier].present?

        if params[:min_score].present?
          min = params[:min_score].to_f.clamp(0.0, 1.0)
          scope = scope.where("score >= ?", min)
        end

        if params[:customer_id].present?
          safe_id = sanitize_string(params[:customer_id], max_length: 255)
          return scope if safe_id.nil?
          scope = scope.where(customer_id: safe_id)
        end

        scope = scope.stale if params[:stale] == "true"
        scope
      end

      def serialize_churn_risk(score, detailed: false)
        base = {
          id:   score.id,
          type: "churn_risk_score",
          attributes: {
            customer_id:          score.customer_id,
            score:                score.score,
            risk_tier:            score.risk_tier,
            payment_failure_rate: score.payment_failure_rate,
            days_since_payment:   score.days_since_payment,
            had_recent_downgrade: score.had_recent_downgrade,
            computed_at:          score.computed_at.iso8601,
            stale:                score.stale?
          }
        }

        base[:attributes][:revenue_slope] = score.revenue_slope if detailed
        base
      end

      def generate_csv(scores)
        headers = %w[customer_id score risk_tier payment_failure_rate
                     days_since_payment had_recent_downgrade computed_at]

        ([headers.join(",")] + scores.map do |s|
          [s.customer_id, s.score, s.risk_tier, s.payment_failure_rate,
           s.days_since_payment, s.had_recent_downgrade, s.computed_at.iso8601].join(",")
        end).join("\n")
      end
    end
  end
end
