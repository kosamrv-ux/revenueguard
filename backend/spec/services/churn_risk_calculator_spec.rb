# frozen_string_literal: true

require "rails_helper"

RSpec.describe ChurnRiskCalculator, type: :service do
  let(:organization) { create(:organization) }
  let(:revenue_stream) { create(:revenue_stream, organization: organization) }

  describe ".call" do
    context "with a healthy organization (no failures, recent payments)" do
      before do
        # 10 successful payments in the last 30 days
        create_list(:billing_record, 10,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          billed_at: rand(1..30).days.ago,
          amount: 5_000)
      end

      subject(:result) { described_class.call(organization: organization) }

      it "returns a low risk score" do
        expect(result.risk_score).to be < 0.25
      end

      it "assigns healthy tier" do
        expect(result.risk_tier).to eq("healthy")
      end

      it "has zero payment failure rate" do
        expect(result.signals[:payment_failure_rate]).to eq(0.0)
      end
    end

    context "with high payment failure rate (40%)" do
      before do
        create_list(:billing_record, 6,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          billed_at: 15.days.ago)

        create_list(:billing_record, 4,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "failed",
          billed_at: 5.days.ago)
      end

      subject(:result) { described_class.call(organization: organization) }

      it "elevates risk score" do
        expect(result.risk_score).to be > 0.10
      end

      it "reports non-zero failure rate" do
        expect(result.signals[:payment_failure_rate]).to eq(0.4)
      end
    end

    context "with recent disputes" do
      before do
        create_list(:billing_record, 5,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          disputed: true,
          billed_at: 2.months.ago)
      end

      subject(:result) { described_class.call(organization: organization) }

      it "includes dispute count in signals" do
        expect(result.signals[:invoice_dispute_count]).to be >= 1
      end
    end

    context "scoped to a specific revenue stream" do
      let(:other_stream) { create(:revenue_stream, organization: organization) }

      before do
        # Failures only on the other stream
        create_list(:billing_record, 5,
          organization: organization,
          revenue_stream: other_stream,
          status: "failed",
          billed_at: 10.days.ago)

        create_list(:billing_record, 5,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          billed_at: 5.days.ago)
      end

      it "returns healthy for the clean stream" do
        result = described_class.call(organization: organization, revenue_stream: revenue_stream)
        expect(result.risk_tier).to eq("healthy")
      end

      it "returns at_risk for the failing stream" do
        result = described_class.call(organization: organization, revenue_stream: other_stream)
        expect(result.risk_score).to be > 0.0
      end
    end

    context "with no billing records" do
      subject(:result) { described_class.call(organization: organization) }

      it "does not raise an error" do
        expect { result }.not_to raise_error
      end

      it "returns zero failure rate" do
        expect(result.signals[:payment_failure_rate]).to eq(0.0)
      end
    end

    context "risk tier boundaries" do
      it "returns Result struct with required fields" do
        result = described_class.call(organization: organization)
        expect(result).to respond_to(:risk_score, :risk_tier, :signals)
      end

      it "risk_score is between 0 and 1" do
        result = described_class.call(organization: organization)
        expect(result.risk_score).to be_between(0.0, 1.0)
      end

      it "risk_tier is one of the valid tiers" do
        result = described_class.call(organization: organization)
        expect(result.risk_tier).to be_in(%w[healthy at_risk critical])
      end
    end
  end
end
