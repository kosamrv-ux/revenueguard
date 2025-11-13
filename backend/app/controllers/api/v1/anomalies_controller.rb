# frozen_string_literal: true

module Api
  module V1
    class AnomaliesController < ApplicationController
      include Pagy::Backend

      before_action :authorize_organization!
      before_action :load_anomaly, only: %i[show acknowledge mark_false_positive]

      def index
        anomalies = Current.organization.anomaly_detections
          .not_false_positives
          .then { |a| apply_filters(a) }
          .recent

        pagy, paginated = pagy(anomalies, limit: per_page)

        render json: {
          data: paginated.map { |a| serialize_anomaly(a) },
          meta: {
            total: pagy.count,
            page: pagy.page,
            per_page: pagy.limit,
            pages: pagy.pages,
            unacknowledged_count: Current.organization.anomaly_detections.unacknowledged.count
          }
        }
      end

      def show
        render json: { data: serialize_anomaly(@anomaly, detailed: true) }
      end

      def acknowledge
        if @anomaly.acknowledged?
          render json: {
            error: { code: "CONFLICT", message: "Anomaly is already acknowledged" }
          }, status: :conflict
          return
        end

        @anomaly.acknowledge!(user: current_user, notes: params[:notes])
        render json: { data: serialize_anomaly(@anomaly) }
      end

      def mark_false_positive
        @anomaly.mark_false_positive!(user: current_user, notes: params[:notes])

        # Cancel any pending alerts for this anomaly
        @anomaly.alerts.pending.find_each do |alert|
          alert.resolve!(current_user)
        end

        render json: { data: serialize_anomaly(@anomaly) }
      end

      private

      def load_anomaly
        @anomaly = Current.organization.anomaly_detections.find(params[:id])
      end

      def apply_filters(scope)
        scope = scope.where(severity: params[:severity].split(",")) if params[:severity].present?
        scope = scope.where(anomaly_type: params[:anomaly_type]) if params[:anomaly_type].present?
        scope = scope.where(acknowledged: false) if params[:unacknowledged] == "true"
        scope = scope.where(revenue_stream_id: params[:revenue_stream_id]) if params[:revenue_stream_id].present?
        scope = scope.last_n_days(params[:days].to_i) if params[:days].present?
        scope
      end

      def per_page
        [[params.fetch(:per_page, 25).to_i, 1].max, 100].min
      end

      def serialize_anomaly(anomaly, detailed: false)
        base = {
          id: anomaly.id,
          type: "anomaly_detection",
          attributes: {
            anomaly_type: anomaly.anomaly_type,
            severity: anomaly.severity,
            z_score: anomaly.z_score,
            expected_value: anomaly.expected_value,
            observed_value: anomaly.observed_value,
            deviation_pct: anomaly.deviation_pct,
            deviation_description: anomaly.deviation_description,
            detection_window: anomaly.detection_window,
            detector_version: anomaly.detector_version,
            acknowledged: anomaly.acknowledged,
            acknowledged_at: anomaly.acknowledged_at&.iso8601,
            false_positive: anomaly.false_positive,
            detected_at: anomaly.detected_at.iso8601,
            revenue_stream_id: anomaly.revenue_stream_id
          }
        }

        if detailed
          base[:attributes].merge!(
            notes: anomaly.notes,
            related_record_ids: anomaly.related_record_ids,
            iqr_score: anomaly.iqr_score,
            acknowledged_by: anomaly.acknowledged_by&.full_name,
            alerts: anomaly.alerts.map { |a| { id: a.id, channel: a.channel, status: a.status } }
          )
        end

        base
      end
    end
  end
end
