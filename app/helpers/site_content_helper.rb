# Seções da página inicial com o conteúdo da Central (SiteContent). Se o conteúdo de uma
# seção der erro, ela sai com a versão publicada (na prévia) ou com os textos padrão — a
# página nunca fica vazia. Erro com os próprios padrões é bug de código: sobe normalmente.
module SiteContentHelper
  def site_section(page, key)
    render("pages/landing/#{key}", s: page)
  rescue StandardError => e
    raise if page.defaults?

    Rails.logger.error("[SiteContent] seção #{key} caiu para a versão anterior: #{e.class}: #{e.message}")
    site_section(page.fallback, key)
  end
end
