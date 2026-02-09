# frozen_string_literal: true

class DetectAnomaliesStep
  include Interactor

  def call
    result = RevenueAnomalyDetector.new(
      stream:       context.stream,
      period_start: context.period_start,
      period_end:   context.period_end
    ).call

    context.detection_result = result
    context.anomaly_ids      = result.anomaly_ids

    Rails.logger.info(
      event: "anomalies_detected",
      revenue_stream_id: context.stream.id,
      detected_count: result.detected_count,
      skipped_count: result.skipped_count,
      period_start: context.period_start,
      period_end: context.period_end
    )
  end
end
