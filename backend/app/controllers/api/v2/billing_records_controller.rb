# frozen_string_literal: true

module Api
  module V2
    # BillingRecordsController v2
    #
    # v2 changes vs v1:
    #   * Amounts now returned as { amount_cents:, currency:, amount_formatted: }
    #     instead of a single `amount` float (eliminates floating-point ambiguity).
    #   * Timezone-aware period fields: billing_period_start/end returned in ISO 8601
    #     with offset using the organization's preferred timezone.
    #   * `discrepancy` flag and `discrepancy_reason` now included inline.
    class BillingRecordsController < BaseController
      PER_PAGE = 50

      # GET /api/v2/organizations/:organization_id/billing_records
      def index
        scope = current_organization.billing_records
                                    .order(billing_period_start: :desc, id: :desc)

        scope = apply_filters(scope)
        scope = apply_cursor(scope)

        page     = scope.limit(PER_PAGE + 1).to_a
        has_more = page.size > PER_PAGE
        records  = page.first(PER_PAGE)
        next_cursor = has_more ? encode_cursor(records.last) : nil

        render_success(
          records.map { serialize(_1) },
          meta: pagination_meta(records, per_page: PER_PAGE, next_cursor:)
        )
      end

      # GET /api/v2/organizations/:organization_id/billing_records/:id
      def show
        record = current_organization.billing_records.find(params[:id])
        render_success(serialize(record))
      end

      private

      def apply_filters(scope)
        scope = scope.where(customer_id: params[:customer_id]) if params[:customer_id].present?
        scope = scope.where(currency: params[:currency].upcase) if params[:currency].present?
        scope = scope.where(flagged: true) if params[:flagged] == "true"
        scope = scope.where("billing_period_start >= ?", Date.parse(params[:from])) if params[:from].present?
        scope = scope.where("billing_period_start <= ?", Date.parse(params[:to]))   if params[:to].present?
        scope
      end

      def apply_cursor(scope)
        return scope unless params[:cursor].present?

        decoded  = JSON.parse(Base64.strict_decode64(params[:cursor]))
        scope.where("(billing_period_start, id) < (?, ?)", decoded["d"], decoded["id"])
      end

      def encode_cursor(record)
        Base64.strict_encode64({ d: record.billing_period_start.iso8601, id: record.id }.to_json)
      end

      def serialize(record)
        tz = current_organization.preferred_timezone || "UTC"
        {
          id:                   record.id,
          type:                 "billing_record",
          customer_id:          record.customer_id,
          revenue_stream_id:    record.revenue_stream_id,
          amount: {
            cents:     record.amount_cents,
            currency:  record.currency,
            formatted: format_money(record.amount_cents, record.currency)
          },
          billing_period_start: record.billing_period_start&.in_time_zone(tz)&.iso8601,
          billing_period_end:   record.billing_period_end&.in_time_zone(tz)&.iso8601,
          flagged:              record.flagged?,
          discrepancy:          record.discrepancy?,
          discrepancy_reason:   record.discrepancy_reason,
          source:               record.source,
          created_at:           record.created_at.iso8601
        }
      end

      def format_money(cents, currency)
        major = cents.to_f / 100
        "#{currency} #{format('%.2f', major)}"
      end
    end
  end
end
