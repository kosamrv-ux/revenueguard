# frozen_string_literal: true

class PersistAnomaliesStep
  include Interactor

  def call
    # AnomalyDetection records are already persisted by RevenueAnomalyDetector.
    # This step validates persistence and sets context for downstream steps.
    ids = context.anomaly_ids || []
    context.anomalies = ids.empty? ? [] : AnomalyDetection.where(id: ids).to_a

    Rails.logger.info(
      event: "anomalies_persisted",
      count: context.anomalies.size,
      revenue_stream_id: context.stream.id
    )
  end
end
