# frozen_string_literal: true

module Api
  module V2
    # AnomaliesController v2 — improved response schema.
    #
    # v2 changes vs v1:
    #   * Response wrapped in { data:, meta:, links: }
    #   * Anomaly object includes `revenue_stream` nested object (was just FK)
    #   * `severity_score` field exposed (was internal only)
    #   * Cursor pagination in meta instead of a separate `next_cursor` key
    #   * Filter by `severity_min` (numeric threshold) in addition to label
    class AnomaliesController < BaseController
      PER_PAGE = 25

      # GET /api/v2/organizations/:organization_id/anomalies
      def index
        scope = current_organization.anomaly_detections
                                    .includes(:revenue_stream)
                                    .order(detected_at: :desc)

        scope = apply_filters(scope)
        scope = apply_cursor(scope)

        page     = scope.limit(PER_PAGE + 1).to_a
        has_more = page.size > PER_PAGE
        records  = page.first(PER_PAGE)

        next_cursor = has_more ? encode_cursor(records.last) : nil

        render_success(
          records.map { serialize(_1) },
          meta: pagination_meta(records, per_page: PER_PAGE, next_cursor:)
        )
      end

      # GET /api/v2/organizations/:organization_id/anomalies/:id
      def show
        anomaly = current_organization.anomaly_detections
                                      .includes(:revenue_stream)
                                      .find(params[:id])
        render_success(serialize(anomaly))
      end

      # PATCH /api/v2/organizations/:organization_id/anomalies/:id/acknowledge
      def acknowledge
        anomaly = current_organization.anomaly_detections.find(params[:id])
        anomaly.update!(acknowledged_at: Time.current, acknowledged_by_id: current_user.id)
        render_success(serialize(anomaly))
      end

      # PATCH /api/v2/organizations/:organization_id/anomalies/:id/mark_false_positive
      def mark_false_positive
        anomaly = current_organization.anomaly_detections.find(params[:id])
        anomaly.update!(false_positive: true, false_positive_at: Time.current)
        render_success(serialize(anomaly))
      end

      private

      def apply_filters(scope)
        scope = scope.where(severity: params[:severity]) if params[:severity].present?
        scope = scope.where("severity_score >= ?", params[:severity_min].to_f) if params[:severity_min].present?
        scope = scope.where(revenue_stream_id: params[:stream_id]) if params[:stream_id].present?
        scope = scope.where("detected_at >= ?", Time.zone.parse(params[:from])) if params[:from].present?
        scope = scope.where("detected_at <= ?", Time.zone.parse(params[:to]))   if params[:to].present?
        scope
      end

      def apply_cursor(scope)
        return scope unless params[:cursor].present?

        ts = Time.iso8601(Base64.strict_decode64(params[:cursor]))
        scope.where("detected_at < ?", ts)
      end

      def encode_cursor(record)
        Base64.strict_encode64(record.detected_at.iso8601(6))
      end

      def serialize(anomaly)
        {
          id:               anomaly.id,
          type:             "anomaly_detection",
          severity:         anomaly.severity,
          severity_score:   anomaly.severity_score,
          description:      anomaly.description,
          detector_version: anomaly.detector_version,
          detected_at:      anomaly.detected_at&.iso8601,
          acknowledged_at:  anomaly.acknowledged_at&.iso8601,
          false_positive:   anomaly.false_positive?,
          revenue_stream: anomaly.revenue_stream && {
            id:   anomaly.revenue_stream.id,
            name: anomaly.revenue_stream.name,
            type: anomaly.revenue_stream.stream_type
          }
        }
      end
    end
  end
end
