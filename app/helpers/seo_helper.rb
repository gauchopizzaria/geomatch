module SeoHelper
  # Gera múltiplos schemas em um array (SoftwareApplication + LocalBusiness)
  def schema_application_json
    [
      software_application_schema,
      local_business_schema
    ]
  end

  def software_application_schema
    {
      "@context": "https://schema.org/",
      "@type": "SoftwareApplication",
      "name": "GeoMatch",
      "description": "Conecte-se com pessoas reais a até 300 metros de você em tempo real. Chat instantâneo, mapa interativo e segurança em primeiro lugar.",
      "applicationCategory": "SocialNetworkingApplication",
      "operatingSystem": ["iOS", "Android"],
      # Preços do banco (plans), os mesmos da página inicial e de /plans
      "offers": schema_plan_offers,
      "aggregateRating": {
        "@type": "AggregateRating",
        "ratingValue": "4.8",
        "ratingCount": "1250"
      },
      "url": "https://geomatchbr.com",
      "downloadUrl": [
        "https://testflight.apple.com/join/d2WGpc3D",
        "https://play.google.com/store/apps/details?id=com.geomatch.app"
      ],
      "image": image_url("logo-geomatch.svg"),
      "author": {
        "@type": "Organization",
        "name": "GEOMATCH SOLUCOES E SERVICOS ONLINE LTDA",
        "url": "https://geomatchbr.com"
      }
    }
  end

  def local_business_schema
    {
      "@context": "https://schema.org/",
      "@type": "LocalBusiness",
      "name": "GeoMatch",
      "description": "Aplicativo brasileiro de conexões em tempo real baseado em localização",
      "url": "https://geomatchbr.com",
      "telephone": "+55 11 4040-1212",
      "email": "suporte@geomatchbr.com",
      "image": image_url("logo-geomatch.svg"),
      "address": {
        "@type": "PostalAddress",
        "streetAddress": "São Paulo",
        "addressLocality": "São Paulo",
        "addressRegion": "SP",
        "postalCode": "01311-100",
        "addressCountry": "BR"
      },
      "sameAs": [
        "https://www.instagram.com/geomatchbr/",
        "https://www.facebook.com/geomatchbr",
        "https://twitter.com/geomatchbr"
      ],
      "priceRange": schema_price_range
    }
  end

  def schema_plans
    @schema_plans ||= Plan.active.order(:price_cents).to_a
  rescue ActiveRecord::ActiveRecordError
    []
  end

  def schema_plan_offers
    schema_plans.map do |plan|
      { "@type": "Offer", "price": format("%.2f", plan.price_cents.to_i / 100.0),
        "priceCurrency": plan.price_currency.presence || "BRL", "name": "GeoMatch #{plan.name}" }
    end
  end

  # "R$ 0 - R$ 47,99/mês"
  def schema_price_range
    return "R$ 0" if schema_plans.empty?

    low, high = schema_plans.map { |plan| plan.price_cents.to_i }.minmax
    fmt = ->(cents) { cents.zero? ? "R$ 0" : number_to_currency(cents / 100.0, unit: "R$ ", separator: ",", delimiter: ".") }
    "#{fmt.(low)} - #{fmt.(high)}/mês"
  end

  # Renderiza JSON-LD como <script type="application/ld+json">
  # Suporta array de schemas (múltiplos)
  def render_schema_json
    schemas = schema_application_json
    tags = []

    schemas.each do |schema|
      # to_json já escapa <, > e & (\u003c...), então dá para marcar como seguro. Sem o
      # html_safe o conteúdo saía com &quot; e o JSON-LD ficava ilegível para o Google.
      tags << tag.script(schema.to_json.html_safe, type: "application/ld+json")
    end

    tags.join("\n").html_safe
  end

  # Gera metatags Open Graph + Twitter Card
  def page_meta_tags(title: nil, description: nil, image: nil, url: nil)
    {
      title: title || "GeoMatch — Conecte-se com pessoas reais perto de você",
      description: description || "Veja quem está a até 300 metros de você em tempo real. Chat instantâneo, mapa interativo, segurança em primeiro lugar.",
      image: image || image_url("logo-geomatch.svg"),
      url: url || request.url,
      og_title: title || "GeoMatch",
      og_description: description || "Conecte-se com pessoas reais a 300 metros de você.",
      og_image: image || image_url("logo-geomatch.svg"),
      og_type: "website",
      tw_card: "summary_large_image",
      tw_title: title || "GeoMatch",
      tw_description: description || "Conecte-se com pessoas reais perto de você.",
      tw_image: image || image_url("logo-geomatch.svg")
    }
  end

  # Renderiza metatags no layout
  def render_page_meta_tags(meta_hash)
    tags = []

    # Título da página (já gerenciado pelo Rails via <title>)

    # Description
    tags << tag.meta(name: "description", content: meta_hash[:description])
    tags << tag.meta(name: "theme-color", content: "#F4DFC4")

    # Open Graph (Facebook, LinkedIn)
    tags << tag.meta(property: "og:title", content: meta_hash[:og_title])
    tags << tag.meta(property: "og:description", content: meta_hash[:og_description])
    tags << tag.meta(property: "og:image", content: meta_hash[:og_image])
    tags << tag.meta(property: "og:type", content: meta_hash[:og_type])
    tags << tag.meta(property: "og:url", content: meta_hash[:url])

    # Twitter Card
    tags << tag.meta(name: "twitter:card", content: meta_hash[:tw_card])
    tags << tag.meta(name: "twitter:title", content: meta_hash[:tw_title])
    tags << tag.meta(name: "twitter:description", content: meta_hash[:tw_description])
    tags << tag.meta(name: "twitter:image", content: meta_hash[:tw_image])

    # Canonical URL
    tags << tag.link(rel: "canonical", href: meta_hash[:url])

    # Keywords (opcional, mas bom ter)
    tags << tag.meta(name: "keywords", content: "geolocalização, mapa, chat, conexões, pessoas próximas, aplicativo")

    tags.join("\n").html_safe
  end

  # FAQ Schema — para página de suporte
  def schema_faq_json(faqs)
    {
      "@context": "https://schema.org/",
      "@type": "FAQPage",
      "mainEntity": faqs.map do |faq|
        {
          "@type": "Question",
          "name": faq[:question],
          "acceptedAnswer": {
            "@type": "Answer",
            "text": faq[:answer]
          }
        }
      end
    }
  end

  # Breadcrumb Schema — navegação estruturada
  def schema_breadcrumb_json(breadcrumbs)
    # breadcrumbs = [
    #   { name: "Home", url: "/" },
    #   { name: "Blog", url: "/blog" },
    #   { name: "Post Title", url: "/blog/post-title" }
    # ]
    {
      "@context": "https://schema.org/",
      "@type": "BreadcrumbList",
      "itemListElement": breadcrumbs.each_with_index.map do |crumb, index|
        {
          "@type": "ListItem",
          "position": index + 1,
          "name": crumb[:name],
          "item": "https://geomatchbr.com#{crumb[:url]}"
        }
      end
    }
  end

  # Organization Schema com todos os detalhes
  def schema_organization_json
    {
      "@context": "https://schema.org/",
      "@type": "Organization",
      "name": "GeoMatch",
      "url": "https://geomatchbr.com",
      "logo": image_url("logo-geomatch.svg"),
      "description": "Plataforma de conexões em tempo real baseada em geolocalização",
      "foundingDate": "2025",
      "foundingLocation": "São Paulo, Brazil",
      "email": "suporte@geomatchbr.com",
      "telephone": "+55 11 4040-1212",
      "sameAs": [
        "https://www.instagram.com/geomatchbr/",
        "https://www.facebook.com/geomatchbr",
        "https://twitter.com/geomatchbr"
      ],
      "address": {
        "@type": "PostalAddress",
        "streetAddress": "São Paulo",
        "addressLocality": "São Paulo",
        "addressRegion": "SP",
        "postalCode": "01311-100",
        "addressCountry": "BR"
      }
    }
  end
end
