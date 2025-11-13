# frozen_string_literal: true

module Api
  module V1
    class BillingRecordsController < ApplicationController
      include Pagy::Backend

      before_action :authorize_organization!

      def index
        records = Current.organization.billing_records
          .then { |r| apply_filters(r) }
          .order(event_occurred_at: :desc)

        pagy, paginated = pagy(records, limit: per_page)

        render json: {
          data: paginated.map { |r| serialize_billing_record(r) },
          meta: {
            total: pagy.count,
            page: pagy.page,
            per_page: pagy.limit,
            pages: pagy.pages
          }
        }
      end

      def show
        record = Current.organization.billing_records.find(params[:id])
        render json: { data: serialize_billing_record(record) }
      end

      # POST /api/v1/organizations/:organization_id/billing_records/audit
      # Kicks off an async audit report generation job
      def audit
        audit_params = params.require(:audit).permit(
          :report_type, :period_start, :period_end, :revenue_stream_id
        )

        report = Current.organization.audit_reports.build(
          audit_params.merge(requested_by: current_user)
        )

        unless report.valid?
          render json: {
            error: {
              code: "VALIDATION_ERROR",
              message: "Audit report validation failed",
              details: report.errors.map { |e| { field: e.attribute, message: e.message } }
            }
          }, status: :unprocessable_entity
          return
        end

        report.save!
        GenerateAuditReportJob.perform_later(report.id)

        render json: {
          data: {
            id: report.id,
            status: report.status,
            report_type: report.report_type,
            period_start: report.period_start,
            period_end: report.period_end,
            message: "Audit report generation started. Check status at /audit_reports/#{report.id}"
          }
        }, status: :accepted
      end

      private

      def apply_filters(scope)
        scope = scope.for_provider(params[:provider]) if params[:provider].present?
        scope = scope.for_event_type(params[:event_type]) if params[:event_type].present?
        scope = scope.where(revenue_stream_id: params[:revenue_stream_id]) if params[:revenue_stream_id].present?
        scope = scope.where(customer_id: params[:customer_id]) if params[:customer_id].present?

        if params[:from].present? && params[:to].present?
          from = Time.zone.parse(params[:from])
          to   = Time.zone.parse(params[:to])
          scope = scope.in_period(from, to)
        end

        scope
      end

      def per_page
        [[params.fetch(:per_page, 25).to_i, 1].max, 100].min
      end

      def serialize_billing_record(record)
        {
          id: record.id,
          type: "billing_record",
          attributes: {
            external_event_id: record.external_event_id,
            provider: record.provider,
            event_type: record.event_type,
            amount_cents: record.amount_cents,
            amount_dollars: record.amount_dollars,
            currency: record.currency,
            customer_id: record.customer_id,
            subscription_id: record.subscription_id,
            invoice_id: record.invoice_id,
            plan_id: record.plan_id,
            billing_period_start: record.billing_period_start&.iso8601,
            billing_period_end: record.billing_period_end&.iso8601,
            event_occurred_at: record.event_occurred_at.iso8601,
            revenue_stream_id: record.revenue_stream_id
          }
        }
      end
    end
  end
end
