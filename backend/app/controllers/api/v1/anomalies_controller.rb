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

        # Use cursor-based pagination when the caller supplies a cursor token;
        # fall back to offset pagination (Pagy) for the first page and for
        # backwards-compatibility with existing clients.
        if params[:cursor].present?
          render_cursor_page(anomalies)
        else
          render_offset_page(anomalies)
        end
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

      # Offset pagination — used for page 1 and legacy clients.
      def render_offset_page(scope)
        pagy, paginated = pagy(scope, limit: per_page)

        unacked_count = QueryCache.fetch(
          :anomaly, org_id: Current.organization.id,
          query: :unacknowledged_count, ttl: :short
        ) { Current.organization.anomaly_detections.unacknowledged.count }

        render json: {
          data: paginated.map { |a| serialize_anomaly(a) },
          meta: {
            total:               pagy.count,
            page:                pagy.page,
            per_page:            pagy.limit,
            pages:               pagy.pages,
            next_cursor:         encode_cursor(paginated.last),
            unacknowledged_count: unacked_count
          }
        }
      end

      # Cursor-based pagination — efficient for large result sets and real-time feeds.
      # Cursor encodes the detected_at + id of the last seen record (opaque to clients).
      def render_cursor_page(scope)
        cursor_data   = decode_cursor(params[:cursor])
        limit         = per_page
        cursor_scope  = scope.where(
          "(detected_at, id) < (?, ?)",
          cursor_data[:detected_at],
          cursor_data[:id]
        )
        records       = cursor_scope.limit(limit + 1).to_a
        has_more      = records.size > limit
        records       = records.first(limit)

        render json: {
          data: records.map { |a| serialize_anomaly(a) },
          meta: {
            has_more:    has_more,
            next_cursor: has_more ? encode_cursor(records.last) : nil,
            page:        nil,
            per_page:    limit
          }
        }
      end

      def encode_cursor(record)
        return nil unless record
        Base64.strict_encode64(
          JSON.generate(detected_at: record.detected_at.iso8601(6), id: record.id)
        )
      end

      def decode_cursor(token)
        data = JSON.parse(Base64.strict_decode64(token))
        { detected_at: data["detected_at"], id: data["id"].to_i }
      rescue JSON::ParserError, ArgumentError
        render json: { error: { code: "INVALID_CURSOR", message: "Cursor token is malformed" } },
               status: :bad_request
        throw :abort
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
