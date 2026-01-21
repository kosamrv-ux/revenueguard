# frozen_string_literal: true

require "rails_helper"

RSpec.describe AnomalyScorer do
  let(:standard_stream) { build_stubbed(:revenue_stream, metadata: {}) }
  let(:enterprise_stream) { build_stubbed(:revenue_stream, metadata: { "tier" => "enterprise" }) }

  describe ".call" do
    context "with a low-deviation event" do
      subject(:result) do
        described_class.call(deviation: 1.5, stream: standard_stream)
      end

      it "returns a score below the medium threshold" do
        expect(result.score).to be < 0.40
      end

      it "assigns low severity" do
        expect(result.severity).to eq("low")
      end
    end

    context "with a high-deviation event (z-score 4.0)" do
      subject(:result) do
        described_class.call(deviation: 4.0, stream: standard_stream)
      end

      it "returns a high score" do
        expect(result.score).to be >= 0.65
      end

      it "assigns high or critical severity" do
        expect(result.severity).to be_in(%w[high critical])
      end

      it "includes deviation_magnitude in factors" do
        expect(result.factors).to have_key(:deviation_magnitude)
      end
    end

    context "with a critical-deviation event (z-score 5.0)" do
      subject(:result) do
        described_class.call(deviation: 5.0, stream: standard_stream)
      end

      it "caps score at 1.0" do
        expect(result.score).to be <= 1.0
      end

      it "assigns critical severity" do
        expect(result.severity).to eq("critical")
      end
    end

    context "with an enterprise tier stream" do
      subject(:result) do
        described_class.call(deviation: 3.0, stream: enterprise_stream)
      end

      it "applies enterprise amplification factor" do
        standard_result = described_class.call(deviation: 3.0, stream: standard_stream)
        expect(result.score).to be > standard_result.score
      end

      it "includes enterprise_amplification in factors" do
        expect(result.factors).to have_key(:enterprise_amplification)
      end
    end

    context "when the same pattern recurred within 14 days" do
      subject(:result) do
        described_class.call(
          deviation: 3.5,
          stream: standard_stream,
          recurrence_within_14d: true
        )
      end

      it "applies recurrence discount" do
        fresh_result = described_class.call(deviation: 3.5, stream: standard_stream, recurrence_within_14d: false)
        expect(result.score).to be < fresh_result.score
      end

      it "includes recurrence_discount in factors" do
        expect(result.factors).to have_key(:recurrence_discount)
      end
    end

    context "with alert fatigue guard triggered (>5 anomalies in 24h)" do
      subject(:result) do
        described_class.call(
          deviation: 5.0,
          stream: standard_stream,
          recent_anomaly_count_24h: 6
        )
      end

      it "caps score at 0.6" do
        expect(result.score).to be <= 0.60
      end

      it "includes fatigue_cap in factors" do
        expect(result.factors).to have_key(:fatigue_cap)
      end
    end

    context "with negative deviation (revenue drop)" do
      subject(:result) do
        described_class.call(deviation: -4.0, stream: standard_stream)
      end

      it "treats magnitude of deviation for scoring" do
        positive_result = described_class.call(deviation: 4.0, stream: standard_stream)
        expect(result.score).to eq(positive_result.score)
      end
    end
  end

  describe "SEVERITY_THRESHOLDS" do
    it "covers the full 0–1 range" do
      expect(described_class::SEVERITY_THRESHOLDS.values.min).to eq(0.0)
      expect(described_class::SEVERITY_THRESHOLDS.values.max).to be < 1.0
    end

    it "has all expected severity levels" do
      expect(described_class::SEVERITY_THRESHOLDS.keys).to contain_exactly(:critical, :high, :medium, :low)
    end
  end
end
