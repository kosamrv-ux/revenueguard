# frozen_string_literal: true

require "rails_helper"

RSpec.describe BillingReconciler, type: :service do
  let(:organization)   { create(:organization) }
  let(:revenue_stream) { create(:revenue_stream, organization: organization) }
  let(:period_start)   { 30.days.ago.beginning_of_day }
  let(:period_end)     { 1.day.ago.end_of_day }

  def make_charge(external_id:, amount_cents:, currency: "USD")
    { external_id: external_id, amount_cents: amount_cents, currency: currency, id: "ch_#{external_id}" }
  end

  describe "#call" do
    context "with all records matching provider charges exactly" do
      let!(:records) do
        [1, 2, 3].map do |i|
          create(:billing_record,
            organization: organization,
            revenue_stream: revenue_stream,
            external_id: "ext_#{i}",
            amount_cents: 10_000,
            currency: "USD",
            status: "paid",
            billed_at: (i * 5).days.ago)
        end
      end

      let(:provider_charges) do
        [1, 2, 3].map { |i| make_charge(external_id: "ext_#{i}", amount_cents: 10_000) }
      end

      subject(:result) do
        described_class.new(
          organization: organization,
          period_start: period_start,
          period_end: period_end,
          provider_charges: provider_charges
        ).call
      end

      it "reports all records as reconciled" do
        expect(result.reconciled_count).to eq(3)
      end

      it "reports zero discrepancies" do
        expect(result.discrepancies).to be_empty
      end

      it "reports correct total_checked" do
        expect(result.total_checked).to eq(3)
      end
    end

    context "with a missing charge (record exists, no provider match)" do
      let!(:record) do
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          external_id: "ext_missing",
          amount_cents: 5_000,
          currency: "USD",
          status: "paid",
          billed_at: 10.days.ago)
      end

      subject(:result) do
        described_class.new(
          organization: organization,
          period_start: period_start,
          period_end: period_end,
          provider_charges: []  # No charges provided
        ).call
      end

      it "identifies the missing_charge discrepancy" do
        expect(result.discrepancies.size).to eq(1)
        expect(result.discrepancies.first.discrepancy_type).to eq("missing_charge")
      end

      it "references the correct billing record" do
        expect(result.discrepancies.first.billing_record_id).to eq(record.id)
      end
    end

    context "with an amount mismatch exceeding tolerance" do
      let!(:record) do
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          external_id: "ext_mismatch",
          amount_cents: 10_000,
          currency: "USD",
          status: "paid",
          billed_at: 5.days.ago)
      end

      # Provider charged $98.99 instead of $100.00
      let(:provider_charges) { [make_charge(external_id: "ext_mismatch", amount_cents: 9_899)] }

      subject(:result) do
        described_class.new(
          organization: organization,
          period_start: period_start,
          period_end: period_end,
          provider_charges: provider_charges
        ).call
      end

      it "identifies the amount_mismatch discrepancy" do
        expect(result.discrepancies.first.discrepancy_type).to eq("amount_mismatch")
      end

      it "reports expected and actual amounts" do
        d = result.discrepancies.first
        expect(d.expected_amount_cents).to eq(10_000)
        expect(d.actual_amount_cents).to eq(9_899)
      end
    end

    context "with amounts within tolerance ($0.01)" do
      let!(:record) do
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          external_id: "ext_ok",
          amount_cents: 10_000,
          currency: "USD",
          status: "paid",
          billed_at: 5.days.ago)
      end

      # $0.01 difference — within tolerance
      let(:provider_charges) { [make_charge(external_id: "ext_ok", amount_cents: 10_001)] }

      it "reconciles without flagging" do
        result = described_class.new(
          organization: organization,
          period_start: period_start,
          period_end: period_end,
          provider_charges: provider_charges
        ).call

        expect(result.discrepancies).to be_empty
        expect(result.reconciled_count).to eq(1)
      end
    end

    context "with a duplicate charge (two charges for same external_id)" do
      let!(:record) do
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          external_id: "ext_dup",
          amount_cents: 10_000,
          currency: "USD",
          status: "paid",
          billed_at: 3.days.ago)
      end

      let(:provider_charges) do
        [
          make_charge(external_id: "ext_dup", amount_cents: 10_000),
          make_charge(external_id: "ext_dup", amount_cents: 10_000)
        ].tap { |c| c.last[:id] = "ch_duplicate_#{rand}" }
      end

      it "flags as duplicate_charge" do
        result = described_class.new(
          organization: organization,
          period_start: period_start,
          period_end: period_end,
          provider_charges: provider_charges
        ).call

        expect(result.discrepancies.first.discrepancy_type).to eq("duplicate_charge")
      end
    end

    context "with a currency mismatch" do
      let!(:record) do
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          external_id: "ext_cur",
          amount_cents: 10_000,
          currency: "USD",
          status: "paid",
          billed_at: 3.days.ago)
      end

      let(:provider_charges) { [make_charge(external_id: "ext_cur", amount_cents: 10_000, currency: "EUR")] }

      it "identifies currency_mismatch" do
        result = described_class.new(
          organization: organization,
          period_start: period_start,
          period_end: period_end,
          provider_charges: provider_charges
        ).call

        expect(result.discrepancies.first.discrepancy_type).to eq("currency_mismatch")
      end
    end

    context "with records outside the period" do
      let!(:_old_record) do
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          external_id: "ext_old",
          amount_cents: 5_000,
          status: "paid",
          billed_at: 60.days.ago)
      end

      it "excludes records outside the period" do
        result = described_class.new(
          organization: organization,
          period_start: period_start,
          period_end: period_end,
          provider_charges: []
        ).call

        expect(result.total_checked).to eq(0)
      end
    end
  end
end
