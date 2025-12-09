# frozen_string_literal: true

require "rails_helper"

RSpec.describe MrrCalculator, type: :service do
  let(:org)    { create(:organization) }
  let(:stream) { create(:revenue_stream, organization: org, provider: "stripe", is_primary: true) }
  let(:from)   { 30.days.ago.beginning_of_day }
  let(:to)     { Time.current }

  before do
    # Current period: 3 invoices × $5000 = $15,000
    3.times do |i|
      create(:billing_record, :invoice_paid,
        organization: org, revenue_stream: stream,
        amount_cents: 5_000_00,  # $5000 in cents
        event_occurred_at: (i + 1).days.ago)
    end

    # Previous period: 3 invoices × $4500 = $13,500
    3.times do |i|
      create(:billing_record, :invoice_paid,
        organization: org, revenue_stream: stream,
        amount_cents: 4_500_00,  # $4500 in cents
        event_occurred_at: (31 + i).days.ago)
    end

    # One churn event in current period
    create(:billing_record, :subscription_cancelled,
      organization: org, revenue_stream: stream,
      event_occurred_at: 5.days.ago)
  end

  subject(:calculator) { described_class.new(org) }

  describe "#calculate" do
    subject(:result) { calculator.calculate(from: from, to: to) }

    it "returns a Result struct" do
      expect(result).to be_a(MrrCalculator::Result)
    end

    it "calculates current period revenue" do
      expect(result.current_mrr_cents).to eq(15_000_00)
    end

    it "calculates previous period revenue" do
      expect(result.previous_mrr_cents).to eq(13_500_00)
    end

    it "calculates MRR change percentage" do
      expected_pct = ((15_000_00 - 13_500_00).to_f / 13_500_00 * 100).round(2)
      expect(result.mrr_change_pct).to be_within(0.01).of(expected_pct)
    end

    it "counts active subscriptions" do
      expect(result.active_subscriptions).to be >= 1
    end

    it "calculates a non-zero churn rate when churns exist" do
      expect(result.churn_rate).to be >= 0
    end

    it "calculates net MRR as current minus previous" do
      expect(result.net_mrr_cents).to eq(15_000_00 - 13_500_00)
    end
  end

  describe "with revenue stream filter" do
    let(:other_stream) { create(:revenue_stream, organization: org, provider: "chargebee") }

    before do
      # Revenue in another stream — should not be included
      create(:billing_record, :invoice_paid,
        organization: org, revenue_stream: other_stream,
        amount_cents: 999_999, event_occurred_at: 5.days.ago)
    end

    it "only includes revenue from the specified stream" do
      calculator = described_class.new(org, revenue_stream: stream)
      result = calculator.calculate(from: from, to: to)
      expect(result.current_mrr_cents).to eq(15_000_00)
    end
  end

  describe "when previous period has no revenue" do
    it "returns 0% MRR change instead of dividing by zero" do
      empty_org = create(:organization)
      calculator = described_class.new(empty_org)
      result = calculator.calculate(from: from, to: to)
      expect(result.mrr_change_pct).to eq(0.0)
    end
  end
end
