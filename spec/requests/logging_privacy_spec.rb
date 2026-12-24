require "rails_helper"

# Passo 13: registros e logs sem dados pessoais.
RSpec.describe "Logs sem dados pessoais" do
  let(:filter) { ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters) }

  it "esconde coordenadas, telefone, CPF, chave Pix, documentos e conteúdo das mensagens" do
    filtered = filter.filter(
      "latitude" => "-14.7", "longitude" => "-39.2", "phone" => "71999990000", "holder_cpf" => "52998224725",
      "pix_key" => "a@b.com", "birthdate" => "2000-01-01", "zip_code" => "45600000", "street" => "Rua A",
      "document_front" => "x", "selfie_with_document" => "y", "content" => "oi", "message" => { "content" => "oi" }
    )
    expect(filtered.values.uniq).to eq([ "[FILTERED]" ])
  end

  it "mantém o que ajuda a investigar erros" do
    kept = { "content_type" => "image/png", "error_message" => "falhou", "amount_cents" => "100", "plan_id" => "2" }
    expect(filter.filter(kept)).to eq(kept)
  end

  it "produção grava no nível :info" do
    source = File.read(Rails.root.join("config/environments/production.rb"))
    expect(source).to match(/^\s*config\.log_level = :info/)
    expect(source).not_to match(/^\s*config\.log_level = :debug/)
  end

  it "o JavaScript não escreve coordenadas no console" do
    %w[live_location.js map_3d.js presence.js].each do |file|
      source = File.read(Rails.root.join("app/javascript", file))
      logs = source.scan(/console\.(?:log|info|debug)\(.*$/).join("\n")
      expect(logs).not_to match(/\$\{\s*(?:lat|lng|coords\.lat|coords\.lng)\s*(?:\}|\?\.|\.toFixed)/), "#{file} ainda loga coordenadas"
      expect(logs).not_to include("initialCenter")
    end
  end
end
