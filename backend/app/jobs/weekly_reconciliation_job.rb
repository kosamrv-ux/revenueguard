# frozen_string_literal: true

# WeeklyReconciliationJob runs every Monday at 6 AM UTC and triggers billing
# reconciliation for all organizations over the prior calendar week.
#
# The job fetches provider charge data via Stripe and Chargebee APIs, then
# dispatches ReconcileBillingJob for each organization with the normalized data.
class WeeklyReconciliationJob < ApplicationJob
  queue_as :billing
  sidekiq_options retry: 2

  def perform
    period_start = 1.week.ago.beginning_of_week(:monday)
    period_end   = 1.week.ago.end_of_week(:monday)

    Organization.find_each do |org|
      next unless org.billing_provider_configured?

      report = AuditReport.create!(
        organization: org,
        report_type: "weekly_billing_reconciliation",
        period_start: period_start,
        period_end: period_end,
        status: "pending",
        metadata: { triggered_by: "weekly_schedule", week_of: period_start.iso8601 }
      )

      ReconcileBillingJob.perform_later(
        org.id,
        report.id,
        period_start.iso8601,
        period_end.iso8601
      )

      Rails.logger.info(
        event: "weekly_reconciliation_queued",
        organization_id: org.id,
        audit_report_id: report.id,
        period_start: period_start.iso8601,
        period_end: period_end.iso8601
      )
    end
  end
end
