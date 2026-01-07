# frozen_string_literal: true

# BillingReconciler compares billing records ingested via Kafka consumers
# against the authoritative charge records from payment providers (Stripe,
# Chargebee) and surfaces discrepancies.
#
# Discrepancy types:
#   - missing_charge:   A billing record exists in our DB but no matching
#                       charge found in the provider's API response.
#   - amount_mismatch:  Charge found but the amounts differ by more than
#                       the configured tolerance (default: $0.01).
#   - duplicate_charge: Multiple provider charges map to the same billing
#                       record within a 24-hour window.
#   - currency_mismatch: Charge currency differs from stream's base currency.
#
# Results are attached to an AuditReport record.
class BillingReconciler
  AMOUNT_TOLERANCE_CENTS = 1  # $0.01

  DiscrepancyReport = Struct.new(
    :billing_record_id,
    :discrepancy_type,
    :expected_amount_cents,
    :actual_amount_cents,
    :provider,
    :provider_charge_id,
    :notes,
    keyword_init: true
  )

  Result = Struct.new(:total_checked, :discrepancies, :reconciled_count, keyword_init: true)

  def initialize(organization:, period_start:, period_end:, provider_charges:)
    @organization    = organization
    @period_start    = period_start
    @period_end      = period_end
    @provider_charges = provider_charges  # Array of normalized charge hashes
  end

  def call
    records = BillingRecord.where(
      organization: @organization,
      billed_at: @period_start..@period_end
    ).includes(:revenue_stream)

    charge_index = build_charge_index

    discrepancies    = []
    reconciled_count = 0

    records.find_each do |record|
      charges = charge_index[record.external_id] || []

      if charges.empty?
        discrepancies << DiscrepancyReport.new(
          billing_record_id: record.id,
          discrepancy_type: "missing_charge",
          expected_amount_cents: record.amount_cents,
          actual_amount_cents: nil,
          provider: record.provider,
          provider_charge_id: nil,
          notes: "No matching charge found in provider data for external_id=#{record.external_id}"
        )
        next
      end

      if charges.size > 1
        discrepancies << DiscrepancyReport.new(
          billing_record_id: record.id,
          discrepancy_type: "duplicate_charge",
          expected_amount_cents: record.amount_cents,
          actual_amount_cents: charges.sum { |c| c[:amount_cents] },
          provider: record.provider,
          provider_charge_id: charges.map { |c| c[:id] }.join(", "),
          notes: "#{charges.size} charges found for same external_id"
        )
        next
      end

      charge = charges.first

      if record.currency != charge[:currency]
        discrepancies << DiscrepancyReport.new(
          billing_record_id: record.id,
          discrepancy_type: "currency_mismatch",
          expected_amount_cents: record.amount_cents,
          actual_amount_cents: charge[:amount_cents],
          provider: record.provider,
          provider_charge_id: charge[:id],
          notes: "Expected #{record.currency}, got #{charge[:currency]}"
        )
        next
      end

      diff = (record.amount_cents - charge[:amount_cents]).abs
      if diff > AMOUNT_TOLERANCE_CENTS
        discrepancies << DiscrepancyReport.new(
          billing_record_id: record.id,
          discrepancy_type: "amount_mismatch",
          expected_amount_cents: record.amount_cents,
          actual_amount_cents: charge[:amount_cents],
          provider: record.provider,
          provider_charge_id: charge[:id],
          notes: "Delta: #{diff} cents (tolerance: #{AMOUNT_TOLERANCE_CENTS} cents)"
        )
        next
      end

      reconciled_count += 1
    end

    Result.new(
      total_checked: records.count,
      discrepancies: discrepancies,
      reconciled_count: reconciled_count
    )
  end

  private

  def build_charge_index
    # Index by external_id for O(1) lookup
    @provider_charges.each_with_object(Hash.new { |h, k| h[k] = [] }) do |charge, idx|
      idx[charge[:external_id]] << charge
    end
  end
end
