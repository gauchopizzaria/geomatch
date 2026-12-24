xml.instruct! :xml, version: "1.0", encoding: "UTF-8"
xml.urlset xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9" do
  # Páginas públicas (SitemapsController). Posts e categorias do blog saíram junto com
  # o blog (item 11 dos ajustes do site) — volte com eles quando o blog voltar.
  @static_pages.each do |page|
    xml.url do
      xml.loc "https://geomatchbr.com#{page[:url]}"
      xml.lastmod Time.zone.now.strftime("%Y-%m-%d")
      xml.changefreq page[:changefreq]
      xml.priority page[:priority]
    end
  end
end
