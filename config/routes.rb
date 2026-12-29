Rails.application.routes.draw do
  # =================================================================
  # 1. AUTENTICAÇÃO (DEVISE)
  # =================================================================
  devise_for :users, controllers: {
    omniauth_callbacks: "users/omniauth_callbacks",
    registrations:      "users/registrations",
    sessions:           "users/sessions",
    passwords:          "users/passwords"
  }

  devise_scope :user do
    delete "/logout", to: "users/sessions#destroy", as: :logout
    # "Link enviado!" — depois do Enviar link do Esqueceu a senha?
    get "/users/password/enviado", to: "users/passwords#sent", as: :password_reset_sent
  end

  # =================================================================
  # 2. ROTAS PÚBLICAS E GERAIS
  # =================================================================
  root "pages#landing"

  # --- NOVAS ROTAS (Termos e Privacidade para o Cadastro) ---
  # Estas rotas apontam para o PagesController criado para o formulário
  # Termos de Uso: /termos é a URL informada no Google Play Console. Os endereços antigos
  # redirecionam (301) para não existir conteúdo duplicado.
  get 'termos', to: 'pages#terms', as: 'terms'
  get 'termos-de-uso', to: redirect('/termos', status: 301)
  get 'politica-de-privacidade', to: 'pages#privacy', as: 'privacy'
  get '/suporte', to: 'pages#suporte', as: 'suporte'
  get '/instalar', to: 'pages#testflight_guide', as: 'testflight_guide'

  # Exclusão de Conta e Dados — página pública exigida pela Google Play Store
  get  '/exclusao-de-conta', to: 'account_deletions#new',    as: :account_deletion
  post '/exclusao-de-conta', to: 'account_deletions#create'
  # Link do e-mail de confirmação (posse da conta): GET mostra o botão, POST confirma
  get  '/exclusao-de-conta/confirmar', to: 'account_deletions#confirm',  as: :confirm_account_deletion
  post '/exclusao-de-conta/confirmar', to: 'account_deletions#finalize'
  # -----------------------------------------------------------

  # Path configuration para Hotwire Native iOS
  get "/configurations/native.json", to: "path_configurations#show", as: :native_path_configuration

  # Sitemap dinâmico com posts
  get "/sitemap.xml", to: "sitemaps#index", format: :xml

  # Páginas estáticas existentes (Mantidas)
  get "/terms",    to: redirect("/termos", status: 301) # antigo endereço dos Termos
  get "/privacy",  to: redirect("/politica-de-privacidade", status: 301), as: :privacy_policy # uma só Política
  get "/profiles", to: redirect("/", status: 301) # lista pública removida (LGPD): expunha nomes completos
  get "notifications/index"

  # Blog — fora do ar enquanto está vazio (item 11 dos ajustes do site): tudo em /blog vai
  # para a página inicial com 302 (temporário). O código (BlogPostsController, views e o
  # admin) fica para o futuro: para voltar, troque os redirects pelas rotas comentadas.
  #   get "/blog", to: "blog_posts#index", as: "blog"
  #   get "/blog/categoria/:category", to: "blog_posts#index", as: "blog_category"
  #   get "/blog/:slug", to: "blog_posts#show", as: "blog_post"
  get "/blog", to: redirect("/", status: 302), as: "blog"
  get "/blog/categoria/:category", to: redirect("/", status: 302), as: "blog_category"
  get "/blog/*rest", to: redirect("/", status: 302), as: "blog_post", format: false

  # Stories
  resources :stories, only: [:index, :create]

  # Likes, Favoritos e Notificações
  resources :likes,     only: [:create, :destroy]
  resources :favorites, only: [:index, :create, :destroy]
  resources :notifications, only: [:index]

  # =================================================================
  # 3. FUNCIONALIDADES DE DISCOVERY / LEAD
  # =================================================================

  get "/discover_3d",         to: "users#discover_3d",     as: :discover_3d
  get "/discover_3d/gallery", to: "discover_3d#gallery",    as: :discover_3d_gallery
  # Olho de "Explorar cidades": some só da busca por cidades (o mapa tem o seu)
  post "/discover_3d/gallery/visibility", to: "discover_3d#toggle_city_search_visibility", as: :discover_3d_gallery_visibility


  # Lead/Swipe
  get  "/lead",        to: "users#lead",   as: :lead
  post "/lead",        to: "users#lead"
  post "/lead/reject", to: "users#reject", as: :reject_user
  post "/lead/rewind", to: "users#rewind", as: :rewind_lead

  # Iniciar chat direto
  post 'start_chat/:user_id', to: 'matches#start_chat', as: :start_chat

  # Responder uma pergunta do perfil (só Gold): a resposta vira mensagem na conversa
  post 'users/:user_id/prompt_replies', to: 'prompt_replies#create', as: :user_prompt_replies

  # =================================================================
  # 4. MATCHES E MENSAGENS (CONSOLIDADO)
  # =================================================================
  # Aqui juntamos a exibição, as mensagens e a ação de limpar conversa
  resources :matches, only: [:index, :show] do
    # Rotas aninhadas (mensagens dentro do match)
    # update = Editar · destroy = Apagar para todos · hide = Apagar para mim
    resources :messages, only: [:index, :create, :update, :destroy] do
      member do
        post :react
        post :hide
      end
    end

    # Ações de membro (agem sobre um match específico)
    member do
      delete :clear_conversation # só para quem pediu
      patch  :mute               # liga/desliga as notificações da conversa
      post   :read               # abriu a conversa: o que chegou fica lido (chat_logic.js)
      delete :unmatch            # "Desfazer match" (menu da conversa)
    end
  end

  # =================================================================
  # 5. USUÁRIOS (CONSOLIDADO)
  # =================================================================
  
  # IMPORTANTE: Rotas específicas de /users/ devem vir ANTES de resources :users
  # para não confundir "nearby" com um ID de usuário (ex: users/1)
  get "/users/nearby", to: "users#nearby"

  resources :users, only: [:show, :update] do
    # Ações de membro (agem sobre um ID específico: /users/:id/block)
    member do
      post   :block
      delete :unblock
    end

    # Ações de coleção (agem sobre a lista ou contexto geral: /users/update_location)
    collection do
      post :update_location
      post :toggle_visibility
    end
  end

  # Funcionalidades extras de usuário
  get "/safety_center",         to: "users#safety_center",   as: :safety_center
  get "/safety_center/history", to: "users#safety_history",  as: :safety_history
  get "/report_incident",       to: "reports#new",           as: :report_incident # "Fazer uma denúncia"
  get "/meu-perfil",      to: "users#me_profile",      as: :my_profile
  # Mudar senha (Meu Perfil → configurações)
  get   "/meu-perfil/senha",      to: "password_changes#edit",      as: :change_password
  patch "/meu-perfil/senha",      to: "password_changes#update"
  post  "/meu-perfil/senha/link", to: "password_changes#send_link", as: :change_password_link
  # Privacidade e localização (Meu Perfil → configurações)
  get  "/privacidade",            to: "users#privacy_settings",      as: :privacy_settings
  post "/privacidade/localizacao", to: "users#toggle_share_location", as: :privacy_share_location
  post "/privacidade/localizacao/autorizacao", to: "users#location_consent", as: :privacy_location_consent
  post "/privacidade/idade",       to: "users#toggle_hide_age",       as: :privacy_hide_age
  post "/privacidade/anuncios",    to: "users#toggle_hide_ads",       as: :privacy_hide_ads
  # Aceites (LGPD): novo aceite dos Termos/Política e autorizações opcionais
  get  "/aceite",                        to: "consents#show",            as: :legal_consent
  post "/aceite",                        to: "consents#create"
  post "/privacidade/autorizacoes/:kind", to: "consents#update_optional", as: :privacy_consent
  # Congelar conta (folha "Encerrar conta" de Meu Perfil)
  post "/conta/congelar",          to: "users#freeze_account",        as: :freeze_account
  get  "/conta/congelada",         to: "users#account_frozen",        as: :account_frozen
  # Conta banida: motivo, saldo e as 48 horas para sacar (item 10 do painel)
  get  "/conta/suspensa",          to: "banned_accounts#show",        as: :banned_account
  # Itens 2 e 6 do painel: aparelho, versão e permissão de localização (app_state.js)
  post "/app/estado", to: "app_states#create", as: :app_state
  # Item 15 do painel: ativar cupom pelo site (o código sobrevive ao cadastro)
  get  "/cupom/:code",        to: "coupon_pages#show",     as: :coupon_page
  post "/cupom/:code/ativar", to: "coupon_pages#activate", as: :activate_coupon_page
  # Filtro de fotos (item 11 do painel): fotos em análise/barradas e pedido de revisão
  get  "/fotos/analise",              to: "photo_reviews#index",  as: :photo_reviews
  post "/fotos/analise/:id/revisao",  to: "photo_reviews#appeal", as: :appeal_photo_review
  get  "/conta/de-volta",          to: "users#account_frozen_return", as: :account_frozen_return
  post "/conta/congelada/sair",    to: "users#leave_frozen_account",  as: :leave_frozen_account
  post "/conta/descongelar",       to: "users#unfreeze_account",      as: :unfreeze_account
  get  "/onboarding",    to: "users#onboarding",          as: :onboarding
  patch "/onboarding",   to: "users#complete_onboarding"
  get  "/onboarding/mapa", to: "users#onboarding_map",     as: :onboarding_map # cadastro, etapa 3
  get '/verificacao', to: 'users#verification', as: :verification
  patch '/verificacao', to: 'users#send_verification', as: :send_verification
  post "/apply_coupon", to: "users#apply_coupon", as: :apply_coupon

  # Edição do próprio perfil
  resource :profile, controller: 'users', only: [:edit, :update] do
    get  "preview",      on: :collection
    post "upload_avatar", on: :collection
    get  "crop_avatar",  on: :collection
    post "apply_crop",   on: :collection
    post "undo_avatar",  on: :collection   # "Desfazer" do aviso "Foto atualizada"
  end

  # Fotos do álbum
  delete 'album_photos/:id', to: 'album_photos#destroy', as: :delete_album_photo
  post   'album_photos/undo', to: 'album_photos#undo',  as: :undo_album_photo  # "Desfazer" do aviso "Foto removida"

  # =================================================================
  # 6. PAGAMENTOS (CHECKOUT)
  # =================================================================
  
  # --- ALTERAÇÃO AQUI: Adicionada a rota para o Modal ---
  resources :plans, only: [:index] do
    collection do
      get :modal
    end
  end
  # ------------------------------------------------------

  post "/checkout",                    to: "checkout#create",                  as: :checkout
  post "/checkout/one_off_message",    to: "checkout#create_one_off_message",  as: :new_one_off_message_payment
  # Renovar/comprar 1 período do plano com o saldo da carteira (PlanWalletPaymentService)
  post "/checkout/saldo",              to: "checkout#create_with_wallet",      as: :wallet_checkout
  post "/webhooks/mercado_pago", to: "webhooks/mercado_pago#create", as: :mercado_pago_webhook

  # Pix pelo Banco Inter (depósito, Mimo, mensagem avulsa — PixChargeService).
  # O Inter acrescenta "/pix" à URL registrada; aceitamos as duas formas.
  post "/webhooks/inter",     to: "webhooks/inter#create", as: :inter_webhook
  post "/webhooks/inter/pix", to: "webhooks/inter#create"
  get  "/pix/:token",         to: "pix_charges#show",   as: :pix_charge
  get  "/pix/:token/status",  to: "pix_charges#status", as: :pix_charge_status, defaults: { format: :json }
  get  "/pix/:token/cartao",  to: "pix_charges#card",   as: :pix_charge_card

  # =================================================================
  # 6b. MIMOS (presentes virtuais) E CARTEIRA
  # =================================================================
  get  "/mimo_items/catalog", to: "mimos#catalog", as: :mimo_items_catalog
  # action `create` (não `send`): nomear uma action `send` sombrearia Kernel#send
  # na instância do controller — mesmo cuidado já aplicado aos eventos AASM na Fase 2.
  post "/mimo/send",          to: "mimos#create",           as: :send_mimo
  post "/mimo/send_with_wallet", to: "mimos#send_with_wallet", as: :send_mimo_with_wallet
  # Botão "Enviar …" da tela nova: paga com o saldo ou, sem saldo, abre o checkout do MP
  post "/mimo/enviar",           to: "mimos#deliver",          as: :deliver_mimo

  get   "/wallet",                to: "wallets#show",           as: :wallet
  post  "/wallet/withdraw",       to: "wallets#withdraw",       as: :withdraw_wallet
  post  "/wallet/deposit",        to: "wallets#deposit",        as: :deposit_wallet
  # Conciliação sob demanda: usada no retorno do checkout do MP, quando a
  # notificação de webhook pode ainda não ter chegado (ou ter se perdido).
  post  "/wallet/reconcile",      to: "wallets#reconcile",      as: :reconcile_wallet
  patch "/wallet/update_pix_key", to: "wallets#update_pix_key", as: :update_wallet_pix_key
  get   "/wallet/transactions",   to: "wallets#transactions",   as: :wallet_transactions

  # --- Views HTML do fluxo de Mimos (consomem os endpoints JSON acima via fetch) ---
  get "/mimos/catalogo",     to: "pages#mimo_catalog",     as: :mimo_catalog_page
  get "/mimos/confirmar",    to: "pages#mimo_confirm",     as: :mimo_confirm_page
  get "/mimos/do-seu-jeito", to: "pages#mimo_custom",      as: :mimo_custom_page
  get "/mimos/recebido/:id", to: "pages#mimo_celebration", as: :mimo_celebration_page
  # "Agradecer a Fulano": a mensagem vai para a conversa de vocês
  post "/mimos/recebido/:id/agradecer", to: "mimo_thanks#create", as: :mimo_thanks

  # Anúncios (item 17 do painel do ADM 2): contadores e "Mandar p/ Fulano" nos Mimos
  post "/anuncios/:id/visto",  to: "ads#seen",  as: :ad_seen
  post "/anuncios/:id/toque",  to: "ads#click", as: :ad_click
  post "/anuncios/:id/mandar", to: "ads#share", as: :ad_share

  # Visitas do site (etapa 4 do painel do ADM 2): eventos do navegador e links de divulgação
  post "/site/evento", to: "site_events#create", as: :site_event
  get  "/l/:slug",     to: "site_links#show",    as: :site_link, constraints: { slug: /[a-zA-Z0-9-]{1,60}/ }

  # Página da loja parceira (vouchers, item 16 do painel do ADM 2) — acesso próprio da loja
  get  "/loja",           to: "partner_store#show",   as: :partner_store
  post "/loja/entrar",    to: "partner_store#login",  as: :partner_store_login
  post "/loja/sair",      to: "partner_store#logout", as: :partner_store_logout
  get  "/loja/voucher",   to: "partner_store#lookup", as: :partner_store_lookup
  post "/loja/confirmar", to: "partner_store#redeem", as: :partner_store_redeem
  get "/mimos/depositar",    to: "pages#mimo_deposit",     as: :mimo_deposit_page
  get "/carteira",           to: "pages#mimo_wallet",      as: :mimo_wallet_page
  get "/carteira/sacar",     to: "pages#mimo_withdraw",    as: :mimo_withdraw_page

  # =================================================================
  # 7. SISTEMA
  # =================================================================
  mount ActionCable.server => '/cable'
  get "up" => "rails/health#show", as: :rails_health_check

  # --- ADICIONE ESTAS DUAS LINHAS ABAIXO ---
  get "/service-worker.js" => "rails/pwa#service_worker", as: :pwa_service_worker
  get "/manifest.json" => "rails/pwa#manifest", as: :pwa_manifest
  # ----------------------------------------

  # =================================================================
  # 8. PAINEL ADMIN WEB (Devise auth + admin? check)
  # =================================================================
  namespace :admin do
    # /admin abre a Central (public/admin/index.html); as telas Rails continuam em /admin/...
    root to: redirect('/admin/index.html')
    # Código do celular para abrir as telas antigas do admin (item 8 do painel)
    get  'verificar', to: 'mfa#show',   as: :mfa
    post 'verificar', to: 'mfa#create'
    resources :settings, only: [:index, :edit, :update]
    resources :blog_posts, only: [:index, :new, :create, :edit, :update, :destroy]
    resources :coupons
    # Saques da carteira (Mimos): aprovar, recusar, dar baixa e reenviar o Pix
    # Avisos em massa (ex.: nova atualização): push + folha "Novidade" para todas as contas
    resources :announcements, path: "avisos", only: [ :index, :create ] do
      post :test, on: :collection
    end
    resources :withdrawals, path: "saques", only: [ :index ] do
      patch :minimum, on: :collection # valor mínimo de saque (AppConfig)
      member do
        patch :approve
        patch :reject
        patch :mark_paid
        patch :refresh
        patch :retry_payout
        patch :return_to_wallet
      end
    end
  end

  # =================================================================
  # 9. PUSH SUBSCRIPTIONS
  # =================================================================
  resources :push_subscriptions, only: [:create, :destroy] do
    collection do
      post :apns, action: :create_apns
      post :fcm, action: :create_fcm
    end
  end

  resources :reports, only: [:create]

  # Assinatura mensal no cartão de crédito (Mercado Pago Assinaturas)
  post   "/assinatura",         to: "subscriptions#create",   as: :subscription
  get    "/assinatura/retorno", to: "subscriptions#callback", as: :subscription_callback
  delete "/assinatura",         to: "subscriptions#destroy"

  # Central de Segurança: conta o uso (compartilhar local / Modo Pânico) para a tela Segurança do admin
  post "/safety_events", to: "safety_events#create", as: :safety_events

  # Folha "Novidade" (aviso em massa do admin) fechada: não aparece de novo
  post "/novidades/:id/visto", to: "announcement_views#create", as: :announcement_seen

  # Rota exclusiva para receber a localização do app nativo Android
  namespace :api do
    post 'atualizar_localizacao', to: 'locations#update'

    # =============================================================
    # API REST v1 — Autenticação JWT
    # =============================================================
    namespace :v1 do
      post 'app_state', to: 'app_states#create'
      post   :login,    to: 'auth#login'
      # Entrada da Central: senha + código do celular, acesso de 12 horas (item 8 do painel)
      post   'admin/session',     to: 'admin_sessions#create', as: :admin_session
      post   'admin/session/otp', to: 'admin_sessions#verify', as: :admin_session_otp
      get    :matches,  to: 'matches#index'
      get    :messages, to: 'messages#index'

      # -------------------------------------------------------
      # Admin Dashboard — requer admin: true + JWT válido
      # -------------------------------------------------------
      namespace :admin do
        # Filtro de fotos (item 11): fila, Liberar/Barrar e liga/desliga
        get   'photos',             to: 'photos#index'
        patch 'photos/settings',    to: 'photos#settings'
        post  'photos/:id/approve', to: 'photos#approve', as: :photo_approve
        post  'photos/:id/block',   to: 'photos#block',   as: :photo_block
        get :devices,     to: 'devices#index' # itens 2 e 6: permissão de localização e versões do app
        # Itens 14 e 15: os três planos lado a lado e "Cupons e parcerias"
        resources :tiers, only: [:index, :update]
        get 'coupons/batch/:key', to: 'coupons#batch', as: :coupon_batch
        resources :coupons, only: [:index, :create, :update]
        patch 'ads/settings', to: 'ads#settings'
        get   'ads/diagnose', to: 'ads#diagnose'
        get   'vouchers',                       to: 'vouchers#index'
        patch 'vouchers/settings',              to: 'vouchers#settings'
        post  'vouchers/partners',              to: 'vouchers#create_partner'
        patch 'vouchers/partners/:id',          to: 'vouchers#update_partner'
        post  'vouchers/partners/:id/access',   to: 'vouchers#access'
        post  'vouchers/partners/:id/codes',    to: 'vouchers#codes'
        post  'vouchers/partners/:id/pay',      to: 'vouchers#pay'
        resources :ads, only: [:index, :create, :update, :destroy]
        get   'visits',            to: 'visits#show'
        get   'visits/today',      to: 'visits#today'
        get   'visits/export',     to: 'visits#export'
        patch 'visits/settings',   to: 'visits#settings'
        get   'visits/links',      to: 'visits#links'
        post  'visits/links',      to: 'visits#create_link'
        patch 'visits/links/:id',  to: 'visits#update_link'
        get    'site',             to: 'site#show'
        put    'site/draft',       to: 'site#save_draft'
        delete 'site/draft',       to: 'site#discard_draft'
        post   'site/preview',     to: 'site#preview'
        post   'site/publish',     to: 'site#publish'
        get    'site/history',     to: 'site#history'
        post   'site/restore/:id', to: 'site#restore'
        post   'site/assets',      to: 'site#upload'
        get :stats,       to: 'stats#show'
        get :live_map,    to: 'live_map#index'
        get :analytics,   to: 'analytics#show'
        get :heatmap,     to: 'heatmap#index'
        get :performance, to: 'performance#show'
        get :insights,    to: 'insights#show'
        get :bi_export,   to: 'bi_export#show'
        get :engagement,             to: 'engagement#show'
        # "Inteligência Política" removida: opinião política é dado pessoal sensível (LGPD, art. 11)

        resources :users, only: [:index, :show] do
          collection do
            post :export # item 13: planilha só para o dono, com registro na Auditoria
          end
          member do
            patch :ban
            patch :update_subscription
          end
        end

        resources :logs, only: [:index]

        # ── Central de administração (public/admin/index.html, fonte em admin_central/) ──
        get :activity,         to: 'activity#index'
        get :funnel,           to: 'funnel#show'
        get :feature_adoption, to: 'feature_adoption#show'
        get :cities,           to: 'cities#index'
        get :revenue,          to: 'revenue#show'
        get :market_report,    to: 'market_report#show'
        get   :app_settings,   to: 'app_settings#show'
        patch :app_settings,   to: 'app_settings#update'
        get :me, to: 'me#show'
        resources :team, only: [:index, :create, :update, :destroy]

        scope :mimos, controller: :mimos, as: :mimos do
          get    :catalog
          get    :analytics
          get    :transactions
          post   'transactions/:id/refund', action: :refund, as: :refund
          post   :items,          action: :create_item
          patch  'items/:id',     action: :update_item, as: :item
          delete 'items/:id',     action: :destroy_item
          post   :categories,     action: :create_category
          patch  'categories/:id', action: :update_category, as: :category
          patch  :reorder
          post   :bulk_price
          patch  :settings,       action: :update_settings
        end

        get :wallet_summary, path: 'wallet/summary', to: 'wallet#summary'
        get :wallet_ledger,  path: 'wallet/ledger',  to: 'wallet#ledger'
        get :wallet_banned,  path: 'wallet/banned',  to: 'wallet#banned'
        resources :payouts, only: [:index] do
          member do
            patch :approve
            patch :reject
            patch :mark_paid
            patch :return_to_wallet
          end
        end

        resources :stories, only: [:index, :destroy]
        get   :safety, to: 'safety#show'
        patch 'safety/panic/:id/follow_up', to: 'safety#follow_up', as: :safety_follow_up
        resources :prompts, only: [:index, :create, :update]
        get  'broadcasts/estimate', to: 'broadcasts#estimate', as: :broadcasts_estimate
        resources :broadcasts, only: [:index, :create]

        resources :reports, only: [:index] do
          member do
            patch :resolve
          end
        end

        # Saques dos usuários (Mimos). Sem estas rotas nenhuma WithdrawalRequest
        # conseguia sair de "pending" — o valor ficava reservado indefinidamente.
        resources :withdrawals, only: [:index] do
          member do
            patch :approve
            patch :reject
            patch :mark_paid
          end
        end

        # Gestão de Planos SaaS
        resources :plans, except: [:new, :edit]

        # Configurações dinâmicas (preços avulsos, etc.)
        resources :settings, only: [:index, :update]

        # Moderação de Fotos e Verificação de Identidade
        resources :moderation, only: [:index] do
          member do
            patch :verify_user
            patch :reject_photo
            patch :undo_rejection
            patch :ban_user
            post  :reanalyze
          end
        end
      end

      patch 'profile/survey', to: 'profiles#update_survey'
    end
  end
  
end