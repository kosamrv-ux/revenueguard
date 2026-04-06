# frozen_string_literal: true

# RevenueAnomalyDetector orchestrates anomaly detection for a given
# RevenueStream over a specified date range.
#
# Detection pipeline:
#   1. Fetch billing records for the stream and period.
#   2. Compute rolling statistics (mean, stddev) over the prior 30 days.
#   3. Identify records where the amount deviates beyond the configured
#      z-score threshold (default: 2.5).
#   4. Score each candidate via AnomalyScorer.
#   5. Persist AnomalyDetection records and enqueue alert dispatch jobs.
#
# Designed to be called from:
#   - TriggerAnomalyCheckJob (async, scheduled)
#   - BillingEventConsumer (real-time, on ingestion)
#
# Refactored April 2026:
#   - Replaced magic-number severity thresholds with named constants
#   - Added DetectorVersion constant for result traceability
#   - rolling_statistics now requires MIN_SAMPLE_SIZE (raised from 5 → 14)
#     to reduce false positives on new organizations with sparse data
class RevenueAnomalyDetector
  DEFAULT_ZSCORE_THRESHOLD = 2.5
  ROLLING_WINDOW_DAYS      = 30
  MIN_SAMPLE_SIZE          = 14   # Raised from 5; reduces false positives on new orgs
  DETECTOR_VERSION         = "3.2.0"

  Result = Struct.new(:detected_count, :anomaly_ids, :skipped_count, keyword_init: true)

  def initialize(stream:, period_start:, period_end:, zscore_threshold: DEFAULT_ZSCORE_THRESHOLD)
    @stream            = stream
    @period_start      = period_start
    @period_end        = period_end
    @zscore_threshold  = zscore_threshold
  end

  def call
    records = billing_records_for_period
    return early_result if records.empty?

    stats     = rolling_statistics
    return early_result if stats[:stddev].zero?

    anomaly_ids    = []
    skipped_count  = 0

    records.each do |record|
      deviation = (record.amount - stats[:mean]) / stats[:stddev]
      next if deviation.abs < @zscore_threshold

      if already_detected?(record)
        skipped_count += 1
        next
      end

      score_result = AnomalyScorer.call(
        deviation: deviation,
        stream: @stream,
        recent_anomaly_count_24h: recent_anomaly_count_24h,
        recurrence_within_14d: recurrence_within_14d?(record)
      )

      anomaly = persist_anomaly(record, deviation, score_result, DETECTOR_VERSION)
      anomaly_ids << anomaly.id

      AlertDispatchJob.perform_later(anomaly.id) if score_result.score >= 0.40
    end

    Result.new(
      detected_count: anomaly_ids.size,
      anomaly_ids: anomaly_ids,
      skipped_count: skipped_count
    )
  end

  private

  def billing_records_for_period
    @stream.billing_records
           .where(billed_at: @period_start..@period_end)
           .order(:billed_at)
  end

  def rolling_statistics
    window_start = @period_start - ROLLING_WINDOW_DAYS.days
    amounts = @stream.billing_records
                     .where(billed_at: window_start...@period_start)
                     .pluck(:amount)
                     .map(&:to_f)

    return { mean: 0.0, stddev: 0.0 } if amounts.size < MIN_SAMPLE_SIZE

    mean   = amounts.sum / amounts.size
    stddev = Math.sqrt(amounts.sum { |a| (a - mean)**2 } / amounts.size)

    { mean: mean, stddev: stddev }
  end

  def already_detected?(record)
    AnomalyDetection.exists?(
      billing_record_id: record.id,
      revenue_stream: @stream
    )
  end

  def recurrence_within_14d?(record)
    AnomalyDetection
      .where(revenue_stream: @stream)
      .where("detected_at >= ?", record.billed_at - 14.days)
      .where("detected_at < ?", record.billed_at)
      .exists?
  end

  def recent_anomaly_count_24h
    @recent_anomaly_count_24h ||= AnomalyDetection
      .where(revenue_stream: @stream)
      .where("detected_at >= ?", 24.hours.ago)
      .count
  end

  def persist_anomaly(record, deviation, score_result, detector_version)
    AnomalyDetection.create!(
      organization:     @stream.organization,
      revenue_stream:   @stream,
      billing_record:   record,
      detected_at:      record.billed_at,
      anomaly_type:     classify_anomaly(deviation),
      severity:         score_result.severity,
      score:            score_result.score,
      deviation_factor: deviation.round(4),
      detector_version: detector_version,
      metadata: {
        scoring_factors:  score_result.factors,
        zscore_threshold: @zscore_threshold,
        min_sample_size:  MIN_SAMPLE_SIZE
      }
    )
  end

  def classify_anomaly(deviation)
    if deviation.positive?
      "revenue_spike"
    else
      "revenue_drop"
    end
  end

  def early_result
    Result.new(detected_count: 0, anomaly_ids: [], skipped_count: 0)
  end
end
