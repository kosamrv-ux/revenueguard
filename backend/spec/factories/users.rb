# frozen_string_literal: true

FactoryBot.define do
  factory :user do
    first_name { Faker::Name.first_name }
    last_name  { Faker::Name.last_name }
    sequence(:email) { |n| "user#{n}@example.com" }
    password           { "Password1!" }
    password_confirmation { "Password1!" }
    confirmed_at { Time.current }
    jti { SecureRandom.uuid }

    trait :unconfirmed do
      confirmed_at { nil }
    end

    factory :owner_user do
      after(:create) do |user, evaluator|
        if evaluator.respond_to?(:organization) && evaluator.organization
          create(:membership, user: user, organization: evaluator.organization, role: "owner")
        end
      end
    end
  end
end
