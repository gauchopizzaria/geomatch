# GeoMatch Central (painel admin) — como está neste projeto

- **Fonte:** `admin_central/src/`. **Build:** `python admin_central/build.py` → gera `public/admin/index.html` (não edite o gerado).
- **Endereço:** `/admin` abre a Central (`/admin/index.html`). As telas Rails continuam e aparecem no menu em "Outras telas do admin": Avisos de atualização, Saques (detalhado, com o status do envio), Cupons, Blog e Valores avulsos.
- **Backend:** todas as rotas de `API_BACKEND.md` existem em `app/controllers/api/v1/admin/` e respondem com dados reais, então o selo "Prévia" não aparece em produção. Testes: `spec/requests/api/v1/admin/central_spec.rb`.
- **Regras editáveis sem deploy** ficam em `AppConfig` (tabela `app_configs`): taxas e limites dos Mimos, categorias do catálogo e configurações do app. Sem nada gravado, valem os mesmos valores que eram fixos no código.

## O que é diferente do pacote original

- **Taxas dos Mimos:** no GeoMatch são 12% no total, e os 4,99% do Mercado Pago saem de dentro deles. A Central mostra 7,01% + 4,99%, e quem recebe continua com 88%.
- **Saques:** o GeoMatch tem o passo "aprovado, aguardando Pix". No modo manual, aprova, envia o Pix pelo app do banco e clica em "Marcar como pago". No automático (`PIX_PAYOUT_PROVIDER=inter`, ver `docs/saques-banco-inter.md`), o Banco Inter envia e o saque é dado como pago sozinho quando ele confirma. A fila mostra o saldo do Inter e "Aprovar no app do Inter" quando a integração exige aprovação.
- **Estorno de mimo** (`MimoRefundService`): se foi pago com Pix ou cartão, o Mercado Pago devolve para quem enviou; se foi pago com saldo, volta para o saldo. O valor sai do saldo de quem recebeu, e o que já tiver sido sacado vira pendência em `WalletReconciliation`.
- **Comunicação:** usa os Avisos (push por segmento e agendamento). A folha "Novidade" no app continua nos Avisos de atualização (`/admin/avisos`).
- **Equipe:** hoje há um papel só, administrador com acesso total. "Convidar" dá acesso de admin a uma conta GeoMatch que já existe. Papéis por área e verificação em 2 etapas ainda não existem.
- **Ainda sem dado no app (aparecem vazios):**
  - denúncia de story e visualizações de story;
  - match desfeito;
  - origem do "Assinar" (gatilhos de upgrade);
  - versão do app por aparelho;
  - disponibilidade e p95 (precisa de monitor externo).
- **Prazo de resgate do mimo por celular:** fica guardado, mas ainda não expira sozinho.
- **Removido:** "Inteligência Política" e o uso de `political_interests` nos insights (LGPD, art. 11). Os interesses agora vêm dos hobbies do perfil, só com 50+ pessoas.

---

# GeoMatch Central: nova tela de administração

Este pacote substitui a tela atual de `https://geomatch-cvtv.onrender.com/admin` pela Central nova.

Veja como ela deve ficar, com dados de exemplo: https://claude.ai/artifact/QyNPF5uhaWAVvw2DZB1FH3

---

## O que tem no pacote

| Arquivo | O que é |
|---|---|
| `index.html` | **O painel pronto**, num arquivo só (HTML, CSS e JS embutidos). É ele que vai para produção. |
| `API_BACKEND.md` | **O trabalho de backend:** rotas que já existem e continuam valendo, campos extras, rotas novas com o formato do JSON, o que remover, segurança e uma ordem sugerida de 4 semanas. |
| `src/` | Código-fonte do painel, separado por área. Edite aqui, não no `index.html`. |
| `build.py` | Junta `src/` + `vendor/` e gera o `index.html` de novo (`python3 build.py`). |
| `vendor/leaflet.css` | CSS do mapa, embutido pelo build. |

### Arquivos em `src/`

