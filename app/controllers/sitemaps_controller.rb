class SitemapsController < ApplicationController
  skip_before_action :require_onboarding!

  # Só páginas públicas, sem login (item 13 dos ajustes do site): /safety_center e
  # /discover_3d pedem login e o blog está fora do ar (item 11) — nada disso entra aqui.
  # O arquivo estático public/sitemap.xml foi removido: ele era servido no lugar desta
  # rota e ainda listava as páginas com login.
  def index
    @static_pages = [
      { url: root_path, priority: 1.0, changefreq: "weekly" },
      { url: plans_path, priority: 0.8, changefreq: "monthly" },
      { url: suporte_path, priority: 0.6, changefreq: "monthly" },
      { url: terms_path, priority: 0.4, changefreq: "yearly" },
      { url: privacy_path, priority: 0.4, changefreq: "yearly" },
      { url: account_deletion_path, priority: 0.3, changefreq: "yearly" }
    ]

    respond_to do |format|
      format.xml
    end
  end
end
