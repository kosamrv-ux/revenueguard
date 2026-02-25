# frozen_string_literal: true

require "rails_helper"

RSpec.describe DetectAndAlertAnomaly do
  let(:organization)   { create(:organization) }
  let(:stream)         { create(:revenue_stream, organization: organization, status: "active") }
  let(:period_start)   { 7.days.ago.beginning_of_day }
  let(:period_end)     { 1.day.ago.end_of_day }

  def call_organizer
    described_class.call(
      stream: stream,
      period_start: period_start,
      period_end: period_end
    )
  end

  describe ".call" do
    context "with an active stream and no billing records" do
      it "succeeds without detecting any anomalies" do
        allow_any_instance_of(RevenueAnomalyDetector).to receive(:call).and_return(
          RevenueAnomalyDetector::Result.new(detected_count: 0, anomaly_ids: [], skipped_count: 0)
        )

        context = call_organizer
        expect(context).to be_success
        expect(context.detection_result.detected_count).to eq(0)
      end
    end

    context "with an inactive stream" do
      let(:stream) { create(:revenue_stream, organization: organization, status: "archived") }

      it "fails early with a descriptive message" do
        context = call_organizer
        expect(context).to be_failure
        expect(context.message).to include("inactive")
      end

      it "does not call RevenueAnomalyDetector" do
        expect(RevenueAnomalyDetector).not_to receive(:new)
        call_organizer
      end
    end

    context "when anomalies are detected" do
      let!(:anomaly) { create(:anomaly_detection, :critical, revenue_stream: stream, organization: organization) }

      before do
        allow_any_instance_of(RevenueAnomalyDetector).to receive(:call).and_return(
          RevenueAnomalyDetector::Result.new(
            detected_count: 1,
            anomaly_ids: [anomaly.id],
            skipped_count: 0
          )
        )
      end

      it "enqueues AlertDispatchJob for critical anomalies" do
        expect(AlertDispatchJob).to receive(:perform_later).with(anomaly.id)
        call_organizer
      end

      it "records detection metrics" do
        expect(MetricsCollector).to receive(:record_anomaly_detected).at_least(:once)
        call_organizer
      end
    end

    context "when stream is not a RevenueStream instance" do
      it "fails with a type error message" do
        context = described_class.call(
          stream: "not_a_stream",
          period_start: period_start,
          period_end: period_end
        )
        expect(context).to be_failure
        expect(context.message).to include("stream must be a RevenueStream instance")
      end
    end
  end
end
