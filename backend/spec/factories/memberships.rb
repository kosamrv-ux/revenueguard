# frozen_string_literal: true

FactoryBot.define do
  factory :membership do
    association :organization
    association :user
    role { "viewer" }

    trait :owner do
      role { "owner" }
    end

    trait :analyst do
      role { "analyst" }
    end

    trait :viewer do
      role { "viewer" }
    end

    trait :accepted do
      accepted_at { Time.current }
      invited_at  { 1.day.ago }
    end
  end

  factory :revenue_stream do
    association :organization
    sequence(:name) { |n| "Revenue Stream #{n}" }
    provider   { "stripe" }
    currency   { "USD" }
    is_primary { false }
    status     { "active" }
    provider_product_ids { [] }
    alert_policy { {} }

    trait :primary do
      is_primary { true }
    end

    trait :chargebee do
      provider { "chargebee" }
    end

    trait :inactive do
      status { "inactive" }
    end
  end
end
