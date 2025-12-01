# frozen_string_literal: true

require "rails_helper"

RSpec.describe AnomalyDetection, type: :model do
  let(:org)    { create(:organization) }
  let(:stream) { create(:revenue_stream, organization: org) }
  let(:user)   { create(:user) }

  let(:anomaly) do
    create(:anomaly_detection,
      organization: org,
      revenue_stream: stream,
      anomaly_type: "revenue_dip",
      severity: "high",
      z_score: -3.1,
      expected_value: 100_000,
      observed_value: 65_000,
      deviation_pct: -35.0,
      detected_at: 1.hour.ago)
  end

  describe "validations" do
    subject { build(:anomaly_detection, organization: org) }

    it { is_expected.to validate_presence_of(:anomaly_type) }
    it { is_expected.to validate_presence_of(:severity) }
    it { is_expected.to validate_presence_of(:detected_at) }

    it "validates anomaly_type inclusion" do
      subject.anomaly_type = "flying_pigs"
      expect(subject).not_to be_valid
    end

    it "validates severity inclusion" do
      subject.severity = "catastrophic"
      expect(subject).not_to be_valid
    end
  end

  describe "associations" do
    it { is_expected.to belong_to(:organization) }
    it { is_expected.to belong_to(:revenue_stream).optional }
    it { is_expected.to have_many(:alerts).dependent(:destroy) }
  end

  describe "#acknowledge!" do
    it "marks the anomaly as acknowledged" do
      anomaly.acknowledge!(user: user, notes: "Investigated — Stripe API delay")

      expect(anomaly.acknowledged).to be(true)
      expect(anomaly.acknowledged_by).to eq(user)
      expect(anomaly.acknowledged_at).to be_within(2.seconds).of(Time.current)
      expect(anomaly.notes).to eq("Investigated — Stripe API delay")
    end

    it "raises an error when already acknowledged" do
      anomaly.acknowledge!(user: user)
      expect { anomaly.acknowledge!(user: user) }.to raise_error(ArgumentError, /already acknowledged/)
    end
  end

  describe "#mark_false_positive!" do
    it "marks as false positive and acknowledged" do
      anomaly.mark_false_positive!(user: user, notes: "Expected seasonal dip")

      expect(anomaly.false_positive).to be(true)
      expect(anomaly.acknowledged).to be(true)
      expect(anomaly.notes).to eq("Expected seasonal dip")
    end
  end

  describe "#deviation_description" do
    it "returns a human-readable deviation description" do
      anomaly.deviation_pct = -35.0
      expect(anomaly.deviation_description).to eq("35.0% below expected")
    end

    it "handles positive deviations" do
      anomaly.deviation_pct = 47.5
      expect(anomaly.deviation_description).to eq("47.5% above expected")
    end

    it "returns N/A when deviation_pct is nil" do
      anomaly.deviation_pct = nil
      expect(anomaly.deviation_description).to eq("N/A")
    end
  end

  describe "#needs_immediate_attention?" do
    it "returns true for unacknowledged critical anomalies" do
      anomaly.severity = "critical"
      expect(anomaly.needs_immediate_attention?).to be(true)
    end

    it "returns false for high severity (not critical)" do
      anomaly.severity = "high"
      expect(anomaly.needs_immediate_attention?).to be(false)
    end

    it "returns false for acknowledged critical anomalies" do
      anomaly.severity = "critical"
      anomaly.acknowledge!(user: user)
      expect(anomaly.needs_immediate_attention?).to be(false)
    end

    it "returns false for false positives" do
      anomaly.severity = "critical"
      anomaly.mark_false_positive!(user: user)
      expect(anomaly.needs_immediate_attention?).to be(false)
    end
  end

  describe "scopes" do
    before do
      create(:anomaly_detection, organization: org, severity: "critical", acknowledged: false, detected_at: 1.day.ago)
      create(:anomaly_detection, organization: org, severity: "high", acknowledged: true,
        acknowledged_by_id: user.id, acknowledged_at: Time.current, detected_at: 2.days.ago)
      create(:anomaly_detection, organization: org, severity: "medium", false_positive: true, detected_at: 3.days.ago)
    end

    it ".unacknowledged returns only unacknowledged non-false-positive anomalies" do
      unacked = AnomalyDetection.where(organization: org).unacknowledged
      expect(unacked.map(&:acknowledged).uniq).to eq([false])
    end

    it ".critical returns only critical anomalies" do
      critical = AnomalyDetection.where(organization: org).critical
      expect(critical.map(&:severity).uniq).to eq(["critical"])
    end

    it ".not_false_positives excludes false positives" do
      results = AnomalyDetection.where(organization: org).not_false_positives
      expect(results.map(&:false_positive)).to all(be(false))
    end
  end
end

# Mini factory for anomaly detections
FactoryBot.define do
  factory :anomaly_detection do
    association :organization
    association :revenue_stream
    anomaly_type   { "revenue_dip" }
    severity       { "medium" }
    z_score        { -2.7 }
    expected_value { 90_000.0 }
    observed_value { 65_000.0 }
    deviation_pct  { -27.8 }
    detection_window { "1d" }
    detector_version { "zscore-v1" }
    acknowledged { false }
    false_positive { false }
    detected_at { 1.hour.ago }
  end
end
