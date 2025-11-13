# frozen_string_literal: true

# Enqueued after each new BillingRecord is created.
# Performs a lightweight z-score check against a rolling baseline
# and creates an AnomalyDetection if the threshold is exceeded.
# The more expensive ML-based detection is handled by the Python Lambda service
# consuming the Kafka topic.
class TriggerAnomalyCheckJob < ApplicationJob
  queue_as :anomaly_detection
  sidekiq_options retry: 3

  LOOKBACK_DAYS = 30
  MIN_SAMPLES = 10  # minimum records before anomaly detection is meaningful

  def perform(billing_record_id)
    record = BillingRecord.includes(:organization, :revenue_stream).find(billing_record_id)

    # Only check revenue events — skip churn/admin events
    return unless record.revenue_event?

    organization = record.organization
    revenue_stream = record.revenue_stream

    baseline = compute_baseline(organization, revenue_stream)
    return unless baseline[:sample_count] >= MIN_SAMPLES

    z_score = compute_z_score(record.amount_cents, baseline)
    threshold = organization.anomaly_threshold

    if z_score.abs >= threshold
      create_anomaly_detection(record, z_score, baseline, organization, revenue_stream)
    end

    record.update_column(:processed, true)
  rescue ActiveRecord::RecordNotFound
    Rails.logger.warn("[TriggerAnomalyCheckJob] BillingRecord #{billing_record_id} not found — skipping")
  end

  private

  def compute_baseline(organization, revenue_stream)
    scope = organization.billing_records
      .revenue_events
      .where("event_occurred_at > ?", LOOKBACK_DAYS.days.ago)

    scope = scope.where(revenue_stream: revenue_stream) if revenue_stream.present?

    amounts = scope.pluck(:amount_cents).map(&:to_f)
    n = amounts.length
    return { sample_count: n } if n < 2

    mean = amounts.sum / n
    variance = amounts.sum { |a| (a - mean)**2 } / (n - 1)
    stddev = Math.sqrt(variance)

    { sample_count: n, mean: mean, stddev: stddev }
  end

  def compute_z_score(amount_cents, baseline)
    return 0.0 if baseline[:stddev].nil? || baseline[:stddev].zero?

    (amount_cents.to_f - baseline[:mean]) / baseline[:stddev]
  end

  def create_anomaly_detection(record, z_score, baseline, organization, revenue_stream)
    anomaly_type = determine_anomaly_type(record, z_score)

    anomaly = organization.anomaly_detections.create!(
      revenue_stream: revenue_stream,
      anomaly_type: anomaly_type,
      severity: determine_severity(z_score.abs),
      z_score: z_score.round(4),
      expected_value: baseline[:mean].round(2),
      observed_value: record.amount_cents,
      deviation_pct: ((record.amount_cents - baseline[:mean]) / baseline[:mean] * 100).round(2),
      detection_window: "#{LOOKBACK_DAYS}d",
      detector_version: "zscore-v1",
      related_record_ids: [record.id],
      detected_at: Time.current
    )

    # Dispatch alerts according to the organization's alert policy
    AlertDispatchJob.perform_later(anomaly.id)

    Rails.logger.info(
      "[TriggerAnomalyCheckJob] Anomaly detected: org=#{organization.id} " \
      "type=#{anomaly_type} severity=#{anomaly.severity} z=#{z_score.round(2)} " \
      "record=#{record.id}"
    )

    anomaly
  end

  def determine_anomaly_type(record, z_score)
    if record.failed_payment?
      "billing_failure"
    elsif z_score.negative?
      "revenue_dip"
    else
      "unexpected_surge"
    end
  end

  def determine_severity(abs_z_score)
    case abs_z_score
    when 4.0..Float::INFINITY then "critical"
    when 3.0...4.0            then "high"
    when 2.5...3.0            then "medium"
    else                           "low"
    end
  end
end
