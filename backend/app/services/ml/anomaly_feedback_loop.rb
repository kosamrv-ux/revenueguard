# frozen_string_literal: true

module Ml
  # AnomalyFeedbackLoop — collects false-positive markings and acknowledged
  # anomalies to feed back into the ML training pipeline.
  #
  # The Python ML service reads feedback from a dedicated ClickHouse table
  # (anomaly_feedback) during weekly retraining. This Ruby service writes
  # feedback events when an analyst marks an anomaly as false positive or
  # acknowledges it with a comment.
  #
  # Added 2026-06-12: false positive rate was ~18% in first month of production
  # (higher than the 10% target). Feedback loop enables the Python model to
  # tighten thresholds for specific revenue stream types where the IQR detector
  # is over-sensitive (e.g., streams with high seasonal variance).
  class AnomalyFeedbackLoop
    FEEDBACK_TYPES = %w[false_positive acknowledged too_sensitive threshold_ok].freeze

    def initialize(anomaly)
      @anomaly = anomaly
    end

    # Record that an analyst marked the anomaly as a false positive
    # @param user [User]  analyst performing the action
    # @param reason [String, nil]  optional explanation
    def record_false_positive(user:, reason: nil)
      write_feedback(
        feedback_type: "false_positive",
        user:,
        metadata: { reason: }
      )
    end

    # Record an acknowledgment (true positive confirmed)
    # @param user [User]
    # @param comment [String, nil]
    def record_acknowledgment(user:, comment: nil)
      write_feedback(
        feedback_type: "acknowledged",
        user:,
        metadata: { comment: }
      )
    end

    private

    def write_feedback(feedback_type:, user:, metadata: {})
      ClickhouseWriter.insert(
        table:  "anomaly_feedback",
        row: {
          anomaly_id:       @anomaly.id,
          organization_id:  @anomaly.organization_id,
          revenue_stream_id: @anomaly.revenue_stream_id,
          detector_version: @anomaly.detector_version,
          severity:         @anomaly.severity,
          severity_score:   @anomaly.severity_score,
          feedback_type:,
          analyst_id:       user.id,
          metadata_json:    metadata.to_json,
          created_at:       Time.current
        }
      )

      Rails.logger.info(
        event:            "anomaly_feedback_recorded",
        anomaly_id:       @anomaly.id,
        feedback_type:,
        organization_id:  @anomaly.organization_id
      )
    rescue => e
      # Feedback writes are best-effort; never fail the primary request
      Rails.logger.error(
        event:   "anomaly_feedback_write_failed",
        error:   e.message,
        anomaly_id: @anomaly.id
      )
    end
  end
end
