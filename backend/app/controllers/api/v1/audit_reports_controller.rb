# frozen_string_literal: true

module Api
  module V1
    class AuditReportsController < ApplicationController
      include Pagy::Backend

      before_action :authorize_organization!
      before_action :require_analyst_role!, only: %i[create]
      before_action :load_report, only: %i[show]

      def index
        reports = Current.organization.audit_reports.recent

        pagy, paginated = pagy(reports, limit: per_page)

        render json: {
          data: paginated.map { |r| serialize_report(r) },
          meta: {
            total: pagy.count,
            page: pagy.page,
            per_page: pagy.limit,
            pages: pagy.pages
          }
        }
      end

      def show
        render json: { data: serialize_report(@report, detailed: true) }
      end

      def create
        report = Current.organization.audit_reports.build(
          report_params.merge(requested_by: current_user)
        )

        unless report.valid?
          render json: {
            error: {
              code: "VALIDATION_ERROR",
              message: report.errors.full_messages.first,
              details: report.errors.map { |e| { field: e.attribute, message: e.message } }
            }
          }, status: :unprocessable_entity
          return
        end

        report.save!
        GenerateAuditReportJob.perform_later(report.id)

        render json: { data: serialize_report(report) }, status: :accepted
      end

      private

      def load_report
        @report = Current.organization.audit_reports.find(params[:id])
      end

      def report_params
        params.require(:audit_report).permit(
          :report_type, :period_start, :period_end, :revenue_stream_id
        )
      end

      def require_analyst_role!
        unless current_user.analyst_of?(Current.organization)
          render json: {
            error: { code: "FORBIDDEN", message: "Analysts and owners can request audit reports" }
          }, status: :forbidden
        end
      end

      def per_page
        [[params.fetch(:per_page, 10).to_i, 1].max, 50].min
      end

      def serialize_report(report, detailed: false)
        base = {
          id: report.id,
          type: "audit_report",
          attributes: {
            report_type: report.report_type,
            status: report.status,
            period_start: report.period_start.to_s,
            period_end: report.period_end.to_s,
            total_billed_cents: report.total_billed_cents,
            total_expected_cents: report.total_expected_cents,
            discrepancy_cents: report.discrepancy_cents,
            discrepancy_pct: report.discrepancy_pct,
            findings_count: report.findings_count,
            report_url: report.report_url,
            completed_at: report.completed_at&.iso8601,
            created_at: report.created_at.iso8601,
            revenue_stream_id: report.revenue_stream_id,
            requested_by: report.requested_by&.full_name
          }
        }

        base[:attributes][:findings] = report.findings if detailed
        base
      end
    end
  end
end
