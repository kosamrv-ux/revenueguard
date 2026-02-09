# frozen_string_literal: true

class RecordDetectionMetricsStep
  include Interactor

  def call
    anomalies = context.anomalies || []
    stream    = context.stream

    anomalies.each do |anomaly|
      MetricsCollector.record_anomaly_detected(
        severity: anomaly.severity,
        stream_type: stream.stream_type
      )
    end

    # Record total detection run in metrics
    MetricsCollector.increment(
      "anomaly_detection_runs_total",
      labels: { organization_id: stream.organization_id }
    )
  rescue StandardError => e
    # Metrics failure should never break the detection workflow
    Rails.logger.warn(
      event: "metrics_recording_failed",
      error: e.message,
      revenue_stream_id: context.stream&.id
    )
  end
end
