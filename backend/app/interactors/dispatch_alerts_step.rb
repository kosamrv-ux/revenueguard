# frozen_string_literal: true

class DispatchAlertsStep
  include Interactor

  ALERT_SEVERITY_THRESHOLD = 0.40  # Minimum score to dispatch an alert

  def call
    anomalies = context.anomalies || []
    dispatched = 0

    anomalies.each do |anomaly|
      next unless anomaly.score >= ALERT_SEVERITY_THRESHOLD
      next if anomaly.is_false_positive

      AlertDispatchJob.perform_later(anomaly.id)
      dispatched += 1
    end

    context.alerts_dispatched = dispatched

    Rails.logger.info(
      event: "alerts_dispatched",
      count: dispatched,
      total_anomalies: anomalies.size,
      revenue_stream_id: context.stream.id
    )
  end
end
