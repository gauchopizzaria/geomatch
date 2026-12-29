require "rails_helper"

# Item 11 do documento do painel do ADM 2: filtro de fotos (Amazon Rekognition).
RSpec.describe "Filtro de fotos", type: :request do
  include ActiveJob::TestHelper

  # PNG 1x1 de verdade (a conferência de "bytes plausíveis" do chat olha a assinatura)
  let(:png) { Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==") }

  let!(:free_plan) { create(:plan, :free) }
  let!(:owner) { create(:user, admin: true, plan: free_plan, onboarding_completed: true) }
  let(:person) { create(:user, plan: free_plan, onboarding_completed: true) }
  let(:client) { instance_double(RekognitionClient) }

  def upload(name = "foto.png")
    file = Tempfile.new([ "gm", ".png" ]).tap { |f| f.binmode; f.write(png); f.rewind }
    Rack::Test::UploadedFile.new(file.path, "image/png", true, original_filename: name)
  end

  def labels(confidence, name: "Exposed Female Nipple")
    [ { "Name" => name, "ParentName" => "Non-Explicit Nudity", "Confidence" => confidence } ]
  end

  def admin_headers(user)
    { "Authorization" => "Bearer #{JwtService.encode(sub: user.id, scope: 'admin', mfa: true)}", "Accept" => "application/json" }
  end

  def turn_on!
    allow(RekognitionClient).to receive(:configured?).and_return(true)
    allow(RekognitionClient).to receive(:new).and_return(client)
    AppConfig.update_app_settings!("photo_filter_enabled" => true)
  end

  before do
    PhotoReview.reset_availability!
    allow(BulkPushSender).to receive(:new).and_return(instance_double(BulkPushSender, deliver: nil, close: nil))
    # Sem libvips/ImageMagick no teste: manda o PNG original (aceito pela Amazon)
    allow(PhotoFilter).to receive(:jpeg_copy) { |path, _type| File.binread(path) }
  end

  it "vem desligado: a foto entra como sempre e nada vai para a Amazon" do
    expect(RekognitionClient).not_to receive(:new)
    sign_in person
    post "/profile/apply_crop", params: { avatar: upload }, headers: { "Accept" => "application/json" }
    expect(response).to have_http_status(:ok)
    expect(person.reload.avatar).to be_attached
    expect(PhotoReview.count).to eq(0)
  end

  context "ligado" do
    before { turn_on! }

    it "nota baixa: a foto aparece na hora (biquíni e peito masculino não contam)" do
      allow(client).to receive(:detect_moderation_labels).and_return(
        [ { "Name" => "Female Swimwear Or Underwear", "ParentName" => "Swimwear or Underwear", "Confidence" => 99.0 },
          { "Name" => "Exposed Male Nipple", "ParentName" => "Non-Explicit Nudity", "Confidence" => 97.0 } ]
      )
      sign_in person
      post "/profile/apply_crop", params: { avatar: upload }, headers: { "Accept" => "application/json" }
      expect(person.reload.avatar).to be_attached
      expect(PhotoReview.last).to have_attributes(status: "approved", kind: "avatar", score: 0)
    end

    it "nota média: não aparece, vai para a fila, e o Samuel libera" do
      allow(client).to receive(:detect_moderation_labels).and_return(labels(70))
      sign_in person
      post "/profile/apply_crop", params: { avatar: upload }, headers: { "Accept" => "application/json" }
      expect(response.parsed_body).to include("held" => true)
      review = PhotoReview.last
      expect(person.reload.avatar.attached? && person.avatar.blob.id == review.blob_id).to be(false) # fica a foto de antes
      expect(review).to have_attributes(status: "pending", source: "upload")

      get "/api/v1/admin/photos", headers: admin_headers(owner)
      expect(response.parsed_body["items"].map { |i| i["id"] }).to eq([ review.id ])

      expect {
        post "/api/v1/admin/photos/#{review.id}/approve", headers: admin_headers(owner)
      }.to have_enqueued_job(PhotoReviewNoticeJob).with(review.id)
      expect(person.reload.avatar).to be_attached
      expect(person.avatar.blob.id).to eq(review.blob_id)
      expect(AdminLog.where(action: "photo_approved").count).to eq(1)
    end

    it "nota alta: barrada, a pessoa recebe o motivo e pode pedir revisão; o Samuel barra de vez" do
      allow(client).to receive(:detect_moderation_labels).and_return(labels(96))
      sign_in person
      expect {
        patch "/profile", params: { user: { album_photos: [ upload ] } }
      }.to have_enqueued_job(PhotoReviewNoticeJob)
      expect(flash[:alert]).to include("parece ter nudez")
      expect(person.reload.album_photos).to be_empty
      review = PhotoReview.last
      expect(review.status).to eq("blocked")

      get "/fotos/analise"
      expect(response.body).to include("Pedir revisão")
      post "/fotos/analise/#{review.id}/revisao"
      expect(review.reload).to have_attributes(status: "pending")
      expect(review.appealed_at).to be_present

      post "/api/v1/admin/photos/#{review.id}/block", headers: admin_headers(owner)
      expect(review.reload).to have_attributes(status: "blocked", reviewed_by_id: owner.id)
      expect(review.appealable?).to be(false)
    end

    it "Amazon fora do ar: a foto espera e só aparece quando a Amazon volta e libera" do
      allow(client).to receive(:detect_moderation_labels).and_raise(RekognitionClient::Error, "timeout")
      sign_in person
      patch "/profile", params: { user: { album_photos: [ upload ] } }
      expect(person.reload.album_photos).to be_empty
      review = PhotoReview.last
      expect(review.status).to eq("waiting")

      PhotoFilterSweepJob.perform_now
      expect(review.reload.attempts).to eq(1)

      allow(client).to receive(:detect_moderation_labels).and_return([])
      PhotoFilterSweepJob.perform_now
      expect(review.reload.status).to eq("approved")
      expect(person.reload.album_photos.count).to eq(1)
    end

    it "story em dúvida não é publicado até ser liberado" do
      person.update_columns(latitude: -14.78, longitude: -39.28)
      allow(client).to receive(:detect_moderation_labels).and_return(labels(60))
      sign_in person
      post "/stories", params: { story: { caption: "praia", media: upload } }
      expect(response).to have_http_status(:accepted)
      expect(response.parsed_body).to include("held" => true)
      expect(Story.count).to eq(0)

      PhotoReview.last.approve!(owner)
      expect(Story.last).to have_attributes(user_id: person.id, caption: "praia")
      expect(Story.last.media).to be_attached
    end

    it "foto no chat em dúvida não é enviada" do
      allow(client).to receive(:detect_moderation_labels).and_return(labels(60))
      message = Message.new(sender: person)
      expect(message.attach_picture(upload)).to be(false)
      expect(message.errors.full_messages.join).to include("conferida antes de ir para o chat")
      expect(PhotoReview.last).to have_attributes(kind: "chat", status: "pending")
    end

    it "de madrugada confere as fotos antigas: nota alta sai do perfil, e a revisão pode devolver" do
      person.avatar.attach(io: StringIO.new(png), filename: "minha.png", content_type: "image/png")
      allow(client).to receive(:detect_moderation_labels).and_return(labels(95))
      PhotoRescanJob.perform_now
      review = PhotoReview.last
      expect(review).to have_attributes(source: "rescan", status: "blocked", kind: "avatar")
      expect(person.reload.avatar).not_to be_attached

      review.approve!(owner)
      expect(person.reload.avatar).to be_attached
      expect(person.avatar.blob.id).to eq(review.blob_id)
    end
  end

  describe "Central" do
    it "atendimento vê a fila; financeiro não; só o dono liga o filtro, e sem chaves não liga" do
      owner # o dono é o admin mais antigo
      support = create(:user, admin: true, plan: free_plan, admin_role: "support")
      finance = create(:user, admin: true, plan: free_plan, admin_role: "finance")

      get "/api/v1/admin/photos", headers: admin_headers(support)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["filter"]).to include("enabled" => false, "configured" => false)

      get "/api/v1/admin/photos", headers: admin_headers(finance)
      expect(response).to have_http_status(:forbidden)

      patch "/api/v1/admin/photos/settings", params: { filter: { enabled: true } }.to_json,
            headers: admin_headers(support).merge("Content-Type" => "application/json")
      expect(response).to have_http_status(:forbidden)

      patch "/api/v1/admin/photos/settings", params: { filter: { enabled: true } }.to_json,
            headers: admin_headers(owner).merge("Content-Type" => "application/json")
      expect(response).to have_http_status(:unprocessable_entity)
      expect(AppConfig.app(:photo_filter_enabled)).to be(false)
    end
  end
end
