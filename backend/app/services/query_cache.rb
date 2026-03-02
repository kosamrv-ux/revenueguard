# frozen_string_literal: true

# QueryCache centralizes Redis-backed caching for expensive PostgreSQL queries.
# This replaces ad-hoc Rails.cache calls scattered across controllers and services.
#
# Key namespacing:
#   rg:<namespace>:<org_id>:<query_name>:<fingerprint>
#
# TTL tiers (aligned with data freshness SLAs):
#   :realtime   — 30 seconds  (MRR totals, live anomaly counts)
#   :short      —  2 minutes  (pagination cursors, filter result counts)
#   :medium     —  5 minutes  (billing record aggregates, churn rate)
#   :long       — 15 minutes  (reconciliation summaries, audit previews)
#   :daily      —  1 hour     (historical snapshots, immutable periods)
#
# Cache invalidation strategy:
#   Hard invalidation:  QueryCache.invalidate!(org_id:, namespace:)
#   Soft invalidation:  TTL expiry (default — acceptable staleness for most queries)
#   Triggered by:       BillingEventConsumer, BillingRecordsController#create
#
# Memory sizing (production Redis cluster, r7g.large, 13 GB):
#   Observed p95 key size: ~2 KB per cached payload
#   Max concurrent orgs with warm cache: ~500 orgs × 20 keys = 10,000 keys ≈ 20 MB
#   Redis memory policy: allkeys-lru (cache-safe eviction under pressure)
module QueryCache
  extend self

  TTL = {
    realtime: 30.seconds,
    short:     2.minutes,
    medium:    5.minutes,
    long:      15.minutes,
    daily:     1.hour
  }.freeze

  KEY_PREFIX = "rg"

  # Fetch a cached result or compute and store it.
  #
  # @param namespace [Symbol|String] logical grouping (:mrr, :billing, :churn, :anomaly)
  # @param org_id    [Integer]
  # @param query     [Symbol|String] short query name
  # @param params    [Hash] additional parameters that affect the query (date range, filters)
  # @param ttl       [Symbol] one of TTL keys
  # @yield           Block that computes the uncached value
  # @return          Cached or freshly computed result
  def fetch(namespace, org_id:, query:, params: {}, ttl: :medium, &block)
    key = build_key(namespace, org_id, query, params)
    expiry = TTL.fetch(ttl) { TTL[:medium] }

    Rails.cache.fetch(key, expires_in: expiry, &block)
  end

  # Fetch multiple keys in one Redis round-trip (pipeline).
  # Returns a hash keyed by the same keys passed in.
  #
  # @param keys [Array<String>] pre-built cache keys
  # @return [Hash<String, Object>]
  def fetch_multi(*keys)
    Rails.cache.read_multi(*keys)
  end

  # Write directly without a block (e.g. from background warm jobs).
  def write(namespace, org_id:, query:, params: {}, ttl: :medium, value:)
    key = build_key(namespace, org_id, query, params)
    Rails.cache.write(key, value, expires_in: TTL.fetch(ttl) { TTL[:medium] })
  end

  # Hard invalidation — deletes all keys for an org+namespace combination.
  # Accepts a namespace or :all to clear every namespace for the org.
  #
  # Uses Redis SCAN to avoid blocking on KEYS commands (safe for production).
  def invalidate!(org_id:, namespace: :all)
    pattern = namespace == :all \
      ? "#{KEY_PREFIX}:*:#{org_id}:*"
      : "#{KEY_PREFIX}:#{namespace}:#{org_id}:*"

    deleted = scan_and_delete(pattern)
    Rails.logger.info(
      event:     "query_cache_invalidated",
      org_id:    org_id,
      namespace: namespace,
      deleted:   deleted
    )
    deleted
  rescue StandardError => e
    # Do not let cache failures break the write path
    Rails.logger.warn(event: "query_cache_invalidation_error", error: e.message, org_id: org_id)
    0
  end

  # Build the cache key without fetching (useful for pre-warming and debugging).
  def key_for(namespace, org_id:, query:, params: {})
    build_key(namespace, org_id, query, params)
  end

  private

  def build_key(namespace, org_id, query, params)
    fingerprint = params.empty? ? "default" : Digest::SHA256.hexdigest(params.sort.to_s)[0..11]
    "#{KEY_PREFIX}:#{namespace}:#{org_id}:#{query}:#{fingerprint}"
  end

  def scan_and_delete(pattern)
    return 0 unless redis_available?

    redis = redis_client
    deleted = 0
    cursor = "0"

    loop do
      cursor, keys = redis.scan(cursor, match: pattern, count: 100)
      redis.del(*keys) if keys.any?
      deleted += keys.size
      break if cursor == "0"
    end

    deleted
  end

  def redis_available?
    Rails.cache.is_a?(ActiveSupport::Cache::RedisCacheStore)
  end

  def redis_client
    Rails.cache.instance_variable_get(:@redis_pool)&.then { |pool|
      pool.with { |r| return r }
    }
    # Fallback: extract from connection URL
    url = ENV.fetch("REDIS_URL", "redis://localhost:6379/1")
    Redis.new(url: url)
  end
end
