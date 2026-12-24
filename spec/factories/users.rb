FactoryBot.define do
  factory :user do
    sequence(:email) { |n| "user#{n}@example.com" }
    password { "password123" }
    username { Faker::Name.first_name }
    # Localização autorizada (só com o app aberto). share_location: nil = ainda não respondeu.
    share_location { true }

    association :plan

    # Conta "em dia" com os Termos e a Política atuais (LegalDocuments), para não cair
    # na tela de novo aceite. create(:user, legal_consents: false) = conta sem aceite.
    transient do
      legal_consents { true }
    end

    after(:create) do |user, evaluator|
      user.accept_legal_terms!(context: { source: "factory" }) if evaluator.legal_consents && UserConsent.available?
    end

    trait :free_plan do
      association :plan, factory: %i[plan free]
    end
  end
end
