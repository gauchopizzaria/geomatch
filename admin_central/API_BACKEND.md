# GeoMatch Central: contrato de API para o backend (Rails)

O painel `index.html` substitui a tela atual de `/admin`. Ele usa o **mesmo login** (`POST /api/v1/login`, token Bearer, `user.admin == true`) e o **mesmo token salvo** (`localStorage.gm_admin_token`). Quem já está logado continua logado.

**Como o painel lida com o que ainda não existe:** se um `GET` novo responder `404`, o módulo mostra dados de exemplo com o selo "Prévia · aguardando backend". Se um `PATCH/POST/DELETE` responder `404`, aparece um aviso dizendo qual rota falta. Ou seja: dá para publicar o painel hoje e ir ligando os módulos conforme o backend fica pronto.

Todos os valores de dinheiro são **centavos inteiros** (`*_cents`). Datas em ISO 8601. Toda ação de escrita deve gravar em `admin_logs` (`action`, `target_type`, `target_id`, `details`).

---

## 1. Como instalar

1. Copie `index.html` para o lugar da view atual de `/admin` (ou sirva como arquivo estático em `public/admin/index.html` e aponte a rota `/admin` para ele).
2. O arquivo é autossuficiente: CSS e JS embutidos; carrega só Chart.js (jsdelivr), Leaflet (unpkg), tiles do CARTO e fontes do Google. Se houver Content-Security-Policy, libere esses hosts.
3. Para editar o painel: mexa nos arquivos de `src/` e rode `python3 build.py`, que gera o `index.html` de novo.

---

## 2. Endpoints que JÁ EXISTEM e continuam sendo usados (sem mudança)

| Método | Rota | Usado em |
|---|---|---|
| POST | `/api/v1/login` | Login |
| GET | `/admin/stats` | Visão geral, badges |
| GET | `/admin/live_map`, `/admin/heatmap` | Mapa |
| GET | `/admin/analytics?from&to` | Visão geral, Crescimento |
| GET | `/admin/users?page&q&plan_id&state&city&gender&age_range&education_level&banned` | Usuários |
| PATCH | `/admin/users/:id/ban`, `/admin/users/:id/update_subscription` | Usuários, Denúncias |
| GET / PATCH / POST | `/admin/moderation`, `.../:id/verify_user`, `reject_photo`, `ban_user`, `undo_rejection`, `reanalyze` | Verificação |
| GET / PATCH | `/admin/reports?page&status&category`, `/admin/reports/:id/resolve` | Denúncias |
| GET | `/admin/performance` | Receita, Sistema |
| GET | `/admin/engagement?days&city&state` | Engajamento |
| GET | `/admin/insights`, `/admin/word_cloud`, `/admin/bi_export` | Mercado |
| GET/POST/PATCH/DELETE | `/admin/plans` | Planos |
| GET | `/admin/logs?page&log_action&user_id` | Auditoria |

> Todas as rotas abaixo têm o prefixo `/api/v1`.

### Campos extras pedidos nos endpoints existentes (opcionais, o painel funciona sem eles)

- `GET /admin/stats` → acrescentar:
  - `users.dau`, `users.mau`, `users.verified`
  - `engagement.matches_7d`, `engagement.real_connections_7d`, `engagement.real_connections_prev_7d` (conexão real = match com 5+ mensagens dos dois lados; é a métrica principal da Central)
  - `moderation.pending_kyc`, `moderation.reported_stories`
  - `wallet.pending_payouts`
- `GET /admin/users` → por item: `verified`, `is_online`, `gender`, `age`; aceitar filtro `verified=true|false`.
- `GET /admin/reports` → por item: `reported {id,name,email,banned,reports_count}` e `photos` (qtd. de prints); em `stats`: `median_response_hours`.
- `GET /admin/plans` → por plano, salvar e devolver `features` (JSON): `unlimited_map`, `see_who_liked`, `see_my_likes`, `unlimited_messages`, `hide_age`, `explore_cities`, `rewind`. Os campos `has_incognito` (modo oculto) e `has_boost` continuam como estão. O painel envia `features` no `POST/PATCH`; sugestão: coluna `features jsonb default '{}'`.
- `GET /admin/performance` → opcional: `app {uptime_pct, p95_ms, errors_24h, version}`, `jobs {queued, failed_24h, latency_s}`.

### Remover

- `GET /admin/political_intelligence` e a seção "Inteligência Política". Opinião política é **dado pessoal sensível** (LGPD, art. 11). Inferir isso a partir de conversas privadas, sem consentimento específico, é risco jurídico e de remoção da App Store. A Central nova não usa mais essa rota.

