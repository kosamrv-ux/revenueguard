# frozen_string_literal: true

# AnalyticsCache provides a consistent caching interface for ClickHouse query
# results.  Previously each controller action had ad-hoc Rails.cache.fetch calls
# with inconsistent TTLs and key naming.  This refactor centralizes the logic.
#
# Key format: analytics:<scope>:<org_id>:<metric>:<params_hash>
# TTL policy:
#   - Dashboard queries:       5 minutes (acceptable staleness for UI)
#   - Aggregation queries:    15 minutes (expensive, changes slowly)
#   - Snapshot data:           1 hour    (historical, immutable)
#
# Cache invalidation:
#   - Triggered by BillingEventConsumer after processing a batch of events
#     (via AnalyticsCache.invalidate_org(org_id))
#   - Or at TTL expiry (lazy invalidation)
module AnalyticsCache
  extend self

  TTL = {
    dashboard:    5.minutes,
    aggregation: 15.minutes,
    snapshot:     1.hour
  }.freeze

  KEY_PREFIX = "analytics"

  def fetch(scope, org_id:, metric:, params: {}, ttl: :dashboard, &block)
    key = build_key(scope, org_id, metric, params)
    Rails.cache.fetch(key, expires_in: TTL.fetch(ttl, TTL[:dashboard]), &block)
  end

  # Invalidate all cached analytics for an organization.
  # Called when new billing events are ingested for that org.
  def invalidate_org(org_id)
    pattern = "#{KEY_PREFIX}:*:#{org_id}:*"
    keys = Rails.cache.instance_variable_get(:@data)&.keys&.select { |k| File.fnmatch(pattern, k.to_s) } || []

    if keys.any?
      Rails.cache.delete_multi(keys)
      Rails.logger.info(event: "analytics_cache_invalidated", org_id: org_id, keys_cleared: keys.size)
    end
  rescue StandardError => e
    # Cache invalidation failures should not break ingestion
    Rails.logger.warn(event: "analytics_cache_invalidation_failed", org_id: org_id, error: e.message)
  end

  # Warm the cache for an org — called by background jobs after ClickHouse writes.
  def warm(org_id:)
    org = Organization.find_by(id: org_id)
    return unless org

    fetch(:clickhouse, org_id: org_id, metric: :top_streams, ttl: :dashboard) do
      ClickhouseAnalytics.top_streams_by_mrr(organization_id: org_id)
    end

    fetch(:clickhouse, org_id: org_id, metric: :anomaly_rate, params: { weeks: 12 }, ttl: :aggregation) do
      ClickhouseAnalytics.anomaly_rate_over_time(organization_id: org_id)
    end

    Rails.logger.info(event: "analytics_cache_warmed", org_id: org_id)
  end

  private

  def build_key(scope, org_id, metric, params)
    params_hash = params.empty? ? "default" : Digest::SHA1.hexdigest(params.sort.to_s)[0..8]
    "#{KEY_PREFIX}:#{scope}:#{org_id}:#{metric}:#{params_hash}"
  end
end
