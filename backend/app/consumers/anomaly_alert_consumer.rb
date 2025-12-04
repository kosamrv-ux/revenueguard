# frozen_string_literal: true

module Consumers
  # Consumes anomaly alerts published by the Python ML detection service.
  # Creates AnomalyDetection records and dispatches alerts to configured channels.
  class AnomalyAlertConsumer < ApplicationConsumer
    def consume
      messages.each do |message|
        payload = message.payload
        next if payload.blank?

        process_anomaly_alert(payload)
      rescue StandardError => e
        Rails.logger.error(
          "[AnomalyAlertConsumer] Error processing message offset=#{message.offset}: " \
          "#{e.class} — #{e.message}"
        )
        # Continue processing other messages — don't let one bad message halt the consumer
      end
    end

    private

    def process_anomaly_alert(payload)
      org_id = payload["organization_id"]&.to_i
      return if org_id.nil?

      organization = Organization.find_by(id: org_id)
      unless organization
        Rails.logger.warn("[AnomalyAlertConsumer] Organization #{org_id} not found — skipping alert")
        return
      end

      stream_id = payload["revenue_stream_id"]&.to_i
      revenue_stream = stream_id.positive? ? organization.revenue_streams.find_by(id: stream_id) : nil

      anomaly = organization.anomaly_detections.create!(
        revenue_stream: revenue_stream,
        anomaly_type: payload.fetch("anomaly_type"),
        severity: payload.fetch("severity"),
        z_score: payload["z_score"],
        iqr_score: payload["iqr_score"],
        expected_value: payload["expected_value"],
        observed_value: payload["observed_value"],
        deviation_pct: payload["deviation_pct"],
        detection_window: payload["detection_window"],
        detector_version: payload["detector_version"],
        related_record_ids: [payload["billing_record_id"]].compact,
        detected_at: Time.current
      )

      # Dispatch alerts asynchronously
      AlertDispatchJob.perform_later(anomaly.id)

      Rails.logger.info(
        "[AnomalyAlertConsumer] Created anomaly=#{anomaly.id} " \
        "org=#{org_id} type=#{anomaly.anomaly_type} severity=#{anomaly.severity}"
      )
    end
  end
end
