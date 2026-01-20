# frozen_string_literal: true

FactoryBot.define do
  factory :anomaly_detection do
    association :organization
    association :revenue_stream
    association :billing_record

    detected_at      { 1.hour.ago }
    anomaly_type     { %w[revenue_spike revenue_drop].sample }
    severity         { %w[low medium high critical].sample }
    score            { rand(0.1..0.99).round(4) }
    deviation_factor { rand(-5.0..5.0).round(4) }
    is_false_positive { false }
    metadata         { { scoring_factors: { deviation_magnitude: 0.72 }, zscore_threshold: 2.5 } }

    trait :critical do
      severity { "critical" }
      score    { rand(0.85..0.99).round(4) }
    end

    trait :acknowledged do
      acknowledged_at   { 30.minutes.ago }
      association :acknowledged_by, factory: :user
    end

    trait :false_positive do
      is_false_positive { true }
      acknowledged_at   { 1.hour.ago }
    end

    trait :revenue_spike do
      anomaly_type     { "revenue_spike" }
      deviation_factor { rand(2.5..6.0).round(4) }
    end

    trait :revenue_drop do
      anomaly_type     { "revenue_drop" }
      deviation_factor { rand(-6.0..-2.5).round(4) }
    end
  end
end
