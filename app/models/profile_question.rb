# Pergunta do perfil editável pela Central de administração (tela "Perfil e prompts").
# A lista fixa em ProfilePrompt::QUESTIONS continua sendo o ponto de partida: esta tabela
# guarda as mudanças (texto, tema, só Gold, ativa) e as perguntas novas. Chaves das
# perguntas fixas nunca mudam — as respostas salvas dependem delas.
class ProfileQuestion < ApplicationRecord
  CATEGORIES = %w[Cidade Rolê Conexão Personalidade Gostos].freeze

  validates :key, presence: true, uniqueness: true, format: { with: /\A[a-z0-9_]+\z/ }
  validates :text, presence: true, length: { maximum: 120 }
  validates :category, inclusion: { in: CATEGORIES }

  scope :ordered, -> { order(:position, :id) }

  def self.available?
    table_exists?
  rescue ActiveRecord::ActiveRecordError
    false
  end

  # Tema sugerido para as perguntas fixas (até alguém mudar no painel)
  def self.default_category(key)
    case key.to_s
    when /city|spot|date|weekend|sunday|trip|vacation|feel_at_home/ then "Cidade"
    when /night_out|karaoke|plan|party|role/ then "Rolê"
    when /romantic|green_flag|trust|wins_me|first_date|same_energy|weird/ then "Conexão"
    when /song|playlist|book|pleasure|hyperfocus|learn/ then "Gostos"
    else "Personalidade"
    end
  end

  # Todas as perguntas — fixas e novas — já com o que foi mudado no painel:
  # [{ key:, text:, category:, gold_only:, active:, position: }]
  def self.catalog
    rows = available? ? ordered.index_by(&:key) : {}
    fixed = ProfilePrompt::QUESTIONS.each_with_index.map do |(key, text), index|
      row = rows.delete(key)
      { key: key, text: row&.text || text, category: row&.category || default_category(key),
        gold_only: row ? row.gold_only : false, active: row ? row.active : true,
        position: row&.position || index, record: row }
    end
    added = rows.values.map do |row|
      { key: row.key, text: row.text, category: row.category, gold_only: row.gold_only,
        active: row.active, position: row.position, record: row }
    end
    (fixed + added).sort_by { |question| [ question[:position], question[:key] ] }
  end
end
