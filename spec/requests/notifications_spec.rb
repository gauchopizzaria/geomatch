require "rails_helper"

RSpec.describe "Conexões (/notifications)", type: :request do
  # A factory padrão de Plan usa "see_who_liked"; o código lê "see_who_liked_me".
  let(:full_plan) { create(:plan, features: { "see_who_liked_me" => true, "likes_right_unlimited" => true }) }
  let(:free_plan) { create(:plan, :free) }
  let(:me)        { create(:user, onboarding_completed: true, plan: full_plan) }

  before do
    allow(NotificationBroadcastJob).to receive(:perform_later)
  end

  def person(name)
    create(:user, username: name, onboarding_completed: true)
  end

  # Um oi recebido (Like valendo 24 h) e a notificação que vai para "Te deram oi"
  def oi_from(actor, recipient: me, at: Time.current)
    like = Like.create!(liker: actor, liked: recipient, created_at: at)
    Notification.create!(recipient: recipient, actor: actor, action: "te deu um oi", notifiable: like, created_at: at)
  end

  def open_page(as: me, params: {})
    sign_in as, scope: :user
    get "/notifications", params: params
    response.body
  end

  describe "Te deram oi" do
    it "título Conexões, abas Te deram oi / Ois enviados e a faixa de 24 horas" do
      oi_from(person("Ana Souza"))

      page = Nokogiri::HTML(open_page)

      expect(page.at_css(".likes-title").text).to eq("Conexões")
      expect(page.at_css(".likes-subtitle").text).to eq("Pessoas que te deram oi")
      expect(page.css(".likes-tab").map { |tab| tab.text.squish }).to eq([ "Te deram oi 1", "Ois enviados" ])
      expect(page.at_css('[data-panel="received"] .oi-info').text.squish)
        .to eq("1 pessoa te deu oi. Dê oi de volta em até 24 horas e a conversa abre em Mensagens.")
    end

    it "mostra cada pessoa uma vez; fora ficam bloqueados, Mimo, conexões e ois vencidos" do
      ana = person("Ana Souza")
      oi_from(ana)

      bia = person("Bia Lima")
      oi_from(bia)
      Block.create!(blocker: me, blocked: bia)

      carla = person("Carla Dias")
      Notification.create!(recipient: me, actor: carla, action: "te enviou um Mimo", notifiable: carla)

      dani = person("Dani Alves") # conectou: só em Mensagens
      oi_from(dani)
      Match.create!(user: me, matched_user: dani, status: "matched")

      eva = person("Eva Rocha") # o oi venceu
      oi_from(eva, at: 25.hours.ago)
      Like.find_by(liker: eva, liked: me).update_columns(expires_at: 1.hour.ago)

      body = open_page

      expect(body.scan("data-notification-id=").size).to eq(1)
      expect(body).to include('<span class="likes-tab-count">1</span>')
      expect(body).to include("Ana")
      expect(body).not_to include("Bia", "Carla", "Dani", "Eva")
    end

    it "selo do tempo que falta: em horas e, com menos de 1 hora, em minutos e vermelho" do
      oi_from(person("Ana Souza"), at: 3.hours.ago)
      Like.last.update_columns(expires_at: 21.hours.from_now + 5.minutes)
      oi_from(person("Bia Lima"), at: 23.hours.ago)
      Like.last.update_columns(expires_at: 40.minutes.from_now)

      page = Nokogiri::HTML(open_page)
      timers = page.css('[data-panel="received"] .oi-timer')

      expect(timers.map { |t| t.text.squish }).to contain_exactly("Faltam 21 h", "Faltam 40 min")
      expect(timers.find { |t| t.text.include?("40 min") }["class"]).to include("is-urgent")
      expect(timers.find { |t| t.text.include?("21 h") }["class"]).not_to include("is-urgent")
    end

    it "mãozinha de dar oi de volta pela própria tela" do
      ana = person("Ana Souza")
      oi_from(ana)

      page = Nokogiri::HTML(open_page)
      form = page.at_css("#like-card-#{ana.id} form.like-card-heart-form")

      expect(form["action"]).to eq("/likes")
      expect(form.at_css('input[name="user_id"]')["value"]).to eq(ana.id.to_s)
      expect(form.at_css('input[name="source"]')["value"]).to eq("likes")
      expect(form.at_css("button")["aria-label"]).to eq("Dar oi de volta para Ana")
      expect(form.at_css("svg.oi-icon")).to be_present
    end

    it "vazio: Ninguém te deu oi ainda" do
      expect(open_page).to include("Ninguém te deu oi ainda")
    end
  end

  describe "Ois enviados" do
    it "lista os ois valendo com o tempo que falta; tira conexões e vencidos" do
      felipe = person("Felipe Alves")
      Like.create!(liker: me, liked: felipe).update_columns(expires_at: 23.hours.from_now + 1.minute)
      bruno = person("Bruno Melo") # conectou
      Like.create!(liker: me, liked: bruno)
      Match.create!(user: me, matched_user: bruno, status: "matched")
      caio = person("Caio Reis") # venceu
      Like.create!(liker: me, liked: caio).update_columns(expires_at: 1.minute.ago)
      davi = person("Davi Luz") # pulei
      Like.create!(liker: me, liked: davi, is_like: false)

      page = Nokogiri::HTML(open_page)
      sent = page.at_css('section[data-panel="sent"]')

      expect(sent["hidden"]).not_to be_nil # abre em "Te deram oi"
      expect(sent.at_css(".oi-info").text.squish)
        .to eq("Seu oi vale por 24 horas. Se a pessoa também der oi nesse tempo, vocês se conectam.")
      expect(sent.css(".oi-card").size).to eq(1)
      expect(sent.at_css("#sent-oi-#{felipe.id} .like-card-name").text.squish).to start_with("Felipe")
      expect(sent.at_css("#sent-oi-#{felipe.id} .oi-card-waiting").text).to eq("Esperando o oi de volta")
      expect(sent.at_css("#sent-oi-#{felipe.id} .oi-timer").text.squish).to eq("Faltam 23 h")
    end

    it "?aba=enviados (link Ver do aviso do Início) abre direto nessa aba" do
      page = Nokogiri::HTML(open_page(params: { aba: "enviados" }))

      expect(page.at_css('section[data-panel="sent"]')["hidden"]).to be_nil
      expect(page.at_css('section[data-panel="received"]')["hidden"]).not_to be_nil
      expect(page.at_css(".likes-tab.is-active").text.squish).to eq("Ois enviados")
      expect(page.at_css(".likes-subtitle").text).to eq("Pessoas para quem você deu oi")
      expect(page.text).to include("Nenhum oi valendo")
    end
  end

  describe "plano que não mostra quem deu oi (Free)" do
    let(:free_me) { create(:user, onboarding_completed: true, plan: free_plan, latitude: -14.7935, longitude: -39.2803) }
    let!(:gold)   do
      create(:plan, code: "gold", name: "Gold", price_cents: 4990, duration_months: 1,
                    features: { "see_who_liked_me" => true, "likes_right_unlimited" => true })
    end

    def with_photo(user, filename)
      user.avatar.attach(io: StringIO.new("fake-jpeg"), filename: filename, content_type: "image/jpeg")
      user
    end

    it "o HTML não leva nome, idade nem a foto original; sem dar oi de volta" do
      ana = with_photo(person("Ana Souza"), "ana-souza-original.jpg")
      oi_from(ana, recipient: free_me)

      body = open_page(as: free_me)

      expect(body).not_to include("Ana")
      expect(body).not_to include("ana-souza-original")
      expect(body).not_to include(ana.avatar.blob.signed_id)
      expect(body).not_to include(ana.avatar.blob.key)
      expect(body).not_to include('action="/likes"')
      expect(body).not_to include("oi-back-btn")
      expect(body).to include('data-action="likes-upsell#open"')
      expect(body).to include("Quem deu oi fica em segredo")
      expect(body).to include("1 pessoa te deu oi.</strong>")
      expect(body).to include("Dê oi também em até 24 horas e vocês se conectam.")
      expect(Nokogiri::HTML(body).at_css(".oi-unlock-cta").text).to eq("Ver quem me deu oi")
    end

    it "com a foto borrada pronta, usa o arquivo da variante (outro blob, nome fixo)" do
      ana = with_photo(person("Ana Souza"), "ana-souza-original.jpg")
      oi_from(ana, recipient: free_me)
      tiny = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("tiny"), filename: "ana-souza-original.jpg",
                                                    content_type: "image/jpeg")
      variant = double(processed: double(image: double(attached?: true, blob: tiny)))
      allow_any_instance_of(ActiveStorage::Attachment).to receive(:variant)
        .with(resize_to_fill: [ 24, 30 ], saver: { quality: 40, strip: true }).and_return(variant)

      page = Nokogiri::HTML(open_page(as: free_me))
      img = page.at_css(".like-card.locked img.like-card-img--blurred")

      expect(img["src"]).to eq("/rails/active_storage/blobs/redirect/#{tiny.signed_id}/oi.jpg")
      expect(page.to_html).not_to include(ana.avatar.blob.signed_id)
      expect(page.to_html).not_to include("ana-souza-original")
    end

    it "sem a foto borrada (ex.: falha ao gerar): só a silhueta" do
      oi_from(with_photo(person("Ana Souza"), "ana.jpg"), recipient: free_me)
      allow_any_instance_of(ActiveStorage::Attachment).to receive(:variant).and_raise(LoadError, "libvips")

      page = Nokogiri::HTML(open_page(as: free_me))

      expect(page.at_css(".like-card.locked .oi-card-silhouette")).to be_present
      expect(page.at_css(".like-card.locked img")).to be_nil
    end

    it "mostra só a distância aproximada e o tempo que falta no card borrado" do
      ana = person("Ana Souza")
      ana.update_columns(latitude: -14.7935 + 0.00135, longitude: -39.2803) # ~150 m
      oi_from(ana, recipient: free_me)
      Like.last.update_columns(expires_at: 23.hours.from_now + 1.minute)

      page = Nokogiri::HTML(open_page(as: free_me))

      expect(page.at_css(".like-card.locked .oi-card-distance").text).to eq("~150 m")
      expect(page.at_css(".like-card.locked .oi-timer").text.squish).to eq("Faltam 23 h")
    end

    it "traz o painel de upgrade com a contagem e o preço real do Gold, indo direto ao checkout" do
      %w[Ana Bia Carla Dani].each { |name| oi_from(person("#{name} Teste"), recipient: free_me) }

      body = open_page(as: free_me)
      sheet = body[/<div class="likes-upsell".*?<\/div>\s*<\/div>\s*<\/div>/m]

      expect(sheet).to include("4 pessoas te deram oi")
      expect(sheet).to include("+1")
      expect(sheet).to include("Com o Gold você vê quem te deu oi")
      expect(sheet).to include("Ver quem me deu oi")
      expect(sheet).to include("R$ 49,90/mês · Cancele quando quiser")
      expect(sheet).to include(%(action="/checkout?plan_id=#{gold.id}"))
      expect(body).not_to include("Ana", "Bia", "Carla", "Dani")
    end
  end

  it "não mostra o painel de upgrade para quem já pode ver quem deu oi" do
    oi_from(person("Ana Souza"))

    expect(open_page).not_to include("likes-upsell-panel")
  end

  describe "POST /likes vindo da tela de Conexões (source=likes)" do
    let(:ana) { person("Ana Souza") }

    before { oi_from(ana) }

    it "conecta e, ao fechar o aviso, volta para Conexões" do
      sign_in me, scope: :user
      post "/likes", params: { user_id: ana.id, source: "likes" },
                     headers: { "ACCEPT" => "text/vnd.turbo-stream.html" }

      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include('data-match-modal-dismiss-path-value="/notifications"')
      expect(Match.for_user(me.id).where(user_id: ana.id).or(Match.for_user(me.id).where(matched_user_id: ana.id))).to exist
    end

    it "se você já tinha dado oi, volta para Conexões (e não para o Início)" do
      Like.create!(liker: me, liked: ana)

      sign_in me, scope: :user
      post "/likes", params: { user_id: ana.id, source: "likes" }

      expect(response).to redirect_to("/notifications")
    end
  end

  # Pular e oi no perfil aberto pela tela de Conexões
  describe "Pular e oi no perfil aberto pela tela de Conexões" do
    let(:ana) { person("Ana Souza") }

    before do
      oi_from(ana)
      sign_in me, scope: :user
      allow(PushNotificationJob).to receive(:perform_later)
    end

    it "Pular: registra e a pessoa some de \"Te deram oi\" (e não aparece em \"Ois enviados\")" do
      get "/notifications"
      expect(response.body).to include(%(id="like-card-#{ana.id}"))
      expect(Nokogiri::HTML(response.body).at_css('meta[name="turbo-cache-control"]')["content"]).to eq("no-cache")

      post "/lead/reject", params: { user_id: ana.id, source: "profile" }
      expect(response).to have_http_status(:ok)
      expect(Like.find_by(liker: me, liked: ana).is_like).to be(false)

      get "/notifications"
      page = Nokogiri::HTML(response.body)
      expect(page.at_css("#like-card-#{ana.id}")).to be_nil
      expect(page.at_css(".likes-tab-count")).to be_nil
      expect(page.css('[data-panel="sent"] .like-card')).to be_empty
    end

    it "oi no perfil: \"Vocês se conectaram\" que abre a conversa sozinho; \"Agora não\" volta ao perfil" do
      post "/likes", params: { user_id: ana.id, source: "profile" },
                     headers: { "ACCEPT" => "text/vnd.turbo-stream.html" }

      match = Match.for_user(me.id).find_by("user_id = :id OR matched_user_id = :id", id: ana.id)
      expect(match).to be_present
      expect(response.body).to include("Vocês se conectaram")
      expect(response.body).not_to include("MATCH")
      expect(response.body).to include(%(data-match-modal-message-path-value="/matches/#{match.id}"))
      expect(response.body).to include(%(data-match-modal-auto-forward-value="#{LikesController::MATCH_AUTO_FORWARD_MS}"))
      expect(response.body).to include("Abrindo a conversa")
      expect(response.body).to include("Agora não")
      expect(response.body).to include(%(data-match-modal-dismiss-path-value="/users/#{ana.id}"))

      get "/notifications"
      expect(response.body).not_to include(%(id="like-card-#{ana.id}")) # conectou: só em Mensagens

      get "/users/#{ana.id}"
      profile = Nokogiri::HTML(response.body)
      expect(profile.at_css(%(button.up-like.is-liked[type="button"]))).to be_present          # já deu oi
      expect(profile.at_css(%(a.up-message[href="/matches/#{match.id}"]))).to be_present       # mensagem abre a conversa
    end

    it "mãozinha no card da grade: tira o card na hora junto com o aviso" do
      post "/likes", params: { user_id: ana.id, source: "likes" },
                     headers: { "ACCEPT" => "text/vnd.turbo-stream.html" }

      expect(response.body).to include(%(<turbo-stream action="remove" target="like-card-#{ana.id}">))
      expect(response.body).to include("Vocês se conectaram")
    end

    it "oi depois de ter pulado: o oi substitui o Pular e conecta" do
      post "/lead/reject", params: { user_id: ana.id, source: "profile" }

      post "/likes", params: { user_id: ana.id, source: "profile" },
                     headers: { "ACCEPT" => "text/vnd.turbo-stream.html" }

      expect(Like.find_by(liker: me, liked: ana).is_like).not_to be(false)
      expect(response.body).to include("Vocês se conectaram")
    end

    it "já conversavam (começaram pelo Mensagem do mapa): sem aviso novo, vai para a conversa" do
      talk = Match.create!(user: me, matched_user: ana)
      talk.messages.create!(sender: ana, content: "oi")

      post "/likes", params: { user_id: ana.id, source: "profile" },
                     headers: { "ACCEPT" => "text/vnd.turbo-stream.html, text/html" }

      expect(response).to redirect_to("/matches/#{talk.id}")
      expect(response).to have_http_status(:see_other)
      expect(flash[:notice]).to eq("Oi enviado! Vocês já estão conversando.")
      expect(Match.for_user(me.id).count).to eq(1)
    end

    it "já tinha dado oi e já estão conectados: a mãozinha leva para a conversa em vez de só avisar" do
      Like.create!(liker: me, liked: ana)
      match = Match.create!(user: me, matched_user: ana, status: "matched")

      post "/likes", params: { user_id: ana.id, source: "profile" }

      expect(response).to redirect_to("/matches/#{match.id}")
      expect(Like.where(liker: me, liked: ana).count).to eq(1) # sem duplicar
    end
  end

  # Botão de oi do perfil (/users/:id): escuro = ainda não deu oi; dourado = já deu
  describe "botão de oi do perfil aberto por Conexões" do
    let(:luan) { person("Luan Victor") }
    let(:sam)  { person("Sam Rocha") }

    before do
      sign_in me, scope: :user
      allow(PushNotificationJob).to receive(:perform_later)
    end

    def profile(user)
      get "/users/#{user.id}"
      Nokogiri::HTML(response.body)
    end

    it "ainda não deu oi: mãozinha que dá oi (form) e \"Mandar mensagem\" pelo start_chat" do
      page = profile(sam)
      button = page.at_css("#profile-like-#{sam.id} form[action^='/likes'] button.up-like")
      expect(button).to be_present
      expect(button["class"]).not_to include("is-liked")
      expect(button.at_css("svg.oi-icon")).to be_present
      expect(page.at_css("#profile-like-#{sam.id} form")["data-action"]).to eq("submit->user-profile#like")
      expect(page.at_css("#profile-message-#{sam.id} form[action='/start_chat/#{sam.id}']")).to be_present
    end

    it "já deu oi e estão conectados (ex.: Luan): mãozinha marcada que só avisa, e mensagem direto na conversa" do
      Like.create!(liker: luan, liked: me)
      Like.create!(liker: me, liked: luan)
      match = Match.create!(user: me, matched_user: luan, status: "matched")

      page = profile(luan)
      button = page.at_css("#profile-like-#{luan.id} button.up-like.is-liked")
      expect(button["type"]).to eq("button")
      expect(button["data-action"]).to eq("user-profile#alreadyLiked")
      banner = Nokogiri::HTML(page.at_css("#profile-like-#{luan.id} template[data-already-liked-template]").inner_html).text.squish
      expect(banner).to include("Você já deu oi para Luan", "Ele vale por 24 horas. Que tal mandar uma mensagem?")
      expect(button["disabled"]).to be_nil
      expect(page.at_css("#profile-like-#{luan.id} form")).to be_nil
      expect(page.at_css("#profile-message-#{luan.id} a.up-message")["href"]).to eq("/matches/#{match.id}")
    end

    it "conversa começada pelo Mensagem, sem oi seu: botão marcado com o aviso de conversa" do
      match = Match.create!(user: me, matched_user: sam)

      page = profile(sam)
      expect(page.at_css("#profile-like-#{sam.id} button.is-liked")).to be_present
      expect(page.at_css("#profile-like-#{sam.id} template").inner_html).to include("Vocês já estão conversando")
      expect(page.at_css("#profile-message-#{sam.id} a.up-message")["href"]).to eq("/matches/#{match.id}")
    end

    it "oi sem conexão: o servidor confirma o botão marcado sem recarregar, com aviso de 24 horas" do
      post "/likes", params: { user_id: sam.id, source: "profile" },
                     headers: { "ACCEPT" => "text/vnd.turbo-stream.html, text/html" }

      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      stream = Nokogiri::HTML(response.body)
      expect(stream.at_css(%(turbo-stream[action="replace"][target="profile-like-#{sam.id}"]))).to be_present
      expect(response.body).to include('class="up-action up-like is-liked"')
      expect(response.body).to include("Oi enviado para Sam. Vale por 24 horas.")
      expect(Like.positive.where(liker: me, liked: sam).count).to eq(1)
    end

    it "oi repetido (outra aba): só o aviso \"Você já deu oi\", sem duplicar" do
      Like.create!(liker: me, liked: sam)

      post "/likes", params: { user_id: sam.id, source: "profile" },
                     headers: { "ACCEPT" => "text/vnd.turbo-stream.html, text/html" }

      expect(response.body).to include("Você já deu oi para", "Sam", "Ele vale por 24 horas. Que tal mandar uma mensagem?")
      expect(response.body).to include("tt-toast--liked")
      expect(response.body).to include(%(target="profile-like-#{sam.id}"))
      expect(Like.where(liker: me, liked: sam).count).to eq(1)
    end

    it "limite de ois: aviso de upgrade e o botão volta a dar oi" do
      allow_any_instance_of(User).to receive(:can_like?).and_return(false)

      post "/likes", params: { user_id: sam.id, source: "profile" },
                     headers: { "ACCEPT" => "text/vnd.turbo-stream.html, text/html" }

      expect(response.body).to include(%(target="upgrade-modal-container"))
      replaced = Nokogiri::HTML(response.body).at_css(%(turbo-stream[target="profile-like-#{sam.id}"]))
      expect(replaced.inner_html).to include("form")
      expect(replaced.inner_html).not_to include("is-liked")
    end
  end

  # O número do menu (Conexões) = pessoas novas em "Te deram oi", com a mesma regra da lista
  describe "contador de ois novos" do
    def badge
      get "/matches"
      Nokogiri::HTML(response.body).at_css("#likes-badge")
    end

    before { sign_in me, scope: :user }

    it "conta uma vez por pessoa, sem Mimo, bloqueados, pulados, conexões e vencidos; abrir a aba zera só os ois" do
      ana = person("Ana Souza")
      oi_from(ana)
      Notification.create!(recipient: me, actor: ana, action: "te deu um oi", notifiable: Like.last) # Ana 2x
      bia = person("Bia Lima")
      oi_from(bia)
      Block.create!(blocker: me, blocked: bia)                                                       # bloqueada
      carla = person("Carla Dias")
      oi_from(carla)
      Like.create!(liker: me, liked: carla, is_like: false)                                          # pulada
      dani = person("Dani Alves")
      mimo = Notification.create!(recipient: me, actor: dani, action: "te enviou um Mimo", notifiable: dani) # Mimo
      eva = person("Eva Rocha")
      oi_from(eva)
      Like.find_by(liker: eva, liked: me).update_columns(expires_at: 1.minute.ago)                   # venceu
      fabi = person("Fabi Reis")
      oi_from(fabi)
      Match.create!(user: me, matched_user: fabi, status: "matched")                                 # conectou

      expect(me.unseen_likes_count).to eq(1)
      expect(badge.text).to eq("1")
      expect(badge["hidden"]).to be_nil
      expect(Nokogiri::HTML(response.body).at_css(".sidebar .nav-text", text: "Conexões")).to be_present

      get "/notifications"
      expect(response.body.scan("data-notification-id=").size).to eq(1) # a lista mostra a mesma 1 pessoa

      expect(badge.key?("hidden")).to be(true)
      expect(mimo.reload.read_at).to be_nil # o Mimo continua não lido
    end

    it "o aviso em tempo real manda o número certo (sem renderizar o card no job)" do
      notification = oi_from(person("Ana Souza"))
      allow(NotificationChannel).to receive(:broadcast_to)

      NotificationBroadcastJob.perform_now(notification)

      expect(NotificationChannel).to have_received(:broadcast_to).with(me, { kind: "like", count: 1 })
    end
  end
end