---

## 3. Endpoints NOVOS

### 3.1 Mimos (prioridade 1)

Modelo sugerido:

```ruby
# mimo_categories: id, key, name, icon, position, active
# mimo_items:      id, mimo_category_id, name, icon, description, position, active, featured
# mimo_tiers:      id, mimo_item_id, key ('simples'|'especial'|'premium'), name, label, price_cents
# mimo_settings:   linha única (ou AppSetting) com as regras abaixo
```

**`GET /admin/mimos/catalog`**
```json
{
  "categories": [{
    "id": 2, "key": "bebidas", "name": "Bebidas", "icon": "🍹", "position": 2, "active": true,
    "items": [{
      "id": 4, "name": "Água de coco", "icon": "🥥", "description": "", "position": 1,
      "active": true, "featured": true,
      "tiers": [
        {"key": "simples",  "name": "Simples",  "label": "coco gelado", "price_cents": 790},
        {"key": "especial", "name": "Especial", "label": "coco grande", "price_cents": 1290},
        {"key": "premium",  "name": "Premium",  "label": "garrafa 1L",  "price_cents": 1990}
      ],
      "stats": {"sent_30d": 165, "gmv_30d_cents": 207075}
    }]
  }],
  "settings": {
    "platform_fee_pct": 8, "gateway_fee_pct": 4,
    "custom_enabled": true, "custom_min_cents": 500, "custom_max_cents": 100000,
    "phone_gift_enabled": true, "gift_claim_days": 30,
    "daily_send_limit_cents": 300000, "min_withdrawal_cents": 2000, "min_deposit_cents": 1000,
    "kyc_required_to_withdraw": true, "thanks_enabled": true
  }
}
```

| Método | Rota | Corpo |
|---|---|---|
| POST | `/admin/mimos/items` | `{ item: {name, icon, category_id, description, active, featured, tiers:[{key,name,label,price_cents}×3]} }` |
| PATCH | `/admin/mimos/items/:id` | mesmo formato, campos parciais (ex.: `{item:{active:false}}`) |
| DELETE | `/admin/mimos/items/:id` | — (recomendado: soft delete, para não quebrar o histórico) |
| POST | `/admin/mimos/categories` | `{ category: {name, icon, active} }` |
| PATCH | `/admin/mimos/categories/:id` | idem |
| PATCH | `/admin/mimos/reorder` | `{ categories: [ids na nova ordem] }` |
| POST | `/admin/mimos/bulk_price` | `{ category_id: id|null, percent: 5, round_90: true }` → devolve o catálogo |
| PATCH | `/admin/mimos/settings` | `{ settings: {...campos acima} }` |

Validações no servidor: 3 níveis obrigatórios; `simples < especial < premium`; preço > 0; `custom_min < custom_max`. **O app deve ler o catálogo e as taxas do banco** (hoje a tabela parece fixa no código): a tela de envio de mimos (`mimo_send_controller`, `data-tiers`) e o cálculo do "quem recebe fica com 88%" passam a vir de `mimo_settings`.

**`GET /admin/mimos/analytics?days=30`**
```json
{
  "kpis": {"gmv_cents":0,"gmv_prev_cents":0,"count":0,"count_prev":0,"avg_ticket_cents":0,
           "platform_revenue_cents":0,"senders":0,"receivers":0,"thanks_rate":63.4,
           "custom_share":8.7,"phone_gifts":0,"phone_gift_signup_rate":41.2,
           "repeat_senders_pct":37.5,"refund_rate":1.3},
  "daily": [{"date":"2026-12-01","count":0,"gmv_cents":0}],
  "by_category": [{"key":"bebidas","name":"Bebidas","icon":"🍹","count":0,"gmv_cents":0}],
  "top_items": [{"id":4,"name":"Água de coco","icon":"🥥","category":"Bebidas","count":0,"gmv_cents":0}],
  "by_tier": {"simples":41,"especial":44,"premium":15},
  "by_method": {"wallet":38,"pix":47,"card":15},
  "by_hour": [24 números, horário de Brasília],
  "flows": [{"from":"male","to":"female","pct":61}],
  "by_city": [{"city":"Salvador","state":"BA","gmv_cents":0,"top_category":"Bebidas"}]
}
```
Contar só mimos com pagamento confirmado.

