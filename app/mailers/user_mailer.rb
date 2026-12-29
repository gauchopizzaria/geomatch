class UserMailer < ApplicationMailer
  REJECTION_REASONS = {
    "no_face_in_selfie"           => "Nenhum rosto foi identificado na sua selfie com o documento. Certifique-se de que seu rosto esteja claramente visível.",
    "explicit_content"            => "Uma das imagens enviadas contém conteúdo inapropriado e não pôde ser aceita.",
    "name_not_found_in_document"  => "Seu nome não foi encontrado no documento enviado. Verifique se a frente e o verso do documento estão legíveis.",
    "face_mismatch"               => "O rosto da selfie não corresponde ao rosto no documento. Certifique-se de que a selfie e o documento são seus.",
    "api_error"                   => "Ocorreu um erro ao processar seus documentos. Por favor, tente novamente.",
    "name_partial_match"          => "Não conseguimos confirmar seu nome e sobrenome no documento.",
    # legado — mantido para registros anteriores
    "no_face_detected"            => "Nenhum rosto foi identificado na foto enviada.",
    "name_not_found_in_photo"     => "Seu nome não foi encontrado na foto de verificação."
  }.freeze

  def verification_rejected(user)
    @user             = user
    @rejection_reason = friendly_reason(user.ai_moderation_details)
    mail(to: user.email, subject: "Seus documentos de verificação não foram aprovados — GeoMatch")
  end

  # Conta banida (item 10 do documento do painel): motivo, saldo e prazo para sacar
  def account_banned(user_id, reason = nil)
    @user = User.find_by(id: user_id)
    return unless @user

    @reason   = reason.presence || @user.ban_reason.presence || "Descumprimento dos Termos de Uso"
    @balance  = @user.ban_balance_cents
    @deadline = @user.ban_withdraw_deadline
    @can_withdraw = @user.ban_withdraw_window?
    mail(to: @user.email, subject: "Sua conta no GeoMatch foi suspensa")
  end

  # Motivo legível (tela de verificação e e-mail)
  def self.rejection_reason_text(details)
    return "Motivo não especificado." if details.blank?

    raw_reason = details.is_a?(Hash) ? (details["reason"] || details[:reason]).to_s : ""
    # Recusa pela equipe: o motivo escrito pelo administrador
    admin_message = details.is_a?(Hash) ? (details["message"] || details[:message]).to_s.strip : ""
    return admin_message if raw_reason == "admin_rejected" && admin_message.present?

    REJECTION_REASONS.fetch(raw_reason, "Motivo não especificado.")
  end

  private

  def friendly_reason(details)
    self.class.rejection_reason_text(details)
  end
end
