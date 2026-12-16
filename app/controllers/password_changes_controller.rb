# "Mudar senha" (aberto por Meu Perfil → Configurações).
#   GET   /meu-perfil/senha        — formulário: senha atual, nova senha, confirmação
#   PATCH /meu-perfil/senha        — troca (Devise#update_with_password) e mantém a sessão
#   POST  /meu-perfil/senha/link   — manda por e-mail o link de criar/redefinir senha
#                                    (quem entra com Google não sabe a "senha atual",
#                                    e quem esqueceu a atual também usa este caminho)
#
# Não usa o /users/edit do Devise: aquela tela mistura perfil, endereço e senha.
# A senha é a mesma pedida para confirmar saques (WalletsController#withdraw).
class PasswordChangesController < ApplicationController
  before_action :authenticate_user!

  # Contra quem pegou o celular desbloqueado e tenta adivinhar a senha atual
  rate_limit to: 10, within: 15.minutes, only: :update, by: -> { current_user.id },
             with: -> { redirect_to change_password_path, alert: "Muitas tentativas. Espere alguns minutos e tente de novo." }
  rate_limit to: 3, within: 15.minutes, only: :send_link, by: -> { current_user.id },
             with: -> { redirect_to change_password_path, alert: "Já enviamos o link. Confira seu e-mail (e o spam) antes de pedir de novo." }

  def edit
    @hide_sidebar = true
    @user = current_user
  end

  def update
    @user = current_user
    attrs = params.require(:user).permit(:current_password, :password, :password_confirmation)

    if attrs[:password].blank?
      @user.errors.add(:password, :blank)
    elsif attrs[:password] == attrs[:current_password]
      @user.errors.add(:password, :same_as_current, message: "A nova senha precisa ser diferente da atual.")
    end

    if @user.errors.none? && @user.update_with_password(attrs)
      # update_with_password troca o encrypted_password e o Devise desloga as outras
      # sessões; esta continua aberta
      bypass_sign_in(@user)
      redirect_to my_profile_path, notice: "Senha alterada. Use a nova senha no próximo login."
    else
      @hide_sidebar = true
      @user.password = @user.password_confirmation = nil
      render :edit, status: :unprocessable_content
    end
  rescue ActionController::ParameterMissing
    redirect_to change_password_path
  end

  def send_link
    current_user.send_reset_password_instructions
    redirect_to change_password_path,
                notice: "Enviamos um link para #{masked_email(current_user.email)}. Ele vale por 6 horas."
  end

  private

  # Mensagens em português, sem o nome do atributo ("Password is too short…")
  helper_method def password_error_messages
    @user.errors.map do |error|
      case [ error.attribute, error.type ]
      in [ :current_password, :blank ] then "Informe a senha atual."
      in [ :current_password, _ ] then "Senha atual incorreta."
      in [ :password, :blank ] then "Informe a nova senha."
      in [ :password, :too_short ] then "A nova senha precisa ter pelo menos #{Devise.password_length.min} caracteres."
      in [ :password, :too_long ] then "A nova senha pode ter no máximo #{Devise.password_length.max} caracteres."
      in [ :password_confirmation, _ ] then "As duas senhas novas não são iguais."
      else error.message.to_s.upcase_first.then { |m| m.end_with?(".") ? m : "#{m}." }
      end
    end.uniq
  end

  def masked_email(email)
    name, domain = email.to_s.split("@", 2)
    return email if domain.blank?

    "#{name.first(2)}•••@#{domain}"
  end
end