**`GET /admin/mimos/transactions?page&status&q`** → `{ transactions:[{id, created_at, item:{name,icon}, tier, label, amount_cents, method:'wallet'|'pix'|'card', status:'pending_payment'|'delivered'|'thanked'|'claimed'|'expired'|'refunded', sender:{id,name,email}, receiver:{...}|null, receiver_phone, city}], pagination }`

**`POST /admin/mimos/transactions/:id/refund`** `{ reason }` → estorna para quem enviou e debita de quem recebeu (lançamentos no extrato dos dois). Bloquear se o valor já foi sacado: devolver erro claro.

### 3.2 Carteira e saques (prioridade 1)

- **`GET /admin/wallet/summary`** → `{ custody_cents, pending_payouts_cents, pending_payouts_count, deposits_30d_cents, withdrawals_30d_cents, avg_payout_hours, reconciliation:{last_run_at, status, divergences, pending_deposits}, daily:[{date, deposits_cents, withdrawals_cents}] }`
- **`GET /admin/payouts?status=pending|paid|rejected&page`** →
  ```json
  { "payouts": [{
      "id": 7000, "status": "pending", "amount_cents": 33239, "pix_key_type": "cpf",
      "pix_key_masked": "***.829.188-**", "created_at": "...", "processed_at": null,
      "user": {"id":1,"name":"...","email":"...","verified":false,"account_age_days":147,
               "wallet_cents":0,"mimos_received_30d":12,"distinct_senders_30d":2},
      "risk": {"score": 40, "flags": [{"key":"no_kyc","label":"Sem verificação de identidade"}]}
  }], "pagination": {...} }
  ```
  Sinais de risco sugeridos: `new_account` (< 7 dias), `no_kyc`, `few_senders` (recebeu de 1–2 contas: autoenvio/lavagem), `pix_mismatch` (CPF da chave ≠ CPF do documento), `velocity` (muitos mimos em poucas horas), `high_amount`.
- **`PATCH /admin/payouts/:id/approve`** → dispara o Pix (Mercado Pago) e marca `paid`.
- **`PATCH /admin/payouts/:id/reject`** `{ reason }` → devolve o valor à carteira e avisa o usuário.
- **`GET /admin/wallet/ledger`** → `{ entries:[{id, created_at, type:'deposit'|'withdrawal'|'mimo_sent'|'mimo_received'|'fee'|'refund', user:{id,name}, amount_cents, balance_after_cents, reference}] }`

> Hoje o app já tem `pending_withdrawal_cents` e o pedido de saque com chave Pix. Se o saque já for automático, a fila ainda vale para segurar os de risco alto.

### 3.3 Receita, cidades, funil, atividade (prioridade 2)

- **`GET /admin/revenue`** → `{ mrr_cents, mrr_prev_cents, arr_cents, paying_users, arppu_cents, conversion_pct, churn_pct, ltv_cents, revenue_30d_cents, revenue_prev_30d_cents, by_source_30d:{subscriptions_cents, mimo_fees_cents, avulso_cents}, by_plan:[{name, subscribers, mrr_cents, churn_pct}], months:[{month:'dez', subscriptions_cents, mimo_fees_cents, avulso_cents}] (12), upgrade_triggers:[{key, label, pct}] }`
  `upgrade_triggers` vem de onde a pessoa tocou em "Assinar": o app já chama `openUpgradeModal("invisible")`, `likes_upsell`, `prompt_gold` etc. Basta gravar a origem no checkout.
- **`GET /admin/cities`** → `{ cities:[{city, state, lat, lng, users, active_7d, online_now, new_7d, density_per_km2, avg_people_within_radius, match_rate, verified_pct, female_pct, paying_pct, mimo_gmv_30d_cents}] }`
  `avg_people_within_radius` = média, por usuário ativo, de quantos outros ativos na semana estavam a até 300 m. É a métrica de "liquidez" do app.
- **`GET /admin/funnel?days=30`** → `{ steps:[{key,label,count}] }` na ordem: criou conta → subiu foto → liberou localização → verificou identidade → 1º like → 1º match → trocou mensagem → assinou ou mandou mimo.
- **`GET /admin/activity`** → `{ events:[{kind:'signup'|'match'|'mimo'|'subscription'|'verified'|'report'|'payout', at, text}] }` (últimos 30). Texto sem dados sensíveis: só primeiro nome e cidade.
- **`GET /admin/users/:id`** → o usuário + `matches_count, messages_count, likes_given, likes_received, wallet_cents, mimos:{sent_cents, received_cents}, reports_against, devices:[{platform, app_version, last_ip_city}], timeline:[{at, text}]`.
- **`GET /admin/feature_adoption?days=30`** → `{ features:[{key, label, pct}] }`: mensagens de voz, fotos no chat, reações, stories, prompts, resposta a prompt, mimos, Central de Segurança, outras cidades, mapa 3D.

