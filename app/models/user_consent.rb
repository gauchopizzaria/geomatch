# Registro de aceite ou autorização (LGPD). Só inclusão: nada é editado nem apagado
# pelo app. Retirar uma autorização = nova linha com granted: false; vale sempre a
# linha mais recente de cada tipo (UserConsent.latest_for).
class UserConsent < ApplicationRecord
  KINDS          = %w[terms privacy marketing background_location interested_in identity_verification].freeze
  REQUIRED_KINDS = %w[terms privacy].freeze
  # O que a pessoa pode retirar em Privacidade e localização
  OPTIONAL_KINDS = %w[marketing background_location interested_in].freeze

  LABELS = {
    "terms"                 => "Termos de Uso",
    "privacy"               => "Política de Privacidade",
    "marketing"             => "Novidades e promoções",
    "background_location"   => "Localização em segundo plano",
    "interested_in"         => "Uso de \"Quem quero conhecer\"",
    "identity_verification" => "Análise de documento e selfie"
  }.freeze

  belongs_to :user, optional: true # sem FK: a prova fica depois da exclusão da conta

  validates :user_id, presence: true
  validates :kind, inclusion: { in: KINDS }
  validates :granted, inclusion: { in: [ true, false ] }

  # Salvar de novo sem mudança (o Rails faz isso ao terminar de criar a conta) não é edição
  before_update { raise ActiveRecord::ReadOnlyRecord, "user_consents é só de inclusão" if has_changes_to_save? }
  before_destroy { raise ActiveRecord::ReadOnlyRecord, "user_consents é só de inclusão" }

  # Produção sem a migration (as migrations não rodam sozinhas no Render): quem usa
  # confere isto antes e segue como antes, sem quebrar.
  def self.available?
    table_exists?
  rescue ActiveRecord::ActiveRecordError
    false
  end

  # Linha mais recente de cada tipo para uma pessoa: { "terms" => <UserConsent>, ... }
  def self.latest_for(user_id)
    where(user_id: user_id).order(:created_at, :id).each_with_object({}) { |c, h| h[c.kind] = c }
  end

  # IDs de quem tem hoje a autorização ligada (a linha mais recente é granted)
  def self.granted_user_ids(kind)
    latest = select("DISTINCT ON (user_id) user_id, granted")
               .where(kind: kind)
               .order(:user_id, created_at: :desc, id: :desc)
    from(latest, :user_consents).where(granted: true).select(:user_id)
  end

  def label
    LABELS.fetch(kind, kind)
  end
end
