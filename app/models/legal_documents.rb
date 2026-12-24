# Versão atual dos Termos de Uso e da Política de Privacidade — o único lugar do
# código com esse número. Ao publicar um texto novo, suba a versão aqui: quem
# aceitou a anterior vê a tela de novo aceite (ConsentsController).
module LegalDocuments
  TERMS_VERSION   = "2.0".freeze
  PRIVACY_VERSION = "2.0".freeze

  def self.version_for(kind)
    case kind.to_s
    when "terms"   then TERMS_VERSION
    when "privacy" then PRIVACY_VERSION
    end
  end
end
