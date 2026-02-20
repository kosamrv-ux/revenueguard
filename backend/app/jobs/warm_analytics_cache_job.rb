# frozen_string_literal: true

# WarmAnalyticsCacheJob pre-populates the AnalyticsCache for all organizations
# after a billing event ingestion batch or on a scheduled basis.
#
# Called from:
#   - BillingEventConsumer after processing a batch (real-time)
#   - sidekiq-scheduler nightly (catch-all for any missed invalidations)
class WarmAnalyticsCacheJob < ApplicationJob
  queue_as :analytics
  sidekiq_options retry: 2

  def perform(organization_id = nil)
    if organization_id
      warm_org(organization_id)
    else
      Organization.find_each { |org| warm_org(org.id) }
    end
  end

  private

  def warm_org(org_id)
    AnalyticsCache.warm(org_id: org_id)
    Rails.logger.info(
      event: "analytics_cache_warmed",
      organization_id: org_id
    )
  rescue StandardError => e
    Rails.logger.error(
      event: "analytics_cache_warm_failed",
      organization_id: org_id,
      error: e.message
    )
    # Don't re-raise — cache warming failure is non-critical
  end
end
