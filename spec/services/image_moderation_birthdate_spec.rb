require "rails_helper"

# Data de nascimento lida no documento da verificação (Passo 2): menor de 18 ou data
# diferente do cadastro nunca aprova sozinho
RSpec.describe ImageModerationService, "data de nascimento" do
  include ActiveSupport::Testing::TimeHelpers

  around { |example| travel_to(Date.new(2026, 12, 24)) { example.run } }

  def check(text, expected)
    described_class.send(:birthdate_check, text, expected)
  end

  let(:cnh) { "nome maria souza data nascimento 05/03/1995 emissao 10.01.2022 validade 10-01-2032" }

  it "data igual à do cadastro: segue" do
    expect(check(cnh, Date.new(1995, 3, 5))).to be_nil
  end

  it "data diferente do cadastro: revisão manual" do
    expect(check(cnh, Date.new(1996, 3, 5))).to eq("birthdate_mismatch")
  end

  it "documento de menor de 18: revisão manual" do
    expect(check("nascimento 01/06/2010 emissao 01/02/2024", Date.new(1995, 3, 5))).to eq("document_underage")
  end

  it "cadastro sem data: revisão manual" do
    expect(check(cnh, nil)).to eq("profile_birthdate_missing")
  end

  it "sem data legível no documento: segue a análise como antes" do
    expect(check("documento sem datas legiveis", Date.new(1995, 3, 5))).to be_nil
  end

  it "ignora datas impossíveis" do
    expect(described_class.document_dates("31/02/1990 05/03/1995 01/01/2099")).to eq([ Date.new(1995, 3, 5) ])
  end
end
