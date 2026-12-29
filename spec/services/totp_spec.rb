require "rails_helper"

RSpec.describe Totp do
  # RFC 6238, apêndice B (SHA1, segredo "12345678901234567890"), com 6 dígitos
  let(:secret) { described_class.base32_encode("12345678901234567890") }

  it "bate com os vetores de teste da RFC 6238" do
    { 59 => "287082", 1_111_111_109 => "081804", 1_111_111_111 => "050471",
      1_234_567_890 => "005924", 2_000_000_000 => "279037" }.each do |time, code|
      expect(described_class.code_at(secret, time / 30)).to eq(code)
    end
  end

  it "aceita o código do passo vizinho e recusa reuso do mesmo passo" do
    now = Time.zone.at(1_111_111_111)
    step = described_class.step_at(now)
    code = described_class.code_at(secret, step)

    expect(described_class.verify(secret, code, time: now)).to eq(step)
    expect(described_class.verify(secret, described_class.code_at(secret, step - 1), time: now)).to eq(step - 1)
    expect(described_class.verify(secret, code, time: now, after_step: step)).to be_nil
    expect(described_class.verify(secret, "000000", time: now)).to be_nil
    expect(described_class.verify(secret, "12345", time: now)).to be_nil
  end

  it "gera segredo Base32 que vai e volta" do
    s = described_class.generate_secret
    expect(s).to match(/\A[A-Z2-7]{32}\z/)
    expect(described_class.base32_encode(described_class.base32_decode(s))).to eq(s)
    expect(described_class.provisioning_uri(s, account: "a@b.com")).to start_with("otpauth://totp/GeoMatch%20Central%3Aa%40b.com?secret=#{s}")
  end
end
