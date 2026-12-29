FactoryBot.define do
  factory :coupon do
    sequence(:code) { |n| "CUPOM#{n}" }
    description { "Cupom de teste" }
    discount_type { "free_access" }
    duration_days { 7 }
    plan_codes { [ "gold" ] }
    usage_limit { nil }
    used_count { 0 }
    expires_at { nil }
    active { true }
  end
end
