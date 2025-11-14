# frozen_string_literal: true

FactoryBot.define do
  factory :organization do
    sequence(:name) { |n| "Acme Corp #{n}" }
    sequence(:slug) { |n| "acme-corp-#{n}" }
    billing_email   { Faker::Internet.email }
    plan            { "growth" }
    status          { "active" }
    timezone        { "UTC" }
    anomaly_threshold { 2.5 }

    trait :starter do
      plan { "starter" }
    end

    trait :enterprise do
      plan { "enterprise" }
    end

    trait :with_stripe do
      stripe_customer_id { "cus_#{Faker::Alphanumeric.alphanumeric(number: 14)}" }
    end

    trait :with_chargebee do
      chargebee_customer_id { "cbcust_#{Faker::Alphanumeric.alphanumeric(number: 14)}" }
    end

    trait :on_trial do
      trial_ends_at { 14.days.from_now }
    end

    trait :suspended do
      status { "suspended" }
    end

    trait :with_primary_stream do
      after(:create) do |org|
        create(:revenue_stream, organization: org, is_primary: true, provider: "stripe")
      end
    end
  end
end
