# frozen_string_literal: true

FactoryBot.define do
  factory :billing_record do
    association :organization
    association :revenue_stream

    sequence(:external_event_id) { |n| "evt_#{Faker::Alphanumeric.alphanumeric(number: 14)}_#{n}" }
    provider       { "stripe" }
    event_type     { "invoice.paid" }
    amount_cents   { Faker::Number.between(from: 1000, to: 100_000) }
    currency       { "USD" }
    customer_id    { "cus_#{Faker::Alphanumeric.alphanumeric(number: 14)}" }
    subscription_id { "sub_#{Faker::Alphanumeric.alphanumeric(number: 14)}" }
    invoice_id     { "in_#{Faker::Alphanumeric.alphanumeric(number: 14)}" }
    plan_id        { "plan_growth_monthly" }
    event_occurred_at { Faker::Time.between(from: 30.days.ago, to: Time.current) }
    received_at    { Time.current }
    processed      { false }
    metadata       { {} }

    trait :stripe do
      provider { "stripe" }
    end

    trait :chargebee do
      provider { "chargebee" }
      sequence(:external_event_id) { |n| "cbevent_#{Faker::Alphanumeric.alphanumeric(number: 14)}_#{n}" }
    end

    trait :invoice_paid do
      event_type { "invoice.paid" }
    end

    trait :payment_failed do
      event_type  { "invoice.payment_failed" }
      amount_cents { 0 }
    end

    trait :subscription_cancelled do
      event_type   { "customer.subscription.deleted" }
      amount_cents { 0 }
    end

    trait :large_amount do
      amount_cents { 1_000_000 }  # $10,000 — outlier for anomaly testing
    end

    trait :processed do
      processed { true }
    end
  end
end
