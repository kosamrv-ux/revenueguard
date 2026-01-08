# frozen_string_literal: true

# Runs BillingReconciler for an organization over a given period.
# Triggered by the AuditReportsController when a reconciliation report is requested,
# or scheduled monthly via sidekiq-scheduler.
class ReconcileBillingJob < ApplicationJob
  queue_as :billing
  sidekiq_options retry: 2

  # @param organization_id [Integer]
  # @param audit_report_id [Integer] the AuditReport to attach results to
  # @param period_start [String] ISO8601 date
  # @param period_end   [String] ISO8601 date
  # @param provider_charges [Array<Hash>] pre-fetched normalized charge data
  def perform(organization_id, audit_report_id, period_start, period_end, provider_charges = [])
    org    = Organization.find(organization_id)
    report = AuditReport.find(audit_report_id)

    report.update!(status: "processing")

    result = BillingReconciler.new(
      organization: org,
      period_start: Time.zone.parse(period_start),
      period_end:   Time.zone.parse(period_end),
      provider_charges: provider_charges.map(&:symbolize_keys)
    ).call

    report.update!(
      status: "completed",
      completed_at: Time.current,
      findings: serialize_findings(result),
      summary: {
        total_checked: result.total_checked,
        reconciled_count: result.reconciled_count,
        discrepancy_count: result.discrepancies.size,
        discrepancy_types: result.discrepancies.group_by(&:discrepancy_type).transform_values(&:count)
      }
    )

    Rails.logger.info(
      event: "billing_reconciliation_complete",
      organization_id: organization_id,
      audit_report_id: audit_report_id,
      total_checked: result.total_checked,
      discrepancy_count: result.discrepancies.size
    )
  rescue StandardError => e
    report&.update!(status: "failed", findings: { error: e.message })
    raise
  end

  private

  def serialize_findings(result)
    result.discrepancies.map do |d|
      {
        billing_record_id: d.billing_record_id,
        discrepancy_type: d.discrepancy_type,
        expected_amount_cents: d.expected_amount_cents,
        actual_amount_cents: d.actual_amount_cents,
        provider: d.provider,
        provider_charge_id: d.provider_charge_id,
        notes: d.notes
      }
    end
  end
end
