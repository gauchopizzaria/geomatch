# Uma versão do conteúdo da página inicial (Central › Editar site). Só existe um rascunho
# e um publicado por vez (índices únicos parciais); publicar arquiva o publicado anterior.
# "Voltar a esta versão" cria um publicado novo com o conteúdo da versão escolhida, então o
# histórico nunca perde nada.
#
# content guarda só o que difere dos padrões (config/site_content.json), já limpo por
# SiteContent.sanitize: mudar um texto padrão no código continua valendo onde ninguém mexeu.
class SiteVersion < ApplicationRecord
  STATUSES = %w[draft published archived].freeze

  class NothingToPublish < StandardError; end

  belongs_to :created_by,   class_name: "User", optional: true
  belongs_to :updated_by,   class_name: "User", optional: true
  belongs_to :published_by, class_name: "User", optional: true
  belongs_to :restored_from, class_name: "SiteVersion", optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :note, length: { maximum: 200 }

  scope :history, -> { where(status: %w[published archived]).order(published_at: :desc, id: :desc) }

  # Tabelas da migration 20261229190000 (SQL no comentário da migration)
  def self.available?
    table_exists? && SiteAsset.table_exists?
  rescue StandardError
    false
  end

  def self.current
    find_by(status: "published")
  end

  def self.draft
    find_by(status: "draft")
  end

  # Cria ou atualiza o rascunho (o primeiro rascunho parte do publicado)
  def self.save_draft!(content, user, note: nil)
    transaction do
      draft = lock.find_by(status: "draft") ||
              new(status: "draft", created_by_id: user&.id)
      draft.content = content
      draft.note = note.to_s.strip.first(200).presence if note
      draft.updated_by_id = user&.id
      draft.save!
      draft
    end
  end

  # Rascunho → publicado; o publicado de antes vira arquivado
  def self.publish!(user, note: nil)
    transaction do
      draft = lock.find_by(status: "draft")
      raise NothingToPublish unless draft

      where(status: "published").lock.update_all(status: "archived", updated_at: Time.current)
      draft.update!(status: "published", published_by_id: user&.id, published_at: Time.current,
                    note: note.to_s.strip.first(200).presence || draft.note)
      draft
    end
  end

  # Publica de novo o conteúdo de uma versão antiga (vira a versão mais nova do histórico)
  def self.restore!(version, user)
    transaction do
      where(status: "published").lock.update_all(status: "archived", updated_at: Time.current)
      create!(status: "published", content: version.content, created_by_id: user&.id, updated_by_id: user&.id,
              published_by_id: user&.id, published_at: Time.current, restored_from_id: version.id,
              note: "Voltou à versão de #{I18n.l(version.published_at || version.created_at, format: '%d/%m/%Y %H:%M')}")
    end
  end

  def published?
    status == "published"
  end

  def draft?
    status == "draft"
  end
end
