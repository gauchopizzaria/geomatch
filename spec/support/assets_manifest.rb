# Testes sempre leem os assets de app/assets, nunca um public/assets/.manifest.json velho.
#
# Um `assets:precompile` antigo (public/assets, ignorado pelo git) faz o Propshaft servir
# só o que estava no manifesto: arquivos novos, como site_novo.css, quebram a página com
# "asset not present in the asset pipeline". Sem manifesto (CI, máquina limpa) isto não muda nada.
if Rails.root.join("public/assets/.manifest.json").exist?
  Rails.application.config.assets.manifest_path = Rails.root.join("tmp/sem-manifesto-nos-testes.json")
  Rails.application.assets.instance_variable_set(:@resolver, nil)
end
