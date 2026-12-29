class PagesController < ApplicationController
  include TracksSiteVisits
  tracks_site_visits only: %i[landing terms privacy suporte testflight_guide]
  before_action :authenticate_user!, only: [
    :mimo_catalog, :mimo_custom, :mimo_confirm, :mimo_celebration, :mimo_wallet, :mimo_withdraw, :mimo_deposit
  ]

  def landing
    # Prévia do rascunho (Central › Editar site): link assinado, abre mesmo com conta logada,
    # fora do Google e da contagem de visitas
    if params[:site_preview].present? && (@site_content = SiteContent.preview_page(params[:site_preview]))
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
    elsif user_signed_in?
      return redirect_to discover_3d_path
    end
    @hide_layout_footer = true
    @skip_map_libraries = true # a página inicial não tem mapa: sem Mapbox/Turf (layout)
    # Preços e recursos dos cards Plus e Gold vêm do banco (mesmos números de /plans)
    plans = Plan.active.where(code: %w[plus gold]).index_by(&:code)
    @plus_plan = plans["plus"]
    @gold_plan = plans["gold"]
  end

  PRIVACY_TITLE       = "Política de Privacidade — GeoMatch".freeze
  PRIVACY_DESCRIPTION = "Como o GeoMatch trata seus dados pessoais: o que coletamos, para quê, com quem compartilhamos e como exercer seus direitos pela LGPD.".freeze

  # Termos de Uso (/termos) — URL pública do Google Play Console: abre sem login
  TERMS_URL = "https://geomatchbr.com/termos".freeze

  # Termos, Política e Ajuda trazem o próprio rodapé (shared/_site_footer): sem o do layout
  def terms
    @hide_layout_footer = true
    description = "Termos de Uso do app GeoMatch: regras de uso, conta, verificação de identidade, "                   "segurança, GeoMatch Gold, pagamentos, reembolsos e privacidade. "                   "GEOMATCH SOLUCOES E SERVICOS ONLINE LTDA, CNPJ 64.653.020/0001-44."
    @seo_tags.merge!(
      title:          "Termos de Uso — GeoMatch",
      description:    description,
      url:            TERMS_URL,
      og_title:       "Termos de Uso — GeoMatch",
      og_description: description,
      og_type:        "website",
      tw_title:       "Termos de Uso — GeoMatch",
      tw_description: description
    )
  end

  def privacy
    @hide_layout_footer = true
    page_seo(PRIVACY_TITLE, PRIVACY_DESCRIPTION)
  end

  def suporte
    @hide_layout_footer = true
    page_seo("Ajuda e suporte — GeoMatch",
             "Perguntas frequentes e contato do suporte do GeoMatch: conta, assinatura, denúncias e notificações.")
  end

  # Guia de instalação do app iOS via TestFlight (beta)
  def testflight_guide
    @hide_layout_footer = true
    @seo_tags[:title]       = "Como instalar o GeoMatch no iPhone — TestFlight"
    @seo_tags[:description] = "Passo a passo para instalar a versão beta do GeoMatch no iPhone usando o TestFlight, o app oficial de betas da Apple."
  end

  # =========================================================
  # MIMOS (presentes virtuais) — views HTML/Stimulus que consomem os endpoints
  # JSON de MimosController/WalletsController (Fase 3) via fetch().
  # =========================================================

  # "Enviar um Mimo": catálogo por categoria (Rápidos, Bebidas…), cada mimo com Simples,
  # Especial e Premium. Tudo vem desenhado do servidor; mimo_send_controller.js cuida da
  # seleção, da folha "escolha o tamanho", da tela de informações e do envio.
  def mimo_catalog
    @hide_sidebar = true
    @receiver     = User.find_by(id: params[:receiver_id])
    @catalog      = MimoItem.catalog
    @balance      = current_user.wallet&.available_balance_cents.to_i
    @back_path    = mimo_back_path
    # Anúncio fixo no topo (AdSlot, item 17 do painel). "Mandar p/ Fulano" só se marcado no
    # anúncio (Ad#offers_share?) e só com conexão.
    @ad           = AdSlot.mimos_ad_for(current_user)
    @ad_can_share = @ad && @receiver && @ad.offers_share? && @ad.highlight_button &&
                    Match.where("(user_id = :a AND matched_user_id = :b) OR (user_id = :b AND matched_user_id = :a)",
                                a: current_user.id, b: @receiver.id).exists?
  end

  # "Mimo do seu jeito": quem envia digita o que quer dar e o valor (R$ 5 a R$ 500).
  def mimo_custom
    @hide_sidebar = true
    @receiver     = User.find_by(id: params[:receiver_id])
    @balance      = current_user.wallet&.available_balance_cents.to_i
    @back_path    = safe_return_path(params[:voltar]) || mimo_catalog_page_path(receiver_id: @receiver&.id)
    # Para onde ir depois de enviar: a tela que abriu o catálogo (conversa, perfil)
    @done_path    = safe_return_path(params[:depois]) || (@receiver ? user_path(@receiver) : matches_path)
  end

  # A tela de confirmação antiga virou a folha "escolha o tamanho" do catálogo.
  # Links antigos continuam funcionando: voltam para o catálogo da mesma pessoa.
  def mimo_confirm
    redirect_to mimo_catalog_page_path(receiver_id: params[:receiver_id].presence)
  end

  # "Você ganhou um mimo" — aberta pela notificação/push e pelo extrato da carteira.
  # Mostra o emoji do mimo (ou a caixa de presente no Mimo do seu jeito), quanto entrou
  # na carteira e os botões Agradecer / Ver perfil.
  def mimo_celebration
    @hide_sidebar     = true
    @mimo_transaction = MimoTransaction.includes(:sender, :mimo_item).find(params[:id])

    unless @mimo_transaction.receiver_id == current_user.id
      redirect_to mimo_wallet_page_path, alert: "Este Mimo não pertence a você." and return
    end
    # Pagamento ainda não aprovado (ou estornado): o valor não está na carteira
    unless @mimo_transaction.completed?
      redirect_to mimo_wallet_page_path, alert: "Este mimo ainda não está disponível." and return
    end

    @sender       = @mimo_transaction.sender
    # Voucher de parceiro (item 16): QR Code e como retirar, no lugar do saldo
    @voucher      = VoucherRules.voucher_for(@mimo_transaction)
    @conversation = Match.for_user(current_user.id)
                         .where("user_id = :id OR matched_user_id = :id", id: @sender.id).first
  rescue ActiveRecord::RecordNotFound
    redirect_to mimo_wallet_page_path, alert: "Mimo não encontrado."
  end

  # Carteira digital — saldo e extrato carregados via /wallet e /wallet/transactions.
  # Carteira: o saldo já vem desenhado (sem piscar "R$ 0,00"); o wallet_controller.js
  # concilia depósitos pendentes, atualiza o saldo e carrega o histórico.
  def mimo_wallet
    @hide_sidebar   = true
    @wallet         = current_user.wallet
    @balance_hidden = cookies[:hide_wallet_balance] == "1" # o mesmo olho de Meu Perfil
    @withdrawal_success = requested_withdrawal if params[:saque] == "solicitado"
  end

  # Adicionar saldo — R$ 20 / 50 / 100 ou outro valor, envia para /wallet/deposit.
  # O saldo atual alimenta o "Saldo depois" (wallet_controller.js).
  def mimo_deposit
    @hide_sidebar = true
    @wallet       = current_user.wallet
  end

  # Saque para PIX — envia para /wallet/withdraw.
  # Sacar via Pix — disponível e chave Pix salva já vêm desenhados; envia para /wallet/withdraw.
  def mimo_withdraw
    @hide_sidebar = true
    @wallet       = current_user.wallet
  end

  private

  # Saque recém-pedido (volta de /carteira/sacar com ?saque=solicitado&id=…): só os da
  # própria pessoa, e só nos primeiros minutos — recarregar a página depois não reabre o aviso.
  def requested_withdrawal
    scope = current_user.withdrawal_requests.where(created_at: 15.minutes.ago..)
    (params[:id].present? ? scope.find_by(id: params[:id]) : nil) || scope.order(created_at: :desc).first
  end

  # De onde a pessoa abriu o catálogo (a conversa, o perfil): o "voltar" e o destino
  # depois de enviar. Só caminhos internos; as próprias telas de Mimo não contam.
  def mimo_back_path
    safe_return_path(params[:voltar]) ||
      safe_return_path(referer_path) ||
      (@receiver ? user_path(@receiver) : my_profile_path)
  end

  def referer_path
    uri = URI.parse(request.referer.to_s)
    return nil if uri.host.present? && uri.host != request.host

    [ uri.path, uri.query ].compact.join("?")
  rescue URI::InvalidURIError
    nil
  end

  def safe_return_path(path)
    path = path.to_s
    return nil unless path.start_with?("/") && !path.start_with?("//")
    return nil if path.start_with?("/mimos")

    path
  end
end
