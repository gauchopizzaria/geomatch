require "rails_helper"

# Idade mínima de 18 anos no model (Passo 2 das correções LGPD)
RSpec.describe User, "idade mínima" do
  include ActiveSupport::Testing::TimeHelpers

  let!(:free_plan) { create(:plan, :free) }

  around { |example| travel_to(Date.new(2026, 12, 24)) { example.run } }

  def build_with(date)
    build(:user, plan: free_plan, birthdate: date)
  end

  def birthdate_errors(date)
    user = build_with(date)
    user.validate
    user.errors[:birthdate]
  end

  it "18 anos completos hoje: aceita" do
    expect(build_with(Date.new(2008, 12, 24))).to be_valid
  end

  it "17 anos e 364 dias: recusa" do
    user = build_with(Date.new(2008, 12, 25))
    expect(user).not_to be_valid
    expect(user.errors.full_messages)
      .to include("Data de nascimento mostra menos de 18 anos. O GeoMatch é só para maiores de 18 anos")
  end

  it "data vazia passa no model (o onboarding é quem exige)" do
    expect(build_with(nil)).to be_valid
  end

  it "recusa data futura e anterior a 1900" do
    expect(birthdate_errors(Date.new(2027, 1, 1))).to include("não pode ser no futuro")
    expect(birthdate_errors(Date.new(1899, 12, 31))).to include("não é válida")
  end

  it "conta antiga com data de menor continua salvando outras coisas" do
    user = create(:user, plan: free_plan)
    user.update_column(:birthdate, Date.new(2012, 1, 1))

    expect(user.reload.update(bio: "oi")).to be(true)
  end

  describe "depois do onboarding" do
    let(:user) { create(:user, plan: free_plan, birthdate: Date.new(1990, 5, 1), onboarding_completed: true) }

    it "não deixa trocar a data" do
      expect(user.update(birthdate: Date.new(1991, 5, 1))).to be(false)
      expect(user.errors.full_messages)
        .to include("Data de nascimento não pode ser alterada. Para corrigir, fale com o suporte")
    end

    it "o suporte corrige marcando birthdate_correction" do
      user.birthdate_correction = true
      expect(user.update(birthdate: Date.new(1991, 5, 1))).to be(true)
    end

    it "mesmo o suporte não grava data de menor" do
      user.birthdate_correction = true
      expect(user.update(birthdate: Date.new(2010, 5, 1))).to be(false)
    end

    it "quem ainda não tinha data pode preencher uma vez" do
      user.update_column(:birthdate, nil)
      expect(user.reload.update(birthdate: Date.new(1990, 5, 1))).to be(true)
    end
  end

  describe ".adult_birthdate?" do
    # Nascido em 29/02: em ano não bissexto o aniversário conta em 28/02 (igual a User#age)
    it "trata 29 de fevereiro" do
      expect(User.adult_birthdate?(Date.new(2008, 2, 29), today: Date.new(2026, 2, 27))).to be(false)
      expect(User.adult_birthdate?(Date.new(2008, 2, 29), today: Date.new(2026, 2, 28))).to be(true)
    end
  end
end
