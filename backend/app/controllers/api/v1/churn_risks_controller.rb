# frozen_string_literal: true

module Api
  module V1
    # GET  /api/v1/organizations/:organization_id/churn_risk
    # GET  /api/v1/organizations/:organization_id/churn_risk/:stream_id
    #
    # Returns cached churn risk scores (computed nightly by ComputeChurnRiskJob)
    # with a fallback to live computation if cache is cold.
    class ChurnRisksController < BaseController
      before_action :authorize_organization!

      def show
        org    = Current.organization
        stream = stream_param ? org.revenue_streams.find(stream_param) : nil

        result = cached_risk(org, stream) || live_risk(org, stream)

        render json: {
          data: {
            organization_id: org.id,
            revenue_stream_id: stream&.id,
            risk_score: result[:risk_score],
            risk_tier: result[:risk_tier],
            signals: result[:signals]
          },
          meta: {
            cached: cached_risk(org, stream).present?,
            generated_at: Time.current.iso8601
          }
        }
      end

      # GET /api/v1/organizations/:organization_id/churn_risk/streams
      # Returns churn risk for each revenue stream ranked by risk score.
      def index
        org     = Current.organization
        streams = org.revenue_streams.active

        risks = streams.map do |stream|
          result = cached_risk(org, stream) || live_risk(org, stream)
          {
            revenue_stream_id: stream.id,
            revenue_stream_name: stream.name,
            risk_score: result[:risk_score],
            risk_tier: result[:risk_tier]
          }
        end.sort_by { |r| -r[:risk_score] }

        render json: {
          data: risks,
          meta: { total: risks.size, high_risk_count: risks.count { |r| r[:risk_tier].in?(%w[at_risk critical]) } }
        }
      end

      private

      def stream_param
        params[:stream_id]
      end

      def cached_risk(org, stream)
        key = stream ? "churn_risk:org:#{org.id}:stream:#{stream.id}" : "churn_risk:org:#{org.id}"
        Rails.cache.read(key)
      end

      def live_risk(org, stream)
        ChurnRiskCalculator.call(organization: org, revenue_stream: stream).to_h
      end
    end
  end
end
