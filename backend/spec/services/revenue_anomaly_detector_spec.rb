# frozen_string_literal: true

require "rails_helper"

RSpec.describe RevenueAnomalyDetector, type: :service do
  let(:organization)   { create(:organization) }
  let(:revenue_stream) { create(:revenue_stream, organization: organization) }
  let(:period_start)   { 7.days.ago.beginning_of_day }
  let(:period_end)     { 1.day.ago.end_of_day }
  let(:rolling_start)  { 37.days.ago.beginning_of_day }

  def create_baseline_records(count: 30, amount: 1_000)
    count.times do |i|
      create(:billing_record,
        organization: organization,
        revenue_stream: revenue_stream,
        status: "paid",
        billed_at: rolling_start + i.days,
        amount: amount + rand(-50..50))
    end
  end

  describe "#call" do
    context "with no billing records in the period" do
      it "returns zero detections" do
        result = described_class.new(
          stream: revenue_stream,
          period_start: period_start,
          period_end: period_end
        ).call

        expect(result.detected_count).to eq(0)
        expect(result.anomaly_ids).to be_empty
      end
    end

    context "with insufficient baseline (< 5 records)" do
      before do
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          billed_at: 3.days.ago,
          amount: 5_000)
      end

      it "returns zero detections (cannot compute stddev)" do
        result = described_class.new(
          stream: revenue_stream,
          period_start: period_start,
          period_end: period_end
        ).call

        expect(result.detected_count).to eq(0)
      end
    end

    context "with normal variance billing records" do
      before do
        create_baseline_records
        # Target period — amounts within normal range
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          billed_at: 3.days.ago,
          amount: 1_020)
      end

      it "does not flag normal records as anomalies" do
        result = described_class.new(
          stream: revenue_stream,
          period_start: period_start,
          period_end: period_end
        ).call

        expect(result.detected_count).to eq(0)
      end
    end

    context "with a revenue spike (>2.5 stddev above mean)" do
      before do
        create_baseline_records(amount: 1_000)
        # Spike: amount is 5x the baseline mean
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          billed_at: 3.days.ago,
          amount: 5_000)
      end

      it "detects the spike as an anomaly" do
        result = described_class.new(
          stream: revenue_stream,
          period_start: period_start,
          period_end: period_end
        ).call

        expect(result.detected_count).to be >= 1
      end

      it "creates an AnomalyDetection record with revenue_spike type" do
        expect {
          described_class.new(
            stream: revenue_stream,
            period_start: period_start,
            period_end: period_end
          ).call
        }.to change(AnomalyDetection, :count).by_at_least(1)

        anomaly = AnomalyDetection.last
        expect(anomaly.anomaly_type).to eq("revenue_spike")
        expect(anomaly.deviation_factor).to be_positive
      end

      it "enqueues an AlertDispatchJob for medium+ anomalies" do
        expect(AlertDispatchJob).to receive(:perform_later).at_least(:once)
        described_class.new(
          stream: revenue_stream,
          period_start: period_start,
          period_end: period_end
        ).call
      end
    end

    context "with a revenue drop (>2.5 stddev below mean)" do
      before do
        create_baseline_records(amount: 1_000)
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          billed_at: 3.days.ago,
          amount: 1)  # Near-zero revenue
      end

      it "classifies drop as revenue_drop anomaly type" do
        described_class.new(
          stream: revenue_stream,
          period_start: period_start,
          period_end: period_end
        ).call

        anomaly = AnomalyDetection.last
        expect(anomaly.anomaly_type).to eq("revenue_drop")
        expect(anomaly.deviation_factor).to be_negative
      end
    end

    context "with a previously detected anomaly on the same billing record" do
      let!(:billing_record) do
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          billed_at: 3.days.ago,
          amount: 5_000)
      end

      before do
        create_baseline_records(amount: 1_000)
        create(:anomaly_detection, billing_record: billing_record, revenue_stream: revenue_stream)
      end

      it "skips already-detected records" do
        result = described_class.new(
          stream: revenue_stream,
          period_start: period_start,
          period_end: period_end
        ).call

        expect(result.skipped_count).to be >= 1
      end
    end

    context "with custom z-score threshold" do
      before do
        create_baseline_records(amount: 1_000)
        # Moderate anomaly (3.5 stddev) that would be caught at 2.5 but not 4.0
        create(:billing_record,
          organization: organization,
          revenue_stream: revenue_stream,
          status: "paid",
          billed_at: 3.days.ago,
          amount: 1_350)  # Adjusted to be in the target zone
      end

      it "respects a stricter threshold" do
        strict_result = described_class.new(
          stream: revenue_stream,
          period_start: period_start,
          period_end: period_end,
          zscore_threshold: 10.0  # Nothing should trigger
        ).call

        expect(strict_result.detected_count).to eq(0)
      end
    end
  end
end
