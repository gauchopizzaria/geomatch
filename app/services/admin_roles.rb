# Papéis da equipe da Central (item 9 do documento do painel).
#
#   owner   — Dono: tudo. Só ele convida, remove e muda o papel das pessoas.
#   finance — Financeiro: receita, mimos, carteira, saques, estornos e planos.
#   support — Atendimento: contas, verificação, denúncias, stories, segurança e fotos.
#   content — Conteúdo do site: visitas e edição do site.
#
# Administradores antigos (admin = true, admin_role vazio) continuam vendo todas as
# telas, mas não fazem o que é só do dono. Sem ninguém marcado como dono, o dono é o
# administrador mais antigo (o mesmo critério que a tela Equipe já usava).
module AdminRoles
  ROLES = {
    "owner"   => "Dono",
    "finance" => "Financeiro",
    "support" => "Atendimento",
    "content" => "Conteúdo do site"
  }.freeze
  LEGACY_LABEL = "Administrador".freeze

  # Telas (áreas) da Central. As chaves batem com as rotas do admin_central (#overview, #map…)
  AREAS = %w[
    overview map users cities growth engagement revenue mimos wallet plans tiers coupons ads vouchers
    kyc reports stories safety photos market broadcast prompts settings logs system team
    visits siteedit
  ].freeze

  ROLE_AREAS = {
    "finance" => %w[overview revenue mimos wallet plans tiers coupons ads vouchers],
    "support" => %w[overview users kyc reports stories safety photos],
    "content" => %w[visits siteedit]
  }.freeze

  # Áreas onde aparece dinheiro (a Visão geral esconde esses números de quem não as tem)
  MONEY_AREAS = %w[revenue wallet mimos].freeze

  module_function

  def role_supported?
    User.column_names.include?("admin_role")
  rescue StandardError
    false
  end

  def role_of(user)
    return nil unless user&.admin?
    return "owner" if owner?(user)

    raw = role_supported? ? user.read_attribute(:admin_role).to_s : ""
    ROLES.key?(raw) ? raw : nil # nil = administrador antigo
  end

  def label_for(user)
    ROLES[role_of(user)] || LEGACY_LABEL
  end

  def owner?(user)
    return false unless user&.admin?

    owner_ids.include?(user.id)
  end

  # Pelo banco (não pelo objeto em memória, que pode estar desatualizado)
  def owner_ids
    ids = role_supported? ? User.where(admin: true, admin_role: "owner").pluck(:id) : []
    ids.presence || [ User.where(admin: true).minimum(:id) ].compact
  end

  # Grava quem é o dono hoje (o administrador mais antigo, se ninguém estiver marcado).
  # Sem isso, dar acesso a uma conta criada antes da do dono faria dela a nova dona.
  def pin_owner!
    return unless role_supported? && !explicit_owner_exists?

    owner = User.where(admin: true).order(:id).first
    owner&.update_columns(admin_role: "owner")
  end

  def explicit_owner_exists?
    role_supported? && User.where(admin: true, admin_role: "owner").exists?
  end

  def areas_for(user)
    role = role_of(user)
    return [] unless user&.admin?
    return AREAS if role.nil? || role == "owner"

    ROLE_AREAS.fetch(role, [])
  end

  def can?(user, area)
    areas_for(user).include?(area.to_s)
  end
end
