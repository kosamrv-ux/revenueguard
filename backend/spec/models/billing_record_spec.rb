# frozen_string_literal: true

require "rails_helper"

RSpec.describe BillingRecord, type: :model do
  describe "validations" do
    subject(:record) { build(:billing_record) }

    it { is_expected.to validate_presence_of(:external_event_id) }
    it { is_expected.to validate_presence_of(:provider) }
    it { is_expected.to validate_presence_of(:event_type) }
    it { is_expected.to validate_presence_of(:amount_cents) }
    it { is_expected.to validate_presence_of(:event_occurred_at) }
    it { is_expected.to validate_inclusion_of(:provider).in_array(%w[stripe chargebee manual]) }

    it "validates uniqueness of external_event_id scoped to organization and provider" do
      existing = create(:billing_record)
      duplicate = build(:billing_record,
        organization: existing.organization,
        external_event_id: existing.external_event_id,
        provider: existing.provider)
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:external_event_id]).to include("event already processed")
    end

    it "allows the same external_event_id across different organizations" do
      record1 = create(:billing_record)
      record2 = build(:billing_record,
        external_event_id: record1.external_event_id,
        provider: record1.provider)  # different org
      expect(record2).to be_valid
    end
  end

  describe "associations" do
    it { is_expected.to belong_to(:organization) }
    it { is_expected.to belong_to(:revenue_stream).optional }
  end

  describe "#amount_dollars" do
    it "converts cents to dollars" do
      record = build(:billing_record, amount_cents: 4999)
      expect(record.amount_dollars).to eq(49.99)
    end
  end

  describe "#revenue_event?" do
    it "returns true for invoice.paid" do
      record = build(:billing_record, event_type: "invoice.paid")
      expect(record.revenue_event?).to be(true)
    end

    it "returns false for subscription.deleted" do
      record = build(:billing_record, event_type: "customer.subscription.deleted")
      expect(record.revenue_event?).to be(false)
    end

    it "returns false for invoice.payment_failed" do
      record = build(:billing_record, event_type: "invoice.payment_failed")
      expect(record.revenue_event?).to be(false)
    end
  end

  describe "#churn_event?" do
    it "returns true for subscription.deleted" do
      record = build(:billing_record, event_type: "customer.subscription.deleted")
      expect(record.churn_event?).to be(true)
    end

    it "returns false for invoice.paid" do
      record = build(:billing_record, event_type: "invoice.paid")
      expect(record.churn_event?).to be(false)
    end
  end

  describe ".total_revenue_cents" do
    let(:org) { create(:organization) }
    let(:stream) { create(:revenue_stream, organization: org) }
    let(:from) { 30.days.ago }
    let(:to)   { Time.current }

    before do
      create(:billing_record, :invoice_paid, organization: org, revenue_stream: stream,
        amount_cents: 5000, event_occurred_at: 5.days.ago)
      create(:billing_record, :invoice_paid, organization: org, revenue_stream: stream,
        amount_cents: 3000, event_occurred_at: 10.days.ago)
      create(:billing_record, :subscription_cancelled, organization: org, revenue_stream: stream,
        amount_cents: 0, event_occurred_at: 3.days.ago)
    end

    it "sums only revenue events in the date range" do
      total = BillingRecord.where(organization: org).total_revenue_cents(from: from, to: to)
      expect(total).to eq(8000)
    end

    it "excludes events outside the date range" do
      old_record = create(:billing_record, :invoice_paid, organization: org,
        amount_cents: 9999, event_occurred_at: 60.days.ago)
      total = BillingRecord.where(organization: org).total_revenue_cents(from: from, to: to)
      expect(total).to eq(8000)  # old_record excluded
    end
  end

  describe "callbacks" do
    it "enqueues TriggerAnomalyCheckJob after create" do
      expect {
        create(:billing_record)
      }.to have_enqueued_job(TriggerAnomalyCheckJob)
    end
  end
end
