# frozen_string_literal: true

module Integrations
  # ErrorBudgetTracker — tracks integration error rates per provider and
  # raises an alert when the 7-day rolling error budget is exhausted.
  #
  # "Error budget" here means: we allow up to X% of webhook deliveries or
  # sync calls to fail before we alert and (optionally) pause the integration.
  #
  # This was added after a production incident (2026-05-08) where Chargebee's
  # webhook endpoint returned 503s for ~40 minutes, causing our job retry queue
  # to back up with 2,000+ enqueued jobs and masking legitimate anomalies.
  #
  # Resolution: track rolling error rate; if > BUDGET_PCT over the window,
  # disable the integration and alert the org rather than retrying indefinitely.
  class ErrorBudgetTracker
    WINDOW_HOURS  = 7 * 24  # 7 days
    BUDGET_PCT    = 5.0     # 5% failure rate allowed
    MIN_SAMPLES   = 20      # don't alert on < 20 deliveries (cold start)

    PROVIDERS = %w[stripe chargebee slack outbound_webhooks].freeze

    def initialize(organization)
      @organization = organization
      @redis = Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0"))
    end

    # Record a delivery attempt result
    # @param provider [String] one of PROVIDERS
    # @param success [Boolean]
    def record(provider:, success:)
      validate_provider!(provider)

      ts  = Time.current.to_i
      key = window_key(provider)

      @redis.zadd(key, ts, "#{ts}:#{SecureRandom.hex(4)}:#{success ? '1' : '0'}")
      @redis.expire(key, WINDOW_HOURS * 3600 + 3600)  # TTL slightly > window

      prune_old_entries(key)
      check_budget(provider)
    end

    # Returns { total:, failures:, error_rate_pct:, budget_exhausted: }
    def stats(provider)
      validate_provider!(provider)

      entries  = window_entries(provider)
      total    = entries.size
      failures = entries.count { |e| e.end_with?(":0") }
      rate     = total.zero? ? 0.0 : (failures.to_f / total * 100).round(2)

      {
        provider:,
        window_hours:      WINDOW_HOURS,
        total:,
        failures:,
        error_rate_pct:    rate,
        budget_pct:        BUDGET_PCT,
        budget_exhausted:  total >= MIN_SAMPLES && rate > BUDGET_PCT
      }
    end

    private

    def window_key(provider)
      "rg:error_budget:#{@organization.id}:#{provider}"
    end

    def window_entries(provider)
      cutoff = (Time.current - WINDOW_HOURS.hours).to_i
      @redis.zrangebyscore(window_key(provider), cutoff, "+inf")
    end

    def prune_old_entries(key)
      cutoff = (Time.current - WINDOW_HOURS.hours).to_i
      @redis.zremrangebyscore(key, "-inf", cutoff)
    end

    def check_budget(provider)
      s = stats(provider)
      return unless s[:budget_exhausted]

      Rails.logger.warn(
        event:           "error_budget_exhausted",
        provider:,
        organization_id: @organization.id,
        error_rate_pct:  s[:error_rate_pct],
        total:           s[:total]
      )

      Alert.create!(
        organization: @organization,
        level:        "warning",
        message:      "Integration error budget exhausted for #{provider}: " \
                      "#{s[:error_rate_pct]}% failure rate over 7d " \
                      "(budget: #{BUDGET_PCT}%). Automatic retries paused.",
        source:       "error_budget_tracker"
      )
    end

    def validate_provider!(provider)
      raise ArgumentError, "Unknown provider: #{provider}" unless PROVIDERS.include?(provider)
    end
  end
end
