# frozen_string_literal: true

# Quem da equipe abre cada área da Central (item 9 do documento do painel).
#   authorize :revenue, :access?, policy_class: AdminAreaPolicy
# A tabela de papéis → áreas fica em AdminRoles.
class AdminAreaPolicy < ApplicationPolicy
  # record: o nome da área (Symbol/String)
  def access?
    AdminRoles.can?(user, record)
  end

  # Convidar, remover, mudar papel, baixar a lista de usuários
  def owner_only?
    AdminRoles.owner?(user)
  end
end
