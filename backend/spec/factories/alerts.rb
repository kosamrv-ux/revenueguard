# frozen_string_literal: true

FactoryBot.define do
  factory :alert do
    association :organization
    association :anomaly_detection

    channel    { %w[email slack pagerduty].sample }
    severity   { anomaly_detection&.severity || "medium" }
    status     { "sent" }
    sent_at    { 30.minutes.ago }
    metadata   { { message: "Revenue anomaly detected on #{Faker::Company.name}" } }

    trait :pending do
      status  { "pending" }
      sent_at { nil }
    end

    trait :resolved do
      status      { "resolved" }
      resolved_at { 10.minutes.ago }
      association :resolved_by, factory: :user
    end

    trait :critical do
      severity { "critical" }
      channel  { "pagerduty" }
    end

    trait :slack do
      channel { "slack" }
    end

    trait :email do
      channel { "email" }
    end
  end
end
