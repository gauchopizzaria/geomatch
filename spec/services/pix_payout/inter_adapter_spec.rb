require "rails_helper"

# Envio do Pix de saque pela API Banking do Banco Inter (POST /banking/v2/pix e
# GET /banking/v2/pix/{codigoSolicitacao}), com token OAuth e certificado (mTLS).
RSpec.describe PixPayout::InterAdapter do
  let(:base) { "https://cdpj.partners.bancointer.com.br" }
  let(:key)  { OpenSSL::PKey::RSA.new(2048) }
  let(:cert) do
    c = OpenSSL::X509::Certificate.new
    c.version = 2
    c.serial = 1
    c.subject = c.issuer = OpenSSL::X509::Name.parse("/CN=geomatch-teste")
    c.public_key = key.public_key
    c.not_before = Time.now - 60
    c.not_after = Time.now + 3600
    c.sign(key, OpenSSL::Digest.new("SHA256"))
    c
  end
  let(:env) do
    {
      "PIX_PAYOUT_ENABLED" => "true",
      "INTER_CLIENT_ID" => "client-id",
      "INTER_CLIENT_SECRET" => "client-secret",
      # como fica numa variável de ambiente de uma linha só
      "INTER_CERT_PEM" => cert.to_pem.gsub("\n", "\\n"),
      "INTER_KEY_PEM" => key.to_pem.gsub("\n", "\\n"),
      "INTER_ENV" => nil,
      "INTER_API_URL" => nil,
      "INTER_CONTA_CORRENTE" => nil,
      "INTER_SUCCESS_STATUSES" => nil,
      "INTER_CERT_PATH" => nil,
      "INTER_KEY_PATH" => nil
    }
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    env.each { |name, value| allow(ENV).to receive(:[]).with(name).and_return(value) }
  end

  def set_env(name, value)
    allow(ENV).to receive(:[]).with(name).and_return(value)
  end

  def stub_token(scope: "pagamento-pix.write pagamento-pix.read", status: 200, body: nil)
    stub_request(:post, "#{base}/oauth/v2/token")
      .with(body: hash_including("grant_type" => "client_credentials", "client_id" => "client-id",
                                 "client_secret" => "client-secret", "scope" => scope))
      .to_return(status: status, headers: { "Content-Type" => "application/json" },
                 body: (body || { access_token: "tok-123", token_type: "Bearer", expires_in: 3600, scope: scope }).to_json)
  end

  def send_pix(**overrides)
    described_class.new.send_pix(**{ amount_cents: 32_340, pix_key: "529.982.247-25", pix_key_type: "cpf",
                                     idempotency_key: "abc-1", reference: "saque_abc", description: "Saque GeoMatch" }.merge(overrides))
  end

  def json(body) = { status: 200, headers: { "Content-Type" => "application/json" }, body: body.to_json }

  describe "#enabled?" do
    it "liga com a flag, client id/secret e o certificado" do
      expect(described_class.new).to be_enabled
    end

    it "sem o certificado fica desligado (o saque cai no envio manual)" do
      set_env("INTER_CERT_PEM", nil)
      expect(described_class.new).not_to be_enabled
    end

    it "sem a flag fica desligado" do
      set_env("PIX_PAYOUT_ENABLED", nil)
      expect(described_class.new).not_to be_enabled
    end

    it "aceita o certificado por caminho de arquivo (Secret Files do Render)" do
      dir = Dir.mktmpdir
      File.write(File.join(dir, "inter.crt"), cert.to_pem)
      File.write(File.join(dir, "inter.key"), key.to_pem)
      set_env("INTER_CERT_PEM", nil)
      set_env("INTER_KEY_PEM", nil)
      set_env("INTER_CERT_PATH", File.join(dir, "inter.crt"))
      set_env("INTER_KEY_PATH", File.join(dir, "inter.key"))

      expect(described_class.new).to be_enabled
    ensure
      FileUtils.remove_entry(dir) if dir
    end

    it "INTER_ENV=sandbox é modo de teste" do
      set_env("INTER_ENV", "sandbox")
      expect(described_class.new).to be_test_mode
    end
  end

  describe "#send_pix" do
    it "pega o token e manda o Pix para a chave, com x-id-idempotente em UUID" do
      stub_token
      pix = stub_request(:post, "#{base}/banking/v2/pix")
            .with(headers: { "Authorization" => "Bearer tok-123",
                             "x-id-idempotente" => described_class.idempotency_uuid("abc-1") },
                  body: { valor: 323.4, descricao: "Saque GeoMatch",
                          destinatario: { tipo: "CHAVE", chave: "52998224725" } }.to_json)
            .to_return(json(tipoRetorno: "PROCESSADO", codigoSolicitacao: "c42f0787-02cb-4b31-827e-459ec9d7ece1",
                            dataPagamento: "2026-12-10", dataOperacao: "2026-12-10"))

      result = send_pix

      expect(pix).to have_been_requested.once
      # aceito não é pago: quem confirma é a consulta
      expect(result).to be_pending
      expect(result.external_id).to eq("c42f0787-02cb-4b31-827e-459ec9d7ece1")
    end

    it "a mesma tentativa sempre gera o mesmo UUID; outra tentativa, outro" do
      first = described_class.idempotency_uuid("saque-1")
      expect(described_class.idempotency_uuid("saque-1")).to eq(first)
      expect(described_class.idempotency_uuid("saque-2")).not_to eq(first)
      expect(first).to match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
    end

    it "manda o cabeçalho da conta quando INTER_CONTA_CORRENTE existe" do
      set_env("INTER_CONTA_CORRENTE", "0123456-7")
      stub_token
      pix = stub_request(:post, "#{base}/banking/v2/pix").with(headers: { "x-conta-corrente" => "1234567" })
                                                          .to_return(json(tipoRetorno: "APROVACAO", codigoSolicitacao: "c1"))

      expect(send_pix).to be_pending
      expect(pix).to have_been_requested
    end

    it "usa o sandbox com INTER_ENV=sandbox" do
      set_env("INTER_ENV", "sandbox")
      sandbox = "https://cdpj-sandbox.partners.uatinter.co"
      stub_request(:post, "#{sandbox}/oauth/v2/token").to_return(json(access_token: "tok-s", expires_in: 3600))
      pix = stub_request(:post, "#{sandbox}/banking/v2/pix").to_return(json(tipoRetorno: "PROCESSADO", codigoSolicitacao: "s1"))

      expect(send_pix.external_id).to eq("s1")
      expect(pix).to have_been_requested
    end

    it "recusa do Inter (4xx) vira :failed com o motivo" do
      stub_token
      stub_request(:post, "#{base}/banking/v2/pix")
        .to_return(status: 400, headers: { "Content-Type" => "application/json" },
                   body: { title: "Requisição inválida", detail: "Chave não encontrada",
                           violacoes: [ { razao: "chave inexistente", propriedade: "destinatario.chave" } ] }.to_json)

      result = send_pix

      expect(result).to be_failed
      expect(result.error).to include("400", "Chave não encontrada", "destinatario.chave: chave inexistente")
    end

    it "5xx ou falta de resposta é ambíguo: :failed pedindo para conferir no app do Inter" do
      stub_token
      stub_request(:post, "#{base}/banking/v2/pix").to_timeout

      result = send_pix

      expect(result).to be_failed
      expect(result.error).to include("Confira no app do Inter")
    end

    it "token recusado (401) é renovado uma vez" do
      stub_token
      stub_request(:post, "#{base}/banking/v2/pix")
        .to_return({ status: 401, body: "" }, json(tipoRetorno: "PROCESSADO", codigoSolicitacao: "c2"))

      expect(send_pix.external_id).to eq("c2")
    end

    it "sem token, o erro diz o que conferir" do
      stub_token(status: 401, body: { error: "invalid_client", error_description: "Client inválido" })

      result = send_pix

      expect(result).to be_failed
      expect(result.error).to include("Client inválido", "escopos")
    end
  end

  describe "credenciais e diagnóstico" do
    it "ignora espaços, quebras de linha e aspas coladas junto do Client ID/Secret" do
      set_env("INTER_CLIENT_ID", "  \"client-id\"\n")
      set_env("INTER_CLIENT_SECRET", "'client-secret' ")
      stub_token
      stub_request(:post, "#{base}/banking/v2/pix").to_return(json(tipoRetorno: "PROCESSADO", codigoSolicitacao: "c9"))

      expect(send_pix.external_id).to eq("c9")
    end

    it "401 no token explica que o certificado passou e o problema é ID/Secret ou escopos" do
      stub_token(status: 401, body: {})

      error = send_pix.error
      expect(error).to include("(401)", "certificado foi aceito", "MESMA integração")
      expect(error).not_to include("{}")
    end

    it "diagnose_scopes diz qual escopo o Inter libera" do
      stub_request(:post, "#{base}/oauth/v2/token").with(body: hash_including("scope" => "pagamento-pix.write"))
                                                    .to_return(json(access_token: "a", expires_in: 3600))
      stub_request(:post, "#{base}/oauth/v2/token").with(body: hash_including("scope" => "extrato.read"))
                                                    .to_return(status: 401, body: "")

      result = described_class.new.diagnose_scopes(%w[pagamento-pix.write extrato.read])

      expect(result["pagamento-pix.write"]).to eq("ok")
      expect(result["extrato.read"]).to include("401")
    end

    it "segue sem cache quando o Rails.cache falha (ex.: Solid Cache sem índice único)" do
      broken = ArgumentError.new("No unique index found for key_hash")
      allow(Rails.cache).to receive(:read).and_raise(broken)
      allow(Rails.cache).to receive(:write).and_raise(broken)
      stub_token
      stub_token(scope: "pagamento-pix.write")
      stub_request(:post, "#{base}/banking/v2/pix").to_return(json(tipoRetorno: "PROCESSADO", codigoSolicitacao: "c1"))
      stub_request(:get, "#{base}/banking/v2/saldo").to_return(json(disponivel: 10))
      stub_request(:post, "#{base}/oauth/v2/token").with(body: hash_including("scope" => "extrato.read"))
                                                    .to_return(json(access_token: "b", expires_in: 3600))

      expect(send_pix).to be_pending
      expect(described_class.new.diagnose_scopes(%w[pagamento-pix.write])).to eq("pagamento-pix.write" => "ok")
      expect(described_class.new.balance_cents).to eq(1000)
    end

    it "resume o certificado sem expor a chave" do
      summary = described_class.new.certificate_summary
      expect(summary).to include(subject: "/CN=geomatch-teste", matches_key: true)
    end
  end

  describe "#fetch_status" do
    def stub_status(status, extra = {})
      stub_token
      stub_request(:get, "#{base}/banking/v2/pix/c42f")
        .to_return(json({ transacaoPix: { status: status, codigoSolicitacao: "c42f", valor: 323.4 }.merge(extra),
                          historico: [ { status: status, dataHoraEvento: "2026-12-10T10:00:00" } ] }))
    end

    it "PAGO → :succeeded (dá baixa)" do
      stub_status("PAGO")
      expect(described_class.new.fetch_status("c42f")).to be_succeeded
    end

    it "esperando aprovação ou enviado → :pending" do
      %w[AGUARDANDO_APROVACAO ENVIADO APROVADO].each do |status|
        stub_status(status)
        expect(described_class.new.fetch_status("c42f")).to be_pending
      end
    end

    it "sem saldo → :failed explicando" do
      stub_status("CANCELADO_SEM_SALDO")
      result = described_class.new.fetch_status("c42f")

      expect(result).to be_failed
      expect(result.error).to include("sem saldo")
    end

    it "FALHA traz os erros do Inter" do
      stub_status("FALHA", erros: [ { codigoErro: "PIX-01", descricaoErro: "Conta destino encerrada" } ])
      expect(described_class.new.fetch_status("c42f").error).to include("Conta destino encerrada")
    end

    it "INTER_SUCCESS_STATUSES muda o que conta como pago" do
      set_env("INTER_SUCCESS_STATUSES", "PAGO, ENVIADO")
      stub_status("ENVIADO")
      expect(described_class.new.fetch_status("c42f")).to be_succeeded
    end

    it "consulta que falha não muda nada (:pending)" do
      stub_token
      stub_request(:get, "#{base}/banking/v2/pix/c42f").to_return(status: 503, body: "")
      expect(described_class.new.fetch_status("c42f")).to be_pending
    end
  end

  describe "#balance_cents" do
    it "lê o saldo disponível com o escopo extrato.read" do
      stub_token(scope: "extrato.read")
      stub_request(:get, "#{base}/banking/v2/saldo").to_return(json(disponivel: 1500.75, bloqueadoCheque: 0))

      expect(described_class.new.balance_cents).to eq(150_075)
    end

    it "sem o escopo devolve nil, sem quebrar" do
      stub_token(scope: "extrato.read", status: 403, body: { title: "Escopo não habilitado" })
      expect(described_class.new.balance_cents).to be_nil
    end
  end

  describe ".normalize_key" do
    it "deixa a chave no formato do Pix" do
      expect(described_class.normalize_key("529.982.247-25", "cpf")).to eq("52998224725")
      expect(described_class.normalize_key("(73) 99999-1234", "phone")).to eq("+5573999991234")
      expect(described_class.normalize_key("Fulano@Email.com ", "email")).to eq("fulano@email.com")
    end
  end
end
