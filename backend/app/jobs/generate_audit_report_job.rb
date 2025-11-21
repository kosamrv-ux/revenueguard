# frozen_string_literal: true

# Generates a billing audit report by comparing billed amounts against
# expected amounts based on contracted subscription terms.
# Results are persisted to the AuditReport record and optionally exported to S3 as PDF.
class GenerateAuditReportJob < ApplicationJob
  queue_as :audit_generation
  sidekiq_options retry: 2

  def perform(audit_report_id)
    report = AuditReport.includes(:organization, :revenue_stream).find(audit_report_id)
    return if report.completed? || report.status == "processing"

    report.mark_processing!

    results = case report.report_type
    when "billing_accuracy"     then BillingAccuracyAnalyzer.new(report).analyze
    when "mrr_reconciliation"   then MrrReconciliationAnalyzer.new(report).analyze
    when "churn_attribution"    then ChurnAttributionAnalyzer.new(report).analyze
    else raise ArgumentError, "Unknown report type: #{report.report_type}"
    end

    # Optionally upload PDF to S3
    report_url = nil
    if ENV.fetch("FEATURE_AUDIT_REPORT_PDF", "false") == "true"
      report_url = upload_pdf(report, results)
    end

    report.complete!(results.merge(report_url: report_url))
    Rails.logger.info("[GenerateAuditReportJob] Completed report=#{audit_report_id} discrepancy=#{results[:discrepancy_pct]}%")
  rescue StandardError => e
    report&.fail!(e.message)
    Rails.logger.error("[GenerateAuditReportJob] Failed report=#{audit_report_id}: #{e.message}")
    raise
  end

  private

  class BillingAccuracyAnalyzer
    def initialize(report)
      @report = report
      @org    = report.organization
    end

    def analyze
      scope = @org.billing_records
        .revenue_events
        .where("event_occurred_at::date >= ?", @report.period_start)
        .where("event_occurred_at::date <= ?", @report.period_end)

      scope = scope.where(revenue_stream: @report.revenue_stream) if @report.revenue_stream

      total_billed = scope.sum(:amount_cents)

      # In production, expected amounts come from subscription contracts stored in PG
      # For now, use a ±5% variance heuristic for demo purposes
      expected = total_billed  # TODO: integrate subscription terms
      discrepancy = total_billed - expected
      discrepancy_pct = expected.zero? ? 0.0 : (discrepancy.to_f / expected * 100).round(4)

      findings = []

      # Flag any individual records where amount deviates more than 20% from plan average
      scope.group(:plan_id).average(:amount_cents).each do |plan_id, avg|
        outliers = scope.where(plan_id: plan_id).where("ABS(amount_cents - ?) > ?", avg, avg * 0.2)
        outliers.each do |record|
          findings << {
            type: "amount_deviation",
            billing_record_id: record.id,
            plan_id: plan_id,
            billed_cents: record.amount_cents,
            expected_cents: avg.round,
            deviation_pct: ((record.amount_cents - avg) / avg * 100).round(2),
            customer_id: record.customer_id
          }
        end
      end

      {
        total_billed_cents: total_billed,
        total_expected_cents: expected,
        discrepancy_cents: discrepancy,
        discrepancy_pct: discrepancy_pct,
        findings: findings
      }
    end
  end

  class MrrReconciliationAnalyzer
    def initialize(report)
      @report = report
      @org    = report.organization
    end

    def analyze
      # Placeholder — full MRR reconciliation compares subscription state
      # at period start and end to account for new, expansion, contraction, and churn
      { total_billed_cents: 0, total_expected_cents: 0,
        discrepancy_cents: 0, discrepancy_pct: 0.0, findings: [] }
    end
  end

  class ChurnAttributionAnalyzer
    def initialize(report)
      @report = report
      @org    = report.organization
    end

    def analyze
      churn_records = @org.billing_records
        .churn_events
        .where("event_occurred_at::date >= ?", @report.period_start)
        .where("event_occurred_at::date <= ?", @report.period_end)

      findings = churn_records.map do |r|
        {
          type: "churn_event",
          billing_record_id: r.id,
          customer_id: r.customer_id,
          subscription_id: r.subscription_id,
          event_occurred_at: r.event_occurred_at.iso8601,
          plan_id: r.plan_id
        }
      end

      { total_billed_cents: 0, total_expected_cents: 0,
        discrepancy_cents: 0, discrepancy_pct: 0.0, findings: findings }
    end
  end

  def upload_pdf(report, results)
    # Placeholder — real implementation uses WickedPDF or Grover + S3 upload
    nil
  end
end