### 3.4 Confiança (prioridade 2)

- **`GET /admin/stories?status=reported`** → `{ stories:[{id, user:{id,name}, created_at, expires_at, views, reports_count, media_url, kind, caption}], stats:{active, reported, posted_24h, avg_views} }`
- **`DELETE /admin/stories/:id`**
- **`GET /admin/safety`** → `{ kpis:{location_shares_30d, panic_alerts_30d, blocks_30d, unmatches_30d, reports_per_1k, median_report_response_hours, banned_30d, kyc_verified_pct}, daily:[{date, shares, panic, blocks}], panic_by_hour:[24], recent_panic:[{id, user, at, city, had_location, followed_up}] }`
  Hoje a Central de Segurança só abre o compartilhamento nativo (`navigator.share`). Para ter os números, o app precisa mandar um evento (`POST /api/v1/safety_events {kind:'share_location'|'panic', had_location}`) **sem** destinatário nem conteúdo.
- **`PATCH /admin/safety/panic/:id/follow_up`**

### 3.5 Mercado e parceiros (prioridade 3)

- **`GET /admin/market_report?city&days`** → `{ city, state, period_days, audience:{total, active_30d, female_pct, verified_pct}, age:{'18–24':27,...}, peak_hours:[{label, idx}], interests:[[nome, pct]], mimo_demand:[{name, icon, share}], top_mimos:[{name, icon}], min_group_size:50 }`
  **Regra de privacidade obrigatória no servidor:** não devolver nenhum recorte com menos de 50 pessoas (k-anonimato) e nunca usar conteúdo de mensagens.
- `GET /admin/word_cloud` → acrescentar `min_group_size`; filtrar nomes próprios, telefones, e-mails e qualquer palavra com menos de 50 autores distintos.

### 3.6 Operação (prioridade 3)

- **Comunicação (push):** `GET /admin/broadcasts`, `GET /admin/broadcasts/estimate?city&plan&gender&inactive_days` → `{reach}`, `POST /admin/broadcasts` `{ broadcast:{title, body, deeplink, scheduled_at|null, segment:{...}} }`. O app já tem `push_notifications.js` registrando tokens.
- **Perguntas do perfil:** `GET /admin/prompts` → `{ prompts:[{id, key, text, category, gold_only, active, answers_count, reply_rate}] }`, `POST /admin/prompts`, `PATCH /admin/prompts/:id`. Hoje as perguntas parecem fixas no código (`prompt_slots_controller`); passar a ler do banco.
- **Configurações do app:** `GET/PATCH /admin/app_settings` → `{ settings:{map_radius_m, free_likes_per_day, free_messages_per_day, max_photos, stories_enabled, stories_hours, mimos_enabled, wallet_enabled, city_search_enabled, voice_messages_enabled, maintenance_mode, min_ios_version, min_android_version, kyc_ai_auto_approve_threshold} }`
- **Equipe:** `GET /admin/team` → `{ team:[{id,name,email,role,last_seen_at,mfa}], roles:{owner,admin,moderator,finance,analyst} }`, `POST /admin/team` `{ member:{name,email,role} }`. Papéis: moderação não vê dinheiro; financeiro não modera; analista só vê agregados.

---

## 4. Segurança da Central (fazer junto)

1. **Prazo no token de admin** (ex.: 12 h) e logout automático. Hoje o token fica no navegador sem expirar.
2. **Verificação em 2 etapas** para quem aprova saque e mexe em taxas.
3. **Rate limit** no `POST /api/v1/login`.
4. **Auditoria imutável:** `admin_logs` só aceita insert.
5. Endpoints de saque e estorno com **idempotência** (chave por pedido) para não pagar duas vezes num clique duplo.

## 5. Ordem sugerida

| Semana | Entrega |
|---|---|
| 1 | Publicar o painel novo (já funciona com o que existe). Catálogo de mimos no banco + `GET/POST/PATCH` de mimos + settings. |
| 2 | Fila de saques com risco + approve/reject + ledger. `GET /admin/mimos/analytics` e transações. |
| 3 | `stats` com conexões reais, `revenue`, `cities`, `funnel`, `activity`, `users/:id`. |
| 4 | Stories, safety events, market_report (com k-anonimato), prompts, push, app_settings, equipe e papéis. |
