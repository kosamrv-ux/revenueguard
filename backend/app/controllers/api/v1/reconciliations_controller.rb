# frozen_string_literal: true

module Api
  module V1
    # POST /api/v1/organizations/:organization_id/reconciliations
    #   Triggers a billing reconciliation job for the given date range.
    #   Returns an AuditReport ID that clients can poll for results.
    #
    # GET  /api/v1/organizations/:organization_id/reconciliations/:id
    #   Returns the status and results of a reconciliation run.
    class ReconciliationsController < BaseController
      before_action :authorize_organization!

      def create
        authorize! :create, AuditReport

        org = Current.organization

        period_start = Date.parse(params.require(:period_start)).beginning_of_day
        period_end   = Date.parse(params.require(:period_end)).end_of_day

        if (period_end - period_start).to_i > 366
          return render json: {
            error: { code: "INVALID_PERIOD", message: "Reconciliation period cannot exceed 366 days" }
          }, status: :unprocessable_entity
        end

        report = AuditReport.create!(
          organization: org,
          created_by: Current.user,
          report_type: "billing_reconciliation",
          period_start: period_start,
          period_end: period_end,
          status: "pending",
          metadata: { requested_at: Time.current.iso8601, provider: params[:provider] || "all" }
        )

        ReconcileBillingJob.perform_later(
          org.id,
          report.id,
          period_start.iso8601,
          period_end.iso8601
        )

        render json: {
          data: {
            id: report.id,
            status: report.status,
            period_start: period_start.iso8601,
            period_end: period_end.iso8601
          },
          meta: { message: "Reconciliation job queued. Poll /reconciliations/#{report.id} for results." }
        }, status: :accepted
      end

      def show
        org    = Current.organization
        report = org.audit_reports.find(params[:id])

        authorize! :show, report

        render json: {
          data: {
            id: report.id,
            status: report.status,
            period_start: report.period_start,
            period_end: report.period_end,
            completed_at: report.completed_at,
            summary: report.summary,
            findings: report.status == "completed" ? report.findings : nil
          }
        }
      end

      private

      def authorize!(action, record)
        policy = AuditReportPolicy.new(Current.user, record)
        raise Pundit::NotAuthorizedError unless policy.public_send(:"#{action}?")
      end
    end
  end
end
