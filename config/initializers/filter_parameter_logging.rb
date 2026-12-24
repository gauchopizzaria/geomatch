# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  # Dados pessoais (Passo 13 das correções LGPD). Casamento parcial: "phone" cobre
  # "receiver_phone", "cpf" cobre "holder_cpf", "document" cobre "document_front" etc.
  :latitude, :longitude, :phone, :cpf, :birthdate, :zip_code, :street, :document, :selfie,
  # Nomes exatos: o casamento parcial esconderia campos úteis para investigar erros
  # (pix_key_type, content_type, error_message).
  /\Apix_key\z/, /\Acontent\z/, /\Amessage\z/
]
