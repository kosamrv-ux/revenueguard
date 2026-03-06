# frozen_string_literal: true

# ChurnRiskCalculator estimates the probability that a subscription will churn
# in the next 30 days based on recent billing signals.
#
# Signals used:
#   - payment_failure_rate: fraction of billing attempts that failed in last 90d
#   - days_since_last_successful_payment: recency of last clean payment
#   - anomaly_frequency: anomalies per month over last 6 months
#   - mrr_trend: month-over-month MRR change (negative = shrinking)
#   - invoice_dispute_count: number of disputes in last 12 months
#
# The output is a risk_score (0.0–1.0) and a risk_tier label:
#   - healthy   (< 0.25)
#   - at_risk   (0.25–0.60)
#   - critical  (> 0.60)
class ChurnRiskCalculator
  RISK_TIERS = {
    critical: 0.60,
    at_risk:  0.25,
    healthy:  0.0
  }.freeze

  Result = Struct.new(:risk_score, :risk_tier, :signals, keyword_init: true)

  def self.call(organization:, revenue_stream: nil)
    new(organization: organization, revenue_stream: revenue_stream).call
  end

  def initialize(organization:, revenue_stream: nil)
    @organization   = organization
    @revenue_stream = revenue_stream
  end

  def call
    # Cache per-org churn risk for 15 minutes; expensive multi-query computation.
    cache_key = { stream: @revenue_stream&.id }

    QueryCache.fetch(:churn, org_id: @organization.id, query: :org_risk, params: cache_key, ttl: :long) do
      signals = collect_signals
      score   = compute_score(signals)
      tier    = tier_for(score)

      Result.new(risk_score: score.round(4), risk_tier: tier, signals: signals)
    end
  end

  private

  def collect_signals
    scope = billing_scope

    total_attempts   = scope.count
    failed_attempts  = scope.where(status: "failed").count
    payment_failure_rate = total_attempts.positive? ? failed_attempts.to_f / total_attempts : 0.0

    last_success = scope.where(status: "paid").maximum(:billed_at)
    days_since_last_payment = last_success ? (Time.current - last_success).to_i / 86_400 : 999

    anomaly_frequency = AnomalyDetection
      .where(organization: @organization)
      .where("detected_at >= ?", 6.months.ago)
      .tap { |q| q = q.where(revenue_stream: @revenue_stream) if @revenue_stream }
      .count / 6.0

    dispute_count = billing_scope_12m.where(disputed: true).count

    mrr_trend = compute_mrr_trend

    {
      payment_failure_rate: payment_failure_rate.round(4),
      days_since_last_payment: days_since_last_payment,
      anomaly_frequency_per_month: anomaly_frequency.round(2),
      mrr_trend_pct: mrr_trend.round(4),
      invoice_dispute_count: dispute_count
    }
  end

  def compute_score(signals)
    score = 0.0

    # Payment failure rate (weight: 35%)
    score += signals[:payment_failure_rate] * 0.35

    # Days since last payment (weight: 20%, capped at 90 days)
    score += [signals[:days_since_last_payment] / 90.0, 1.0].min * 0.20

    # Anomaly frequency (weight: 20%, capped at 5/month)
    score += [signals[:anomaly_frequency_per_month] / 5.0, 1.0].min * 0.20

    # MRR shrinkage (weight: 15%, only negative trends count)
    if signals[:mrr_trend_pct] < 0
      score += [signals[:mrr_trend_pct].abs, 1.0].min * 0.15
    end

    # Disputes (weight: 10%, capped at 3)
    score += [signals[:invoice_dispute_count] / 3.0, 1.0].min * 0.10

    [score, 1.0].min
  end

  def tier_for(score)
    RISK_TIERS.each { |tier, threshold| return tier.to_s if score >= threshold }
    "healthy"
  end

  def billing_scope
    base = BillingRecord.where(organization: @organization)
                        .where("billed_at >= ?", 90.days.ago)
    @revenue_stream ? base.where(revenue_stream: @revenue_stream) : base
  end

  def billing_scope_12m
    base = BillingRecord.where(organization: @organization)
                        .where("billed_at >= ?", 12.months.ago)
    @revenue_stream ? base.where(revenue_stream: @revenue_stream) : base
  end

  def compute_mrr_trend
    current_mrr  = MrrCalculator.call(organization: @organization, period: Date.current.beginning_of_month..Date.current)[:mrr]
    previous_mrr = MrrCalculator.call(organization: @organization, period: 1.month.ago.beginning_of_month..1.month.ago.end_of_month)[:mrr]

    return 0.0 if previous_mrr.zero?
    ((current_mrr - previous_mrr) / previous_mrr.to_f)
  end
end
