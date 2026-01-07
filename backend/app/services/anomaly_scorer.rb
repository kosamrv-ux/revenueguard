# frozen_string_literal: true

# AnomalyScorer assigns a normalized risk score (0.0–1.0) and severity label
# to a candidate anomaly before it is persisted.
#
# Scoring factors:
#   - Deviation magnitude: how many standard deviations the value is from the
#     rolling 30-day mean of that revenue stream.
#   - Historical recurrence: anomalies that repeat within 14 days for the same
#     stream receive a lower score (could be a known seasonal pattern).
#   - Business impact: streams tagged `tier: enterprise` are amplified since
#     a billing error there carries higher financial exposure.
#   - Alert fatigue guard: if >5 anomalies fired for this stream in 24 h, the
#     score is capped at 0.6 to prevent alert storms.
#
# The scorer is intentionally stateless — all context is passed in to make it
# testable without database involvement.
class AnomalyScorer
  SEVERITY_THRESHOLDS = {
    critical: 0.85,
    high:     0.65,
    medium:   0.40,
    low:      0.0
  }.freeze

  Result = Struct.new(:score, :severity, :factors, keyword_init: true)

  # @param deviation [Float] z-score of the observed value vs rolling mean
  # @param stream [RevenueStream] the stream this anomaly belongs to
  # @param recent_anomaly_count_24h [Integer] anomalies for this stream in last 24h
  # @param recurrence_within_14d [Boolean] same pattern seen in last 14 days
  # @return [Result]
  def self.call(deviation:, stream:, recent_anomaly_count_24h: 0, recurrence_within_14d: false)
    new.call(
      deviation: deviation,
      stream: stream,
      recent_anomaly_count_24h: recent_anomaly_count_24h,
      recurrence_within_14d: recurrence_within_14d
    )
  end

  def call(deviation:, stream:, recent_anomaly_count_24h:, recurrence_within_14d:)
    factors = {}

    # Base score from z-score (sigmoid-like mapping capped at 1.0)
    base = [deviation.abs / 5.0, 1.0].min
    factors[:deviation_magnitude] = base.round(4)

    # Enterprise tier amplification (+15%)
    if stream.metadata&.dig("tier") == "enterprise"
      base = [base * 1.15, 1.0].min
      factors[:enterprise_amplification] = 0.15
    end

    # Recurrence discount (-20%): repeated pattern may be seasonal
    if recurrence_within_14d
      base = base * 0.80
      factors[:recurrence_discount] = -0.20
    end

    # Alert fatigue guard: cap at 0.6 if already noisy
    if recent_anomaly_count_24h > 5
      base = [base, 0.60].min
      factors[:fatigue_cap] = 0.60
    end

    score    = base.round(4)
    severity = severity_for(score)

    Result.new(score: score, severity: severity, factors: factors)
  end

  private

  def severity_for(score)
    SEVERITY_THRESHOLDS.each do |label, threshold|
      return label.to_s if score >= threshold
    end
    "low"
  end
end
