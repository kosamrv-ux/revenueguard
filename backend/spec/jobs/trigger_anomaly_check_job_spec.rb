# frozen_string_literal: true

require "rails_helper"

RSpec.describe TriggerAnomalyCheckJob, type: :job do
  let(:org)    { create(:organization, anomaly_threshold: 2.5) }
  let(:stream) { create(:revenue_stream, organization: org, provider: "stripe", is_primary: true) }

  describe "#perform" do
    context "when there are insufficient baseline samples" do
      it "does not create an anomaly detection" do
        # Only 5 records — below MIN_SAMPLES (10)
        create_list(:billing_record, 5, :invoice_paid, organization: org, revenue_stream: stream,
          amount_cents: 5000, processed: true)
        record = create(:billing_record, :invoice_paid, organization: org, revenue_stream: stream,
          amount_cents: 5000)

        expect {
          described_class.new.perform(record.id)
        }.not_to change(AnomalyDetection, :count)
      end
    end

    context "when amount is within normal range" do
      before do
        # Create 15 normal records with consistent amount (~$5000 each)
        create_list(:billing_record, 15, :invoice_paid, organization: org, revenue_stream: stream,
          amount_cents: 5000, processed: true,
          event_occurred_at: rand(1..29).days.ago)
      end

      it "does not create an anomaly detection" do
        record = create(:billing_record, :invoice_paid, organization: org, revenue_stream: stream,
          amount_cents: 5200)  # slightly above average, z-score << 2.5

        expect {
          described_class.new.perform(record.id)
        }.not_to change(AnomalyDetection, :count)
      end

      it "marks the record as processed" do
        record = create(:billing_record, :invoice_paid, organization: org, revenue_stream: stream,
          amount_cents: 5100)

        described_class.new.perform(record.id)
        expect(record.reload.processed).to be(true)
      end
    end

    context "when amount is a statistical outlier (z-score >= threshold)" do
      before do
        # Consistent baseline: 20 records around $5000 with low variance
        20.times do |i|
          create(:billing_record, :invoice_paid, organization: org, revenue_stream: stream,
            amount_cents: 5000 + rand(-100..100), processed: true,
            event_occurred_at: (i + 1).days.ago)
        end
      end

      it "creates an anomaly detection for a large revenue dip" do
        outlier_record = create(:billing_record, :invoice_paid, organization: org,
          revenue_stream: stream, amount_cents: 100)  # massive dip from $5000 baseline

        expect {
          described_class.new.perform(outlier_record.id)
        }.to change(AnomalyDetection, :count).by(1)

        anomaly = AnomalyDetection.last
        expect(anomaly.anomaly_type).to eq("revenue_dip")
        expect(anomaly.severity).to be_in(%w[high critical])
        expect(anomaly.z_score).to be_negative
        expect(anomaly.organization).to eq(org)
      end

      it "enqueues AlertDispatchJob after creating anomaly" do
        outlier_record = create(:billing_record, :invoice_paid, organization: org,
          revenue_stream: stream, amount_cents: 100)

        expect {
          described_class.new.perform(outlier_record.id)
        }.to have_enqueued_job(AlertDispatchJob)
      end
    end

    context "when billing record is not found" do
      it "logs a warning and does not raise" do
        expect {
          described_class.new.perform(999_999_999)
        }.not_to raise_error
      end
    end

    context "when event is not a revenue event" do
      it "skips anomaly check for churn events" do
        record = create(:billing_record, :subscription_cancelled, organization: org, revenue_stream: stream)

        expect {
          described_class.new.perform(record.id)
        }.not_to change(AnomalyDetection, :count)
      end
    end
  end
end
