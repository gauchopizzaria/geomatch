require "rails_helper"

# Passo 8 das correções LGPD: autorização obrigatória, documentos apagados após a
# decisão e no prazo, aprovação manual corrigida, registro em admin_logs, motivo da
# recusa com revisão humana e nome + sobrenome no documento.
RSpec.describe "Documentos da verificação (KYC)", type: :request do
  include ActiveJob::TestHelper

  let!(:free_plan) { create(:plan, :free) }
  let(:user) { create(:user, onboarding_completed: true, plan: free_plan, username: "Ana Paula Souza") }

  def png(name = "f.png")
    Rack::Test::UploadedFile.new(StringIO.new("\x89PNG\r\n\x1a\n".b + "0" * 64), "image/png", original_filename: name)
  end

  def attach_documents(person, at: Time.current)
    KycDocuments::ATTACHMENTS.each do |name|
      person.public_send(name).attach(io: StringIO.new("\x89PNG\r\n\x1a\n".b + "0" * 64), filename: "#{name}.png", content_type: "image/png")
    end
    ActiveStorage::Attachment.where(record: person).update_all(created_at: at)
    person.reload
  end

  describe "envio pela tela de verificação" do
    before { sign_in user, scope: :user }

    it "mostra a autorização obrigatória e desmarcada, com o prazo da configuração" do
      get "/verificacao"

      page = Nokogiri::HTML(response.body)
      box = page.at_css('input[name="identity_verification_consent"]')
      expect(box["checked"]).to be_nil
      expect(box["required"]).not_to be_nil
      expect(box.parent.text.squish).to eq(
        "Autorizo a análise do meu documento e da minha selfie, inclusive por serviço automatizado do Google, " \
        "só para confirmar minha identidade. Eles serão apagados em até 30 dias."
      )
      expect(page.text).not_to include("não são compartilhados")
    end

    it "sem a autorização não aceita os documentos" do
      patch "/verificacao", params: { document_front: png, document_back: png, selfie_with_document: png }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(KycDocuments.attached?(user.reload)).to be(false)
      expect(AnalyzeVerificationPhotoJob).not_to have_been_enqueued
    end

    it "com a autorização guarda, registra em user_consents e manda para análise" do
      patch "/verificacao", params: { document_front: png, document_back: png, selfie_with_document: png,
                                       identity_verification_consent: "1" }

      expect(response).to redirect_to(my_profile_path)
      expect(KycDocuments.complete?(user.reload)).to be(true)
      expect(user.user_consents.find_by(kind: "identity_verification")).to have_attributes(granted: true, source: "verification")
      expect(AnalyzeVerificationPhotoJob).to have_been_enqueued.with(user.id)
    end

    it "depois de uma recusa mostra o motivo e permite pedir revisão humana (sem a IA)" do
      user.update_columns(ai_moderation_status: "rejected", ai_moderation_details: { reason: "no_face_in_selfie" })

      get "/verificacao"
      expect(response.body).to include("Nenhum rosto foi identificado")
      expect(Nokogiri::HTML(response.body).at_css('input[name="human_review"]')).to be_present

      patch "/verificacao", params: { document_front: png, document_back: png, selfie_with_document: png,
                                       identity_verification_consent: "1", human_review: "1" }

      expect(user.reload.ai_moderation_status).to eq("manual_review")
      expect(user.ai_moderation_details).to include("reason" => "human_review_requested", "previous_reason" => "no_face_in_selfie")
      expect(AnalyzeVerificationPhotoJob).not_to have_been_enqueued
    end
  end

  describe "decisão da Central (Api::V1::Admin::ModerationController)" do
    let(:admin) { create(:user, admin: true, plan: free_plan) }
    let(:headers) { { "Authorization" => "Bearer #{JwtService.encode({ sub: admin.id, scope: "admin", mfa: true })}", "Accept" => "application/json" } }

    before { attach_documents(user) }

    it "aprovação manual funciona, apaga os três arquivos e registra quem decidiu" do
      perform_enqueued_jobs do
        patch "/api/v1/admin/moderation/#{user.id}/verify_user", headers: headers
      end

      expect(response).to have_http_status(:ok)
      expect(user.reload.verified).to be(true)
      expect(KycDocuments.attached?(user)).to be(false)
      expect(AdminLog.find_by(action: "verify_user", target_id: user.id)).to have_attributes(admin_id: admin.id)
    end

    it "recusa grava o motivo, apaga os arquivos, avisa por e-mail e registra quem decidiu" do
      perform_enqueued_jobs(except: ActionMailer::MailDeliveryJob) do
        patch "/api/v1/admin/moderation/#{user.id}/reject_photo", params: { reason: "Foto ilegível" }.to_json,
              headers: headers.merge("Content-Type" => "application/json")
      end

      user.reload
      expect(user.ai_moderation_status).to eq("rejected")
      expect(UserMailer.rejection_reason_text(user.ai_moderation_details)).to eq("Foto ilegível")
      expect(KycDocuments.attached?(user)).to be(false)
      expect(AdminLog.find_by(action: "reject_photo", target_id: user.id).details).to include("reason" => "Foto ilegível")
      expect(ActionMailer::MailDeliveryJob).to have_been_enqueued
    end

    it "abrir a lista com documentos fica registrado" do
      get "/api/v1/admin/moderation", headers: headers

      log = AdminLog.find_by(action: "kyc_documents_listed")
      expect(log).to have_attributes(admin_id: admin.id)
      expect(log.details["user_ids"]).to include(user.id)
    end
  end

  describe "aprovação automática" do
    it "apaga os documentos logo depois de aprovar" do
      ActiveStorage::Current.url_options = { host: "www.example.com" } # Disk service do teste
      attach_documents(user)
      allow(ImageModerationService).to receive(:analyze_kyc).and_return({ status: :approved, score: 0.99, details: { reason: "verified" } })

      AnalyzeVerificationPhotoJob.perform_now(user.id)

      expect(user.reload.verified).to be(true)
      expect(KycDocuments.attached?(user)).to be(false)
    end
  end

  describe "limpeza diária (PurgeKycDocumentsJob / kyc:purge)" do
    it "simulação só conta; depois apaga só o que passou do prazo e libera novo envio" do
      old = attach_documents(create(:user, plan: free_plan), at: 31.days.ago)
      old.update_columns(ai_moderation_status: "manual_review")
      recent = attach_documents(create(:user, plan: free_plan), at: 2.days.ago)

      expect(PurgeKycDocumentsJob.perform_now(dry_run: true)).to eq(1)
      expect(KycDocuments.attached?(old.reload)).to be(true)

      PurgeKycDocumentsJob.perform_now

      expect(KycDocuments.attached?(old.reload)).to be(false)
      expect(old.ai_moderation_status).to be_nil
      expect(KycDocuments.attached?(recent.reload)).to be(true)
    end
  end

  describe "nome no documento (ImageModerationService)" do
    def check(text, name)
      ImageModerationService.send(:name_check, text, name)
    end

    it "nome e sobrenome: confere; só o primeiro nome ou perfil com um nome só: revisão manual" do
      expect(check("republica federativa ana paula souza", "Ana Paula Souza")).to eq(:full)
      expect(check("ana maria pereira", "Ana Paula Souza")).to eq(:partial)
      expect(check("ana souza", "Ana")).to eq(:partial)
      expect(check("carlos lima", "Ana Paula Souza")).to eq(:none)
      expect(check("anabela souza", "Ana Souza")).to eq(:none) # palavra inteira, não pedaço
    end
  end
end
