# Código no celular (TOTP) de quem entra na Central — item 8 do documento do painel.
# Um por administrador. O segredo fica criptografado (Active Record Encryption, as
# mesmas chaves do CPF do saque); os códigos de reserva só como digest SHA-256 —
# cada um vale uma vez.
class AdminMfaCredential < ApplicationRecord
  BACKUP_CODES = 10

  belongs_to :user
  encrypts :otp_secret

  # A tabela pode ainda não existir em produção (SQL na migration 20261229120000)
  def self.available?
    @available = table_exists? if @available.nil? || @available == false
    @available
  rescue StandardError
    false
  end

  def self.reset_availability!
    @available = nil
  end

  def enabled?
    enabled_at.present? && otp_secret.present?
  end

  # Confere o código do aplicativo ou um código de reserva. Grava o passo usado,
  # para o mesmo código não servir duas vezes.
  def verify!(code)
    step = Totp.verify(otp_secret, code, after_step: last_used_step)
    if step
      update!(last_used_step: step)
      return :totp
    end
    return :backup if use_backup_code!(code)

    nil
  end

  # Gera códigos novos (os antigos deixam de valer) e devolve os textos uma única vez
  def regenerate_backup_codes!
    codes = Array.new(BACKUP_CODES) { SecureRandom.alphanumeric(10).downcase.scan(/.{5}/).join("-") }
    update!(backup_code_digests: codes.map { |c| digest(c) })
    codes
  end

  def backup_codes_left
    Array(backup_code_digests).size
  end

  private

  def use_backup_code!(code)
    normalized = code.to_s.downcase.gsub(/[^a-z0-9]/, "")
    return false unless normalized.length == 10

    candidate = digest(normalized.scan(/.{5}/).join("-"))
    digests = Array(backup_code_digests)
    match = digests.find { |d| ActiveSupport::SecurityUtils.secure_compare(d, candidate) }
    return false unless match

    update!(backup_code_digests: digests - [ match ])
    true
  end

  def digest(code)
    Digest::SHA256.hexdigest("geomatch-admin-backup:#{code}")
  end
end