- `shell.html`: estrutura da página (login, menu, topo, camadas).
- `styles.css`: design system (cores da marca, tema claro/escuro, componentes).
- `core.js`: API, login, navegação, componentes, janelas, gráficos e mapas.
- `data.js`: dados de exemplo (modo demonstração e telas ainda sem backend).
- `mod-command.js`: Visão geral, Mapa ao vivo, Usuários e Cidades.
- `mod-growth.js`: Crescimento e Engajamento.
- `mod-revenue.js`: Receita, **Mimos**, Carteira/saques e Planos.
- `mod-trust.js`: Verificação, Denúncias, Stories e Segurança.
- `mod-ops.js`: Mercado/parceiros, Notificações, Perguntas do perfil, Configurações, Auditoria e Sistema.

---

## Passo 1: publicar o painel (dá para fazer hoje)

1. Coloque o `index.html` no lugar da tela atual de `/admin`, por exemplo como `public/admin/index.html`, com a rota `/admin` servindo esse arquivo.
2. Se o app usa Content-Security-Policy, libere estes hosts:
   - `cdn.jsdelivr.net` (Chart.js);
   - `unpkg.com` (Leaflet);
   - `*.basemaps.cartocdn.com` (fundo do mapa);
   - `fonts.googleapis.com` e `fonts.gstatic.com` (fontes).
3. Pronto. O painel usa **o mesmo login** de hoje (`POST /api/v1/login`, token Bearer, `user.admin == true`) e as rotas `/api/v1/admin/*` que já existem.

**O que acontece com o que ainda não existe no backend:**
- Se um `GET` novo responder 404, a tela mostra dados de exemplo e o selo **"Prévia · aguardando backend"** no topo.
- Se um `PATCH/POST/DELETE` responder 404, 405 ou 501, aparece um aviso com a rota que falta.

Então nada quebra: cada tela vai "acendendo" conforme a rota fica pronta.

## Passo 2: construir as rotas novas

Tudo está em `API_BACKEND.md`, por prioridade:

1. **Mimos** (catálogo, preços, regras e taxas, envios, estorno) e **Carteira/saques** (fila com risco, aprovar e recusar, extrato).
2. Receita, cidades, funil, atividade ao vivo, stories e Segurança (pânico).
3. Relatório para parceiros (com k-anonimato ≥ 50), notificações, perguntas do perfil, configurações e equipe.

Também: remover `GET /admin/political_intelligence` (dado sensível pela LGPD, art. 11) e aplicar as recomendações de segurança da seção 4 (expiração do token, 2FA para admin, limite de tentativas, auditoria imutável).

## Passo 3: conferir

- Entre em `/admin` com uma conta admin. As telas que já têm backend mostram dados reais; as outras mostram o selo de prévia.
- Se a tela abrir mas um número sair errado, compare o JSON da rota com o formato descrito no `API_BACKEND.md`.

---

## Como editar o painel depois

```bash
# edite os arquivos em src/ e gere de novo:
python3 build.py
```

Não precisa de Node nem de npm. O build só junta os arquivos (Python 3 puro).

## Decisões que valem saber

- **Botão "Ver demonstração" no login:** abre o painel com dados de exemplo, sem mandar nada ao servidor. Útil para mostrar a investidores. Para tirar em produção, remova o `#demo-btn` em `src/shell.html` e o bloco correspondente em `boot()` (`src/core.js`).
- **Janelas e cliques:** os cliques das listas passam por `bindRows`/`bindPager`/`bindSeg` em `core.js`, que não acumulam ouvintes ao recarregar a lista. A tela é recriada a cada navegação. As janelas fecham só a camada de cima (`closeTop`). Mantenha esse padrão nas telas novas.
- **Dinheiro:** sempre em centavos inteiros (`*_cents`). Taxas atuais dos mimos: GeoMatch 8% + Mercado Pago 4%, então quem recebe fica com 88%.
- **Dados para vender:** o painel só mostra dados agregados e anônimos. Conteúdo de conversa privada nunca entra em relatório.
