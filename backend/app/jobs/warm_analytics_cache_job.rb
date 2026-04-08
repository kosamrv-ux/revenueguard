# frozen_string_literal: true

# WarmAnalyticsCacheJob pre-populates the QueryCache for an organization's
# dashboard queries immediately after billing events are ingested.
#
# Prevents cache stampedes: without pre-warming, multiple concurrent dashboard
# requests after a QueryCache invalidation would all fire expensive underlying
# queries simultaneously.
#
# Refactored April 2026:
#   - Migrated from AnalyticsCache to QueryCache (unified cache interface)
#   - Added per-metric error isolation (one failing warm step doesn't abort others)
#   - Added MRR and churn risk warming (previously only ClickHouse metrics were warmed)
#   - Changed queue :analytics → :cache_warming (new dedicated low-priority queue)
#
# Called from:
#   - BillingEventProcessor after fan-out (warm the specific org)
#   - sidekiq-cron nightly for all active orgs (full warm)
class WarmAnalyticsCacheJob < ApplicationJob
  queue_as :cache_warming
  sidekiq_options retry: 2, dead: false

  def perform(organization_id)
    org = Organization.find_by(id: organization_id)
    return unless org&.active?

    warm_mrr(org)
    warm_anomaly_summary(org)
    warm_top_streams(org)
    warm_churn_risk(org)

    Rails.logger.info(
      event:    "analytics_cache_warmed",
      org_id:   organization_id,
      org_slug: org.slug
    )
  end

  private

  def warm_mrr(org)
    from = 30.days.ago.beginning_of_day
    to   = Time.current
    cache_params = { from: from.to_i, to: to.to_i, stream: nil }

    QueryCache.write(
      :mrr, org_id: org.id, query: :calculate, params: cache_params, ttl: :medium,
      value: MrrCalculator.new(org).send(:compute, from: from, to: to)
    )
  rescue StandardError => e
    Rails.logger.warn(event: "warm_mrr_failed", org_id: org.id, error: e.message)
  end

  def warm_anomaly_summary(org)
    base  = org.anomaly_detections.where("detected_at >= ?", 30.days.ago)
    total = base.count
    fp    = base.where(false_positive: true).count

    QueryCache.write(
      :dashboard, org_id: org.id, query: :anomaly_summary, ttl: :short,
      value: {
        total_last_30d:       total,
        critical:             base.where(severity: "critical").count,
        high:                 base.where(severity: "high").count,
        unacknowledged:       org.anomaly_detections.unacknowledged.count,
        false_positive_rate:  total.zero? ? 0.0 : (fp.to_f / total * 100).round(2)
      }
    )
  rescue StandardError => e
    Rails.logger.warn(event: "warm_anomaly_summary_failed", org_id: org.id, error: e.message)
  end

  def warm_top_streams(org)
    QueryCache.write(
      :dashboard, org_id: org.id, query: :top_streams, ttl: :medium,
      value: ClickhouseAnalytics.top_streams_by_mrr(organization_id: org.id, limit: 5)
    )
  rescue StandardError => e
    Rails.logger.warn(event: "warm_top_streams_failed", org_id: org.id, error: e.message)
  end

  def warm_churn_risk(org)
    result = ChurnRiskCalculator.call(organization: org)
    QueryCache.write(
      :dashboard, org_id: org.id, query: :churn_risk_overview, ttl: :long,
      value: { risk_score: result.risk_score, risk_tier: result.risk_tier }
    )
  rescue StandardError => e
    Rails.logger.warn(event: "warm_churn_risk_failed", org_id: org.id, error: e.message)
  end
end
