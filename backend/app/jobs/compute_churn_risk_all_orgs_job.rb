# frozen_string_literal: true

# ComputeChurnRiskAllOrgsJob runs nightly and dispatches a per-org
# ComputeChurnRiskJob for each organization.  The fan-out pattern
# ensures Sidekiq can process orgs in parallel across workers.
class ComputeChurnRiskAllOrgsJob < ApplicationJob
  queue_as :analytics
  sidekiq_options retry: 1

  def perform
    count = 0
    Organization.find_each do |org|
      ComputeChurnRiskJob.perform_later(org.id)
      count += 1
    end

    Rails.logger.info(
      event: "churn_risk_jobs_dispatched",
      organization_count: count
    )
  end
end
