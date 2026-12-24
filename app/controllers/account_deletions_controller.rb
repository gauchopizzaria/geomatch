# Página pública de "Exclusão de Conta e Dados" — exigência da Google Play Store.
# Deve ser acessível SEM login por revisores do Google e ex-usuários sem acesso ao app.
#
# Posse da conta (Passo 10.6 das correções LGPD): o pedido só chega à equipe depois que
# a pessoa abre o link enviado para o e-mail cadastrado e confirma. O link é assinado,
# vale CONFIRMATION_TTL e deixa de valer se o e-mail da conta mudar
# (User.generates_token_for :account_deletion). A resposta ao formulário é sempre a
# mesma, exista ou não a conta — a página não revela quem tem cadastro.
class AccountDeletionsController < ApplicationController
  # Não há authenticate_user! global no ApplicationController hoje, mas o skip com
  # raise: false garante que esta página continue 100% pública mesmo que um dia a
  # autenticação global seja adicionada — e não quebra o boot enquanto não existir.
  skip_before_action :authenticate_user!, raise: false

  # Usuário logado com onboarding incompleto também pode acessar (sem redirect).
  skip_before_action :require_onboarding!, raise: false

  CONFIRMATION_TTL = 24.hours
  SENT_NOTICE = "Se existir uma conta com esse e-mail, enviamos um link para confirmar a exclusão. " \
                "Abra o e-mail e confirme em até 24 horas.".freeze

  # Cada pedido manda um e-mail: segura disparos em massa para o mesmo IP
  rate_limit to: 5, within: 15.minutes, only: :create,
             with: -> { redirect_to account_deletion_path, alert: "Muitas solicitações seguidas. Tente de novo em alguns minutos." }

  before_action :set_seo_tags
  # As telas trazem o próprio rodapé (shared/_site_footer): sem o do layout
  before_action -> { @hide_layout_footer = true }, only: %i[new confirm]
  before_action :load_confirmation, only: %i[confirm finalize]

  def new; end

  def create
    # Honeypot: campo invisível para humanos; se veio preenchido, é bot.
    # Responde como sucesso para não dar sinal ao spammer.
    if params[:website].present?
      redirect_to account_deletion_path, notice: SENT_NOTICE and return
    end

    name   = params[:name].to_s.strip
    email  = params[:email].to_s.strip
    reason = params[:reason].to_s.strip

    if name.blank? || email.blank?
      redirect_to account_deletion_path, alert: "Por favor, preencha seu nome completo e o email da conta." and return
    end

    unless email.match?(URI::MailTo::EMAIL_REGEXP)
      redirect_to account_deletion_path, alert: "Por favor, informe um endereço de email válido." and return
    end

    user = User.find_by(email: email.downcase)
    if user
      token = self.class.verifier.generate(
        { "t" => user.generate_token_for(:account_deletion), "n" => name.first(120), "r" => reason.first(1000) },
        expires_in: CONFIRMATION_TTL, purpose: :account_deletion
      )
      AccountDeletionMailer.confirm_request(user: user, url: confirm_account_deletion_url(token: token)).deliver_later
      Rails.logger.info "[AccountDeletion] Link de confirmação enviado (User##{user.id})"
    end

    redirect_to account_deletion_path, notice: SENT_NOTICE
  end

  # GET /exclusao-de-conta/confirmar?token=… — só mostra o botão. Quem apaga é o POST,
  # para que pré-visualizadores de link no e-mail não confirmem sozinhos.
  def confirm; end

  # POST /exclusao-de-conta/confirmar — posse confirmada: agora o pedido vai para a equipe.
  def finalize
    AccountDeletionMailer.request_deletion(
      name: @payload["n"], email: @user.email, reason: @payload["r"],
      user_id: @user.id, blockers: AccountClosure.blockers(@user).map(&:message)
    ).deliver_later
    Rails.logger.info "[AccountDeletion] Solicitação confirmada pelo e-mail (User##{@user.id})"

    redirect_to account_deletion_path,
                notice: "Pronto! Recebemos a confirmação. Nossa equipe processará a exclusão da sua conta e dados " \
                        "e você receberá a resposta no email da conta."
  end

  def self.verifier
    Rails.application.message_verifier(:account_deletion)
  end

  private

  def load_confirmation
    @token   = params[:token].to_s
    @payload = self.class.verifier.verified(@token, purpose: :account_deletion)
    @user    = User.find_by_token_for(:account_deletion, @payload["t"]) if @payload.is_a?(Hash)
    return if @user

    redirect_to account_deletion_path, alert: "Este link de confirmação é inválido ou expirou. Faça a solicitação de novo."
  end

  # Sobrescreve o título/descrição padrão do SEO (mecanismo do ApplicationController)
  def set_seo_tags
    return unless @seo_tags

    @seo_tags[:title]       = "GeoMatch - Exclusão de Dados"
    @seo_tags[:description] = "Página oficial para solicitar a exclusão da sua conta e dados do aplicativo GeoMatch."
  end
end
