class ApplicationController < ActionController::Base
  helper :seo

  before_action :configure_permitted_parameters, if: :devise_controller?
  before_action :disable_cache_for_auth, if: :devise_controller?
  before_action :update_last_seen, if: :user_signed_in?
  before_action :mark_staff_device, if: :user_signed_in?
  before_action :restrict_banned_account!, if: :user_signed_in?
  before_action :redirect_frozen_account!, if: :user_signed_in?
  before_action :require_current_legal_consent!, if: :user_signed_in?
  before_action :require_onboarding!, if: :user_signed_in?
  before_action :resume_pending_coupon!, if: :user_signed_in?
  before_action :set_default_seo_tags
  before_action :maintenance_gate!

  rescue_from ActionController::InvalidAuthenticityToken, with: :redirect_and_refresh_token

  protected

  # Título e descrição próprios de uma página pública (item 13 dos ajustes do site).
  # Atualiza também og:/twitter: — a imagem de compartilhamento continua a padrão.
  def page_seo(title, description)
    return unless @seo_tags

    @seo_tags.merge!(title: title, description: description,
                     og_title: title, og_description: description,
                     tw_title: title, tw_description: description)
  end

  def configure_permitted_parameters
    # Adicionei :terms_of_use e :data_policy na lista de atributos permitidos
    attributes = [
      :username, :bio, :birthdate, :avatar, :gender, :phone, :address,
      :terms_of_use, :data_policy, :marketing_opt_in,
      :education_level, :zip_code, :street, :neighborhood, :city, :state
    ]

    devise_parameter_sanitizer.permit(:sign_up, keys: attributes)
    devise_parameter_sanitizer.permit(:account_update, keys: attributes + [:share_location])
  end

  # Atualiza o "visto por último" do usuário logado
  # Aparelho da equipe: as visitas dele ao site não entram na contagem (SiteVisits), mesmo
  # depois de sair da conta. A Central marca o mesmo cookie ao entrar.
  def mark_staff_device
    return unless current_user.admin? && cookies[SiteVisits::STAFF_COOKIE].blank?

    cookies.permanent[SiteVisits::STAFF_COOKIE] = { value: "1", httponly: true, same_site: :lax }
  end

  def update_last_seen
    # update_column -> rápido, sem validações, sem callbacks
    current_user.update_column(:last_seen_at, Time.current)
  end

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # Após login: retorna à página original se foi salva (ex: deep link de notificação iOS).
  # Fallback para /discover_3d nos acessos diretos ao /sign_in.
  # Não marca last_location_updated_at: ele diz quando chegou a última POSIÇÃO
  # (User#stamp_location_update). Marcar no login fazia posição de ontem parecer de agora.
  def after_sign_in_path_for(resource)
    stored_location_for(resource) || discover_3d_path
  end

  private

  # Conta congelada (User#freeze_account!) e logada — entrou de novo ou reabriu o app:
  # as páginas levam a "Que bom que você voltou", de onde a pessoa descongela ou sai.
  # JSON/API seguem (o mapa já ignora a localização de quem está congelado —
  # User#hidden_from_map?).
  FROZEN_ACCOUNT_ACTIONS = %w[account_frozen account_frozen_return leave_frozen_account unfreeze_account].freeze

  # Conta banida com saldo entra só para sacar, por 48 horas (item 10 do documento do
  # painel; User#ban_withdraw_window?). Fora da lista: página vai para /conta/suspensa,
  # pedido JSON recebe 403. Depois do prazo o Devise já não deixa entrar.
  BANNED_ALLOWED = {
    "banned_accounts" => :all, "users/sessions" => :all, "users/passwords" => :all,
    "pages" => %w[mimo_withdraw mimo_wallet terms privacy],
    "wallets" => %w[show withdraw update_pix_key transactions]
  }.freeze

  def restrict_banned_account!
    return unless current_user.banned?

    allowed = BANNED_ALLOWED[controller_path]
    return if allowed == :all || (allowed && current_user.ban_withdraw_window? && allowed.include?(action_name))

    if request.get? && request.format.html? && !request.xhr?
      redirect_to banned_account_path
    else
      render json: { error: "Conta suspensa.", banned: true }, status: :forbidden
    end
  end

  def redirect_frozen_account!
    return unless request.get? && request.format.html?
    return if current_user.banned?
    return if devise_controller?
    return if controller_name == "users" && action_name.in?(FROZEN_ACCOUNT_ACTIONS)
    return unless current_user.account_frozen?

    redirect_to account_frozen_return_path
  end

  # Novo aceite (LGPD): quem não aceitou a versão atual dos Termos e da Política
  # (LegalDocuments) vê /aceite antes de continuar. Só em navegação de página (GET
  # HTML): pedidos JSON/XHR do mapa, chat etc. seguem. Termos, Política, suporte,
  # exclusão de conta e sair (Devise) ficam sempre abertos.
  LEGAL_CONSENT_OPEN = %w[pages public consents account_deletions].freeze

  def require_current_legal_consent!
    return unless request.get? && request.format.html?
    return if request.xhr? || turbo_frame_request?
    return if request.path.start_with?("/api/")
    return if devise_controller?
    return if current_user.banned?
    return if LEGAL_CONSENT_OPEN.include?(controller_path)
    return if current_user.accepted_current_legal_terms? && !current_user.interested_in_consent_pending?

    store_location_for(:user, request.fullpath)
    redirect_to legal_consent_path
  end

  # Cupom aberto antes de entrar/criar a conta (/cupom/CODIGO, item 15 do painel):
  # terminado o cadastro, a pessoa volta para a página do cupom para tocar em Ativar.
  def resume_pending_coupon!
    code = session[:pending_coupon]
    return if code.blank? || !request.get? || !request.format.html? || devise_controller?
    return if controller_name == "coupon_pages"
    return unless current_user.onboarding_completed?

    session.delete(:pending_coupon)
    redirect_to coupon_page_path(code)
  rescue StandardError => e
    Rails.logger.warn "[resume_pending_coupon!] #{e.class}: #{e.message}"
  end

  def require_onboarding!
    # Não bloquear requests JSON/API (ex: stories, notificações, localização)
    return if request.format.json?
    return if request.path.start_with?('/api/')
    return if devise_controller?
    return if current_user.banned?
    return if controller_name == 'users' && action_name.in?(%w[onboarding complete_onboarding onboarding_map])
    return if controller_name == 'pages'

    # Rescue: se a coluna ainda não existe no banco (migração pendente), não travar
    completed = current_user.onboarding_completed?
    return if completed
    redirect_to onboarding_path
  rescue => e
    Rails.logger.warn "[require_onboarding!] #{e.class}: #{e.message}"
  end

  def disable_cache_for_auth
    response.headers["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
    response.headers["Pragma"]        = "no-cache"
    response.headers["Expires"]       = "Fri, 01 Jan 1990 00:00:00 GMT"
  end

  def redirect_and_refresh_token
    redirect_to new_user_session_path, alert: "Sessão atualizada por segurança. Por favor, tente novamente."
  end

  # Central de administração → Configurações → Modo manutenção
  MAINTENANCE_OPEN = %w[users/sessions users/passwords pages webhooks/mercado_pago].freeze

  def maintenance_gate!
    return unless AppConfig.app(:maintenance_mode) == true
    return if current_user&.admin?
    return if controller_path.start_with?("admin/") || MAINTENANCE_OPEN.include?(controller_path)

    respond_to do |format|
      format.html { render "shared/maintenance", layout: false, status: :service_unavailable }
      format.any  { render json: { error: "O GeoMatch está em manutenção. Volte em alguns minutos." }, status: :service_unavailable }
    end
  end

  def set_default_seo_tags
    image_url = view_context.image_url("logo-geomatch.svg")
    @seo_tags = {
      title: "GeoMatch — Conecte-se com pessoas reais perto de você",
      description: "Veja quem está a até 300 metros de você em tempo real. Chat instantâneo, mapa interativo, segurança em primeiro lugar.",
      image: image_url,
      url: request.url,
      og_title: "GeoMatch",
      og_description: "Conecte-se com pessoas reais a 300 metros de você.",
      og_image: image_url,
      og_type: "website",
      tw_card: "summary_large_image",
      tw_title: "GeoMatch",
      tw_description: "Conecte-se com pessoas reais perto de você.",
      tw_image: image_url
    }
  end
end