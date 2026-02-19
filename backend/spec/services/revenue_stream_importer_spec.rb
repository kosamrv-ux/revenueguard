# frozen_string_literal: true

require "rails_helper"

RSpec.describe RevenueStreamImporter, type: :service do
  let(:organization) { create(:organization) }
  let(:user)         { create(:user) }

  def call_importer(rows)
    described_class.new(organization: organization, rows: rows, updated_by: user).call
  end

  describe "#call" do
    context "with valid rows" do
      let(:rows) do
        [
          { name: "Enterprise Monthly", stream_type: "subscription", currency: "USD", billing_interval: "monthly", threshold_pct: 15 },
          { name: "Usage API", stream_type: "usage_based", currency: "EUR", billing_interval: "monthly" }
        ]
      end

      it "creates the revenue streams" do
        expect { call_importer(rows) }.to change(RevenueStream, :count).by(2)
      end

      it "returns created count" do
        result = call_importer(rows)
        expect(result.created).to eq(2)
        expect(result.updated).to eq(0)
        expect(result.errors).to be_empty
      end
    end

    context "with a row that already exists (update)" do
      let!(:existing) do
        create(:revenue_stream,
          organization: organization,
          name: "Enterprise Monthly",
          stream_type: "subscription",
          currency: "USD")
      end

      let(:rows) do
        [{ name: "Enterprise Monthly", stream_type: "subscription", currency: "USD", billing_interval: "monthly", threshold_pct: 25 }]
      end

      it "updates the existing stream" do
        result = call_importer(rows)
        expect(result.updated).to eq(1)
        expect(result.created).to eq(0)
      end
    end

    context "with an invalid stream_type" do
      let(:rows) do
        [{ name: "Bad Stream", stream_type: "unknown", currency: "USD" }]
      end

      it "returns an error for the row" do
        result = call_importer(rows)
        expect(result.errors.size).to eq(1)
        expect(result.errors.first[:message]).to include("Invalid stream_type")
      end

      it "does not create any records" do
        expect { call_importer(rows) }.not_to change(RevenueStream, :count)
      end
    end

    context "with an invalid currency" do
      let(:rows) do
        [{ name: "Foreign Stream", stream_type: "subscription", currency: "XYZ", billing_interval: "monthly" }]
      end

      it "returns a currency validation error" do
        result = call_importer(rows)
        expect(result.errors.first[:message]).to include("Invalid currency")
      end
    end

    context "with missing billing_interval for subscription type" do
      let(:rows) do
        [{ name: "Sub Stream", stream_type: "subscription", currency: "USD" }]
      end

      it "returns a validation error" do
        result = call_importer(rows)
        expect(result.errors.first[:message]).to include("billing_interval required")
      end
    end

    context "with threshold_pct out of range" do
      let(:rows) do
        [{ name: "Threshold Stream", stream_type: "subscription", currency: "USD", billing_interval: "monthly", threshold_pct: 150 }]
      end

      it "returns a threshold validation error" do
        result = call_importer(rows)
        expect(result.errors.first[:message]).to include("threshold_pct must be between 0 and 100")
      end
    end

    context "with one_time stream without billing_interval" do
      let(:rows) do
        [{ name: "One Time Fee", stream_type: "one_time", currency: "USD" }]
      end

      it "does not require billing_interval" do
        result = call_importer(rows)
        expect(result.errors).to be_empty
        expect(result.created).to eq(1)
      end
    end

    context "with mixed valid and invalid rows" do
      let(:rows) do
        [
          { name: "Valid Stream", stream_type: "subscription", currency: "USD", billing_interval: "monthly" },
          { name: "Invalid", stream_type: "bogus", currency: "USD" }
        ]
      end

      it "creates the valid row and errors on the invalid one" do
        result = call_importer(rows)
        expect(result.created).to eq(1)
        expect(result.errors.size).to eq(1)
      end
    end

    context "with empty rows array" do
      it "returns all-zero result without raising" do
        result = call_importer([])
        expect(result.created).to eq(0)
        expect(result.updated).to eq(0)
        expect(result.errors).to be_empty
      end
    end
  end
end
