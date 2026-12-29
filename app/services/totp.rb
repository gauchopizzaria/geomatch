# Código de 6 dígitos do aplicativo autenticador (Google Authenticator, Authy,
# 1Password…), padrão TOTP (RFC 6238, HMAC-SHA1, passos de 30 s).
# Usado na entrada da Central (item 8 do documento do painel): senha + código.
#
# Sem gem: são 40 linhas de OpenSSL, conferidas contra os vetores da RFC 6238
# (spec/services/totp_spec.rb).
require "openssl"

module Totp
  DIGITS = 6
  PERIOD = 30
  ISSUER = "GeoMatch Central"
  BASE32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".freeze

  module_function

  # 160 bits em Base32 (32 caracteres): o que o aplicativo autenticador recebe
  def generate_secret
    base32_encode(SecureRandom.random_bytes(20))
  end

  def step_at(time = Time.current)
    time.to_i / PERIOD
  end

  def code_at(secret, step)
    key  = base32_decode(secret)
    hmac = OpenSSL::HMAC.digest("SHA1", key, [ step ].pack("Q>"))
    offset = hmac.bytes.last & 0x0f
    bin = hmac.byteslice(offset, 4).unpack1("N") & 0x7fffffff
    (bin % (10**DIGITS)).to_s.rjust(DIGITS, "0")
  end

  # Devolve o passo aceito (para gravar e impedir reuso do mesmo código) ou nil.
  # drift: aceita o código do passo anterior/seguinte (relógio do celular adiantado/atrasado).
  def verify(secret, code, after_step: nil, time: Time.current, drift: 1)
    code = code.to_s.gsub(/\D/, "")
    return nil unless secret.present? && code.length == DIGITS

    now = step_at(time)
    (now - drift..now + drift).find do |step|
      next false if after_step && step <= after_step
      ActiveSupport::SecurityUtils.secure_compare(code_at(secret, step), code)
    end
  end

  def provisioning_uri(secret, account:)
    label = ERB::Util.url_encode("#{ISSUER}:#{account}")
    "otpauth://totp/#{label}?secret=#{secret}&issuer=#{ERB::Util.url_encode(ISSUER)}&digits=#{DIGITS}&period=#{PERIOD}"
  end

  def base32_encode(bytes)
    bits = bytes.unpack1("B*")
    bits += "0" * ((5 - bits.length % 5) % 5)
    bits.scan(/.{5}/).map { |chunk| BASE32[chunk.to_i(2)] }.join
  end

  def base32_decode(text)
    bits = text.to_s.upcase.delete("= ").each_char.map do |char|
      index = BASE32.index(char)
      raise ArgumentError, "segredo inválido" unless index
      index.to_s(2).rjust(5, "0")
    end.join
    [ bits[0, bits.length - bits.length % 8] ].pack("B*")
  end
end
