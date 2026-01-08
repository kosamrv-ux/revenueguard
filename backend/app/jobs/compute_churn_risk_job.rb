# frozen_string_literal: true

# Runs ChurnRiskCalculator for all revenue streams in an organization and
# caches the results in Redis for fast dashboard access.
# Scheduled nightly via sidekiq-scheduler.
class ComputeChurnRiskJob < ApplicationJob
  queue_as :analytics
  sidekiq_options retry: 3

  def perform(organization_id)
    org = Organization.find(organization_id)

    org_result = ChurnRiskCalculator.call(organization: org)
    cache_result(org_id: organization_id, stream_id: nil, result: org_result)

    org.revenue_streams.active.find_each do |stream|
      stream_result = ChurnRiskCalculator.call(organization: org, revenue_stream: stream)
      cache_result(org_id: organization_id, stream_id: stream.id, result: stream_result)
    end

    Rails.logger.info(
      event: "churn_risk_computed",
      organization_id: organization_id,
      org_risk_tier: org_result.risk_tier,
      org_risk_score: org_result.risk_score
    )
  end

  private

  def cache_result(org_id:, stream_id:, result:)
    key = stream_id ? "churn_risk:org:#{org_id}:stream:#{stream_id}" : "churn_risk:org:#{org_id}"
    Rails.cache.write(key, result.to_h, expires_in: 25.hours)
  end
end
