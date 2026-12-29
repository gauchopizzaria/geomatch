/* ═══════════ RECEITA: Receita · Mimos · Carteira · Planos ═══════════ */

/* Taxa dos mimos: a Central lê das configurações (GET /admin/mimos e /admin/revenue).
   Este padrão só aparece se a resposta não vier; é o mesmo do AppConfig (12% = 7,01% + 4,99%). */
const MIMO_FEE_DEFAULT = { total_pct: 12, platform_fee_pct: 7.01, gateway_fee_pct: 4.99 };
const feePct = n => pct(n, Number.isInteger(+n) ? 0 : 2);

/* ── Receita ── */
MODULES.revenue = {
  async render(v) {
    const [r, perf] = await Promise.all([get(`${ADMIN}/revenue`), get(`${ADMIN}/performance`)]);
    if (!r) { v.innerHTML = empty('Não foi possível carregar a receita.'); return; }
    const src = r.by_source_30d || {}; const tot = (src.subscriptions_cents || 0) + (src.mimo_fees_cents || 0) + (src.avulso_cents || 0);
    const mimoShare = tot ? src.mimo_fees_cents / tot * 100 : 0;
    const mf = r.mimo_fees || MIMO_FEE_DEFAULT;
    v.innerHTML = `${lede(`MRR de ${brlK(r.mrr_cents)} e ${pct(mimoShare, 0)} da receita já vem dos mimos.`, `Três motores: assinaturas (Plus e Gold), taxa sobre mimos e compras avulsas. Em cada mimo pago com Pix ou cartão, ${feePct(mf.platform_fee_pct)} ficam com a GeoMatch e ${feePct(mf.gateway_fee_pct)} com o Mercado Pago (${feePct(mf.total_pct)} no total); pago com saldo da carteira, os ${feePct(mf.total_pct)} ficam com a GeoMatch. A receita de mimos cresce sem depender de paywall.`)}
      <div class="grid g4">
        ${kpi({ label: 'MRR', value: brlK(r.mrr_cents), foot: delta(r.mrr_cents, r.mrr_prev_cents) + ' no mês', hero: true })}
        ${kpi({ label: 'ARR (MRR × 12)', value: brlK(r.arr_cents) })}
        ${kpi({ label: 'Receita · 30 dias', value: brlK(r.revenue_30d_cents), foot: delta(r.revenue_30d_cents, r.revenue_prev_30d_cents) })}
        ${kpi({ label: 'Pagantes', value: fmt(r.paying_users), foot: `${pct(r.conversion_pct)} da base` })}
      </div>
      <div class="grid g4 mt">
        ${kpi({ label: 'ARPPU', value: brl(r.arppu_cents), foot: 'Receita média por pagante/mês' })}
        ${kpi({ label: 'Churn mensal', value: pct(r.churn_pct), foot: r.churn_pct > 8 ? '<span style="color:var(--red)">Acima de 8%: atacar retenção</span>' : 'Dentro do esperado' })}
        ${kpi({ label: 'LTV estimado', value: brlK(r.ltv_cents), foot: 'ARPPU ÷ churn' })}
        ${kpi({ label: 'Receita total histórica', value: perf && perf.revenue ? 'R$ ' + fmt(Math.round(perf.revenue.total_brl)) : '—', foot: perf && perf.revenue ? fmt(perf.revenue.paid_payments) + ' pagamentos' : '' })}
      </div>
      <div class="grid g-2-1 mt">
        ${panel('Receita por mês e por origem', '<div class="fig lg"><canvas id="r-months"></canvas></div>', { sub: 'Últimos 12 meses' })}
        ${panel('De onde veio · 30 dias', '<div class="fig lg"><canvas id="r-src"></canvas></div>')}
      </div>
      <div class="grid g2 mt">
        ${panel('Por plano', table([{ label: 'Plano', render: p => `<b>${esc(p.name)}</b>` }, { label: 'Assinantes', num: true, render: p => fmt(p.subscribers) }, { label: 'MRR', num: true, render: p => brl(p.mrr_cents) }, { label: 'Churn', num: true, render: p => pct(p.churn_pct) }], r.by_plan || []), { flush: true })}
        ${panel('O que faz as pessoas assinarem', bars((r.upgrade_triggers || []).map(t => ({ t: t.label, v: t.pct, label: pct(t.pct, 0) }))), { sub: 'Tela do app em que a pessoa tocou em "Assinar" antes de pagar' })}
      </div>`;
    const m = r.months || [];
    barChart('r-months', m.map(x => x.month), [{ label: 'Assinaturas', data: m.map(x => x.subscriptions_cents), color: cssv('--ink-2') }, { label: 'Taxa de mimos', data: m.map(x => x.mimo_fees_cents), color: cssv('--gold') }, { label: 'Avulsos', data: m.map(x => x.avulso_cents), color: cssv('--sand') }], { money: true, stacked: true });
    donut('r-src', ['Assinaturas', 'Taxa de mimos', 'Avulsos'], [src.subscriptions_cents, src.mimo_fees_cents, src.avulso_cents], [cssv('--ink-2'), cssv('--gold'), cssv('--sand')]);
  }
};

/* ── Mimos ── */
const TIER_NAMES = { simples: 'Simples', especial: 'Especial', premium: 'Premium' };
const MX_STATUS = { delivered: ['Entregue', 'blue'], thanked: ['Agradecido', 'green'], pending_payment: ['Aguardando pagamento', 'amber'], refunded: ['Estornado', 'red'], claimed: ['Resgatado', 'green'], expired: ['Expirado', ''] };
const MX_METHOD = { wallet: 'Saldo', pix: 'Pix', card: 'Cartão' };
const parseMoney = s => { const d = String(s || '').replace(/[^\d,.-]/g, ''); const n = d.includes(',') ? d.replace(/\./g, '').replace(',', '.') : d; const f = parseFloat(n); return isNaN(f) ? 0 : Math.round(f * 100); };
const moneyIn = c => (c / 100).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

MODULES.mimos = {
  tab: 'catalog', cat: 'all', q: '', days: 30, txPage: 1, txStatus: '',
  async render(v) {
    v.innerHTML = `${lede('Mimos', 'O catálogo que aparece no app, os preços de cada nível, as regras de taxa e tudo que já foi enviado.', `<button id="mx-new" class="btn primary">${ic('plus')} Novo mimo</button>`)}
      <div class="tabs" id="mx-tabs">${[['catalog', 'Catálogo'], ['perf', 'Desempenho'], ['tx', 'Envios'], ['rules', 'Regras e taxas']].map(([k, l]) => `<button data-t="${k}" class="${this.tab === k ? 'on' : ''}">${l}</button>`).join('')}</div>
      <div id="mx-body">${skel(8)}</div>`;
    $('#mx-tabs').onclick = e => { const b = e.target.closest('button'); if (!b) return; this.tab = b.dataset.t; $$('#mx-tabs button').forEach(x => x.classList.toggle('on', x === b)); this.show(); };
    $('#mx-new').onclick = () => this.edit(null);
    await this.loadCatalog(); this.show();
  },
  async loadCatalog() { this.data = await get(`${ADMIN}/mimos/catalog`) || { categories: [], settings: {} }; this.data.categories.sort((a, b) => a.position - b.position); },
  fees() { return this.rate('platform_fee_pct') / 100 + this.rate('gateway_fee_pct') / 100; },
  // Taxa salva nas configurações (a mesma que faz a cobrança); sem resposta, o padrão do sistema
  rate(k) { const s = this.data.settings || {}; return s[k] ?? MIMO_FEE_DEFAULT[k]; },
  show() { const b = $('#mx-body'); if (!b) return; ({ catalog: () => this.catalog(b), perf: () => this.perf(b), tx: () => this.tx(b), rules: () => this.rules(b) })[this.tab](); },

  /* Catálogo */
  catalog(b) {
    const cats = this.data.categories; const all = cats.flatMap(c => c.items);
    const active = all.filter(i => i.active !== false);
    const prices = active.flatMap(i => i.tiers.map(t => t.price_cents));
    b.innerHTML = `
      <div class="grid g4">${kpi({ label: 'Mimos no catálogo', value: fmt(all.length), foot: `${fmt(active.length)} visíveis no app · ${fmt(cats.length)} categorias` })}${kpi({ label: 'Opções de preço', value: fmt(active.length * 3), foot: 'Simples · Especial · Premium' })}${kpi({ label: 'Faixa de preço', value: prices.length ? brl(Math.min(...prices)) : '—', foot: prices.length ? 'até ' + brl(Math.max(...prices)) : '' })}${kpi({ label: 'Quem recebe fica com', value: pct((1 - this.fees()) * 100, 0), foot: `GeoMatch ${feePct(this.rate('platform_fee_pct'))} · Mercado Pago ${feePct(this.rate('gateway_fee_pct'))}` })}</div>
      <section class="panel mt"><div class="toolbar">
        <input id="mx-q" class="input sm" style="width:220px" placeholder="Buscar mimo" value="${esc(this.q)}">
        <div class="chips" id="mx-chips"><button class="chip ${this.cat === 'all' ? 'on' : ''}" data-c="all">Todos<span class="c">${all.length}</span></button>${cats.map(c => `<button class="chip ${this.cat == c.id ? 'on' : ''}" data-c="${c.id}">${esc(c.icon)} ${esc(c.name)}<span class="c">${c.items.length}</span></button>`).join('')}</div>
        <span style="flex:1"></span><button id="mx-cat-new" class="btn sm">${ic('plus')} Categoria</button><button id="mx-bulk" class="btn sm">${ic('money')} Reajustar preços</button>
      </div><div class="panel-b" id="mx-list"></div></section>`;
    $('#mx-q').addEventListener('input', debounce(e => { this.q = $('#mx-q').value.trim().toLowerCase(); this.paintList(); }, 200));
    $('#mx-chips').onclick = e => { const c = e.target.closest('[data-c]'); if (!c) return; this.cat = c.dataset.c; $$('#mx-chips .chip').forEach(x => x.classList.toggle('on', x === c)); this.paintList(); };
    $('#mx-cat-new').onclick = () => this.editCat(null); $('#mx-bulk').onclick = () => this.bulk();
    this.paintList();
  },
  paintList() {
    const box = $('#mx-list'); const cats = this.data.categories.filter(c => this.cat === 'all' || c.id == this.cat);
    const html = cats.map((c, ci) => {
      const items = c.items.slice().sort((a, z) => a.position - z.position).filter(i => !this.q || i.name.toLowerCase().includes(this.q) || i.tiers.some(t => (t.label || '').toLowerCase().includes(this.q)));
      if (!items.length && this.q) return '';
      return `<div class="mt2" style="margin-top:${ci ? 26 : 0}px"><div class="row between" style="margin-bottom:10px"><div class="row" style="gap:10px"><span style="font-size:22px">${esc(c.icon)}</span><h3 style="font-size:17px">${esc(c.name)}</h3>${c.active === false ? pill('Oculta no app', 'red') : ''}<span class="small muted">${items.length} mimos · ${brlK(c.items.reduce((a, i) => a + (i.stats ? i.stats.gmv_30d_cents : 0), 0))} em 30 dias</span></div><div class="row"><button class="btn sm icon ghost" data-mv="${c.id}" data-dir="-1" title="Subir categoria" aria-label="Subir categoria">${ic('up')}</button><button class="btn sm icon ghost" data-mv="${c.id}" data-dir="1" title="Descer categoria" aria-label="Descer categoria">${ic('down')}</button><button class="btn sm" data-ecat="${c.id}">${ic('edit')} Editar</button><button class="btn sm" data-addin="${c.id}">${ic('plus')} Mimo</button></div></div>
        <div class="mimo-grid">${items.map(i => this.card(i)).join('') || `<div class="empty">Nenhum mimo nesta categoria.</div>`}</div></div>`;
    }).join('');
    box.innerHTML = html || empty('Nenhum mimo encontrado', 'Tente outro termo de busca.');
    box.onclick = e => {
      const t = e.target;
      if (t.closest('.switch')) return;
      const mv = t.closest('[data-mv]'); if (mv) return this.moveCat(+mv.dataset.mv, +mv.dataset.dir);
      const ec = t.closest('[data-ecat]'); if (ec) return this.editCat(this.data.categories.find(c => c.id == ec.dataset.ecat));
      const ai = t.closest('[data-addin]'); if (ai) return this.edit(null, +ai.dataset.addin);
      const card = t.closest('.mimo[data-id]'); if (card) this.edit(this.findItem(+card.dataset.id));
    };
    box.onchange = async e => { const s = e.target.closest('input[data-toggle]'); if (!s) return; const it = this.findItem(+s.dataset.toggle); const r = await send(`${ADMIN}/mimos/items/${it.id}`, 'PATCH', { item: { active: s.checked } }, s.checked ? `${it.name} voltou para o app` : `${it.name} saiu do app`); if (r) { it.active = s.checked; s.closest('.mimo').classList.toggle('off', !s.checked); } else s.checked = !s.checked; };
  },
  card(i) { const st = i.stats || {}; return `<article class="mimo${i.active === false ? ' off' : ''}" data-id="${i.id}" tabindex="0"><div class="mimo-top"><span class="mimo-ico">${i.photo_url ? `<img src="${esc(i.photo_url)}" alt="" style="width:100%;height:100%;object-fit:cover;border-radius:inherit">` : esc(i.icon || '🎁')}</span><div style="flex:1"><b>${esc(i.name)}${i.featured ? ' <span class="pill gold" style="font-size:10px;padding:0 6px;vertical-align:1px">Em alta</span>' : ''}</b><small>${fmt(st.sent_30d || 0)} enviados · ${brlK(st.gmv_30d_cents || 0)} em 30 dias</small></div>${sw('t' + i.id, i.active !== false, `data-toggle="${i.id}" aria-label="Mostrar ${esc(i.name)} no app"`)}</div>${i.reward_kind === 'voucher' ? `<div class="tiers"><div class="tier"><small>Voucher · ${esc(i.partner_name || 'parceiro')}${i.on_sale ? '' : ' · fora do app'}</small><b>${brl(i.price_cents)}</b></div></div>` : `<div class="tiers">${i.tiers.map(t => `<div class="tier"><small title="${esc(t.label)}">${esc(t.label || TIER_NAMES[t.key])}</small><b>${brl(t.price_cents)}</b></div>`).join('')}</div>`}</article>`; },
  findItem(id) { for (const c of this.data.categories) { const i = c.items.find(x => x.id === id); if (i) return Object.assign(i, { category_id: c.id }); } return null; },
  async moveCat(id, dir) { const cs = this.data.categories; const i = cs.findIndex(c => c.id === id); const j = i + dir; if (j < 0 || j >= cs.length) return; [cs[i], cs[j]] = [cs[j], cs[i]]; cs.forEach((c, k) => c.position = k + 1); this.paintList(); await send(`${ADMIN}/mimos/reorder`, 'PATCH', { categories: cs.map(c => c.id) }, 'Ordem das categorias salva'); },

  async edit(item, catId) {
    const isNew = !item; const cats = this.data.categories;
    // Item 16: parceiros para o voucher (sem a tabela no banco, só "saldo")
    const vd = await get(`${ADMIN}/vouchers`); const partners = (vd && vd.partners) || [];
    const it = item ? JSON.parse(JSON.stringify(item)) : { name: '', icon: '🎁', description: '', active: true, featured: false, category_id: catId || (this.cat !== 'all' ? +this.cat : cats[0] && cats[0].id), tiers: ['simples', 'especial', 'premium'].map(k => ({ key: k, name: TIER_NAMES[k], label: '', price_cents: 0 })), reward_kind: 'balance' };
    if (!(it.tiers || []).length) it.tiers = ['simples', 'especial', 'premium'].map(k => ({ key: k, name: TIER_NAMES[k], label: '', price_cents: 0 }));
    const fee = this.fees();
    const d = drawer(isNew ? 'Novo mimo' : 'Editar mimo', `<div class="grid g-1-2" style="grid-template-columns:minmax(0,1.2fr) 300px;gap:24px;align-items:start" id="mx-ed">
      <form id="mx-form" class="stack" style="gap:0">
        <div class="form-grid">
          <label class="field"><span>Nome</span><input class="input" name="name" value="${esc(it.name)}" maxlength="40" required></label>
          <label class="field"><span>Ícone (emoji)</span><input class="input" name="icon" value="${esc(it.icon)}" maxlength="4" style="font-size:20px"></label>
          <label class="field full"><span>Categoria</span><select class="input" name="category_id">${cats.map(c => `<option value="${c.id}" ${c.id == it.category_id ? 'selected' : ''}>${esc(c.icon)} ${esc(c.name)}</option>`).join('')}</select></label>
          <label class="field full"><span>Descrição curta (opcional)</span><input class="input" name="description" value="${esc(it.description || '')}" maxlength="80" placeholder="Aparece em “Como funcionam os Mimos?”"></label>
          <label class="field full"><span>Foto (opcional)</span><input class="input" type="file" accept="image/*" id="mx-photo"><div class="hint">${it.photo_url ? 'Já tem foto. Envie outra para trocar.' : 'Aparece no catálogo, na confirmação e na conversa. Sem foto, vale o emoji.'}</div></label>
          ${it.photo_url ? `<label class="check field full"><span>Tirar a foto<small>Volta a mostrar o emoji</small></span>${sw('mx-photo-off', false)}</label>` : ''}
          <label class="field full"><span>O que a pessoa recebe</span><select class="input" name="reward_kind" id="mx-kind"><option value="balance" ${it.reward_kind !== 'voucher' ? 'selected' : ''}>Saldo na carteira</option>${vd ? `<option value="voucher" ${it.reward_kind === 'voucher' ? 'selected' : ''}>Voucher do parceiro (retira na loja)</option>` : ''}</select></label>
        </div>
        <div id="mx-voucher" ${it.reward_kind === 'voucher' ? '' : 'hidden'}>
          <div class="sec-title">Voucher do parceiro</div>
          <div class="form-grid">
            <label class="field full"><span>Parceiro</span><select class="input" name="partner_id">${partners.length ? partners.map(pa => `<option value="${pa.id}" ${pa.id === it.partner_id ? 'selected' : ''}>${esc(pa.name)}${pa.status !== 'active' ? ' (pausado)' : ''}</option>`).join('') : '<option value="">Cadastre um parceiro em Parceiros e vouchers</option>'}</select></label>
            <label class="field"><span>Preço (R$)</span><input class="input num" name="v_price" value="${moneyIn(it.price_cents || 0)}" inputmode="decimal"></label>
            <label class="field"><span>Parceiro recebe (R$)</span><input class="input num" name="v_payout" value="${moneyIn(it.partner_payout_cents || 0)}" inputmode="decimal"></label>
            <label class="field"><span>Validade (dias)</span><input class="input num" type="number" min="1" max="365" name="v_days" value="${it.voucher_valid_days || 30}"></label>
            <label class="field"><span>Quantidade máxima</span><input class="input num" type="number" min="1" name="v_max" value="${it.max_quantity || ''}" placeholder="sem limite"></label>
            <label class="field full"><span>Como retirar</span><input class="input" name="v_how" maxlength="300" value="${esc(it.redeem_instructions || '')}" placeholder="Ex.: Mostre o QR Code no caixa, de seg. a sáb., 9h às 18h."></label>
            <label class="field"><span>Se vencer sem uso</span><select class="input" name="v_expiry"><option value="balance" ${it.expiry_action !== 'refund' ? 'selected' : ''}>Vira saldo para quem recebeu</option><option value="refund" ${it.expiry_action === 'refund' ? 'selected' : ''}>Volta para quem enviou</option></select></label>
            <label class="field"><span>Códigos</span><select class="input" name="v_codes"><option value="geomatch" ${it.codes_source !== 'partner_list' ? 'selected' : ''}>QR Code da GeoMatch</option><option value="partner_list" ${it.codes_source === 'partner_list' ? 'selected' : ''}>Lista de códigos da loja</option></select></label>
          </div>
          <div class="hint mt">Depois do pagamento, quem recebe ganha um QR Code (não entra saldo na carteira). A loja lê na página /loja e confirma a entrega. Avisamos 7 dias antes de vencer.</div>
        </div>
        <div id="mx-tiers" ${it.reward_kind === 'voucher' ? 'hidden' : ''}>
        <div class="sec-title">Níveis e preços</div>
        <div class="stack" style="gap:10px">${it.tiers.map((t, k) => `<div class="panel" style="padding:12px 14px;box-shadow:none"><div class="row between" style="margin-bottom:8px"><b>${TIER_NAMES[t.key] || t.name}</b><span class="small muted" data-recv="${k}"></span></div><div class="form-grid"><label class="field" style="margin:0"><span>O que é</span><input class="input sm" name="label${k}" value="${esc(t.label || '')}" placeholder="${k === 0 ? 'ex.: coco gelado' : k === 1 ? 'ex.: coco grande' : 'ex.: garrafa 1L'}" maxlength="40"></label><label class="field" style="margin:0"><span>Preço (R$)</span><input class="input sm num" name="price${k}" value="${moneyIn(t.price_cents)}" inputmode="decimal"></label></div></div>`).join('')}</div>
        </div>
        <div class="sec-title">Exibição</div>
        <div class="stack" style="gap:8px">
          <label class="check"><span>Visível no app<small>Desligado, o mimo some da tela de envio mas o histórico fica.</small></span>${sw('mx-active', it.active !== false)}</label>
          <label class="check"><span>Selo "Em alta"<small>Destaca o mimo no topo da categoria.</small></span>${sw('mx-featured', !!it.featured)}</label>
        </div>
        <div id="mx-warn" class="mt"></div>
      </form>
      <div style="position:sticky;top:0"><div class="small muted" style="text-align:center;margin-bottom:8px">Prévia no app</div><div id="mx-phone"></div></div>
    </div>`, `${isNew ? '' : `<button class="btn danger" id="mx-del" style="margin-right:auto">${ic('trash')} Excluir</button>`}<button class="btn" data-close>Cancelar</button><button class="btn primary" id="mx-save">${isNew ? 'Criar mimo' : 'Salvar alterações'}</button>`);
    const f = $('#mx-form');
    const read = () => { const fd = new FormData(f); const base = { name: fd.get('name').trim(), icon: fd.get('icon').trim() || '🎁', category_id: +fd.get('category_id'), description: fd.get('description').trim(), active: $('#mx-active').checked, featured: $('#mx-featured').checked };
      if (fd.get('reward_kind') === 'voucher') return Object.assign(base, { reward_kind: 'voucher', partner_id: +fd.get('partner_id') || null, price_cents: parseMoney(fd.get('v_price')), partner_payout_cents: parseMoney(fd.get('v_payout')), voucher_valid_days: +fd.get('v_days') || null, max_quantity: +fd.get('v_max') || null, redeem_instructions: fd.get('v_how').trim(), expiry_action: fd.get('v_expiry'), codes_source: fd.get('v_codes'), tiers: [] });
      return Object.assign(base, vd ? { reward_kind: 'balance' } : {}, { tiers: it.tiers.map((t, k) => ({ key: t.key, name: TIER_NAMES[t.key] || t.name, label: fd.get('label' + k).trim(), price_cents: parseMoney(fd.get('price' + k)) })) }); };
    const paint = () => {
      const x = read(); const c = cats.find(z => z.id === x.category_id) || {};
      const isV = x.reward_kind === 'voucher'; $('#mx-voucher').hidden = !isV; $('#mx-tiers').hidden = isV;
      if (isV) {
        const w = []; if (!x.name) w.push('Dê um nome ao mimo.'); if (!x.partner_id) w.push('Escolha o parceiro.'); if (!(x.price_cents > 0)) w.push('Informe o preço.'); if (!(x.partner_payout_cents >= 0) || x.partner_payout_cents > x.price_cents) w.push('O parceiro recebe entre zero e o preço.'); if (!x.redeem_instructions) w.push('Escreva como retirar.');
        $('#mx-warn').innerHTML = w.length ? `<div class="callout warn">${ic('alert')}<div>${w.map(esc).join('<br>')}</div></div>` : `<div class="small muted">A GeoMatch fica com ${brl(Math.max(0, (x.price_cents || 0) - (x.partner_payout_cents || 0)))} por voucher (antes das taxas do Pix/cartão).</div>`;
        $('#mx-save').disabled = w.length > 0; $('#mx-phone').innerHTML = ''; return;
      }
      x.tiers.forEach((t, k) => { $(`[data-recv="${k}"]`).textContent = t.price_cents ? `quem recebe fica com ${brl(Math.round(t.price_cents * (1 - fee)))}` : ''; });
      const w = []; const p = x.tiers.map(t => t.price_cents);
      if (!x.name) w.push('Dê um nome ao mimo.'); if (p.some(v => v <= 0)) w.push('Todos os níveis precisam de preço.'); if (!(p[0] < p[1] && p[1] < p[2])) w.push('Os preços devem subir: Simples < Especial < Premium.'); if (x.tiers.some(t => !t.label)) w.push('Descreva o que é cada nível.');
      $('#mx-warn').innerHTML = w.length ? `<div class="callout warn">${ic('alert')}<div>${w.map(esc).join('<br>')}</div></div>` : '';
      $('#mx-save').disabled = w.length > 0;
      const sel = 1;
      $('#mx-phone').innerHTML = `<div class="phone"><div class="phone-screen"><div class="ph-top"><b>Mandar um mimo</b></div><div class="ph-cats">${cats.slice(0, 4).map(z => `<span class="${z.id === x.category_id ? 'on' : ''}">${esc(z.icon)} ${esc(z.name)}</span>`).join('')}</div><div class="ph-grid"><div class="ph-card"><span class="e">${esc(x.icon)}</span><b>${esc(x.name || 'Seu mimo')}</b>${x.featured ? '<span style="font-size:10px;color:#8A6A3A;font-weight:700">EM ALTA</span>' : ''}</div><div class="ph-card" style="opacity:.45"><span class="e">${esc((c.items || []).find(i => i.id !== it.id) ? (c.items.find(i => i.id !== it.id).icon) : '🎁')}</span><b>${esc((c.items || []).find(i => i.id !== it.id) ? c.items.find(i => i.id !== it.id).name : 'Outro mimo')}</b></div></div>
        <div class="ph-sheet"><div class="hd"><span class="mimo-ico" style="width:38px;height:38px;font-size:20px">${esc(x.icon)}</span><b style="font-family:var(--f-head)">${esc(x.name || 'Seu mimo')}</b></div>${x.tiers.map((t, k) => `<div class="ph-tier ${k === sel ? 'on' : ''}"><span class="nm">${esc(t.name)}</span><span class="lb">${esc(t.label || '—')}</span><b>${brl(t.price_cents)}</b></div>`).join('')}<div class="ph-cta">Enviar ${esc(x.tiers[sel].label || '')} · ${brl(x.tiers[sel].price_cents)}</div><div class="ph-note">Pagamento com saldo, Pix ou cartão</div></div></div></div>`;
    };
    f.addEventListener('input', paint); f.addEventListener('change', paint); paint();
    $('#mx-save').onclick = async () => {
      const x = read(); const off = $('#mx-photo-off'); if (off && off.checked) x.remove_photo = true;
      const r = isNew ? await send(`${ADMIN}/mimos/items`, 'POST', { item: x }, 'Mimo criado') : await send(`${ADMIN}/mimos/items/${it.id}`, 'PATCH', { item: x }, 'Mimo atualizado');
      // Foto (item 16): vai depois, num envio próprio com o arquivo
      const file = $('#mx-photo') && $('#mx-photo').files[0];
      if (r && file) { const id = (r.item && r.item.id) || it.id; const fd = new FormData(); fd.append('item[photo]', file); const up = await api(`${ADMIN}/mimos/items/${id}`, { method: 'PATCH', form: fd }); if (!up.ok) toast((up.data && up.data.error) || 'O mimo foi salvo, mas a foto não subiu.', 'warn'); }
      if (r) { closeLayers(); await this.loadCatalog(); this.show(); }
    };
    const del = $('#mx-del'); if (del) del.onclick = async () => {
      const sold = item.stats && item.stats.sent_30d;
      const ok = await confirmBox({ title: `Excluir "${item.name}"?`, text: sold ? `Ele teve ${fmt(sold)} envios nos últimos 30 dias. Recomendado: só desligar a visibilidade, para manter o histórico. Excluir remove do catálogo.` : 'O mimo sai do catálogo. Envios antigos continuam no histórico.', okLabel: 'Excluir', danger: true });
      if (!ok) return; const r = await send(`${ADMIN}/mimos/items/${item.id}`, 'DELETE', null, 'Mimo excluído'); if (r) { closeLayers(); await this.loadCatalog(); this.show(); }
    };
  },
  editCat(c) {
    const isNew = !c; const m = modal(`<div class="modal-b"><h3>${isNew ? 'Nova categoria' : 'Editar categoria'}</h3><div class="form-grid" style="margin-top:14px"><label class="field"><span>Ícone</span><input id="ct-icon" class="input" value="${esc(c ? c.icon : '🎁')}" maxlength="4" style="font-size:20px"></label><label class="field"><span>Nome</span><input id="ct-name" class="input" value="${esc(c ? c.name : '')}" maxlength="30"></label></div><label class="check">Visível no app ${sw('ct-active', !c || c.active !== false)}</label></div><div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="ct-save">Salvar</button></div>`);
    $('#ct-save').onclick = async () => { const body = { category: { icon: $('#ct-icon').value.trim() || '🎁', name: $('#ct-name').value.trim(), active: $('#ct-active').checked } }; if (!body.category.name) return toast('Dê um nome à categoria.', 'warn'); const r = isNew ? await send(`${ADMIN}/mimos/categories`, 'POST', body, 'Categoria criada') : await send(`${ADMIN}/mimos/categories/${c.id}`, 'PATCH', body, 'Categoria atualizada'); if (r) { closeLayers(); await this.loadCatalog(); this.show(); } };
  },
  bulk() {
    const cats = this.data.categories; const sample = () => { const cid = $('#bk-cat').value; const p = +$('#bk-pct').value || 0; const r90 = $('#bk-90').checked; const its = cats.filter(c => !cid || c.id == cid).flatMap(c => c.items).filter(i => (i.tiers || []).length === 3).slice(0, 4); return its.map(i => { const t = i.tiers[1]; let nv = Math.round(t.price_cents * (1 + p / 100)); if (r90) nv = Math.max(90, Math.round(nv / 100) * 100 - 10); return `<div class="row between small" style="padding:6px 0;border-top:1px solid var(--line-2)"><span>${esc(i.icon)} ${esc(i.name)} · Especial</span><span class="num">${brl(t.price_cents)} → <b>${brl(nv)}</b></span></div>`; }).join(''); };
    modal(`<div class="modal-b"><h3>Reajustar preços</h3><p class="muted" style="margin:0 0 14px">Aplica a porcentagem a todos os níveis dos mimos escolhidos. Use para inflação, promoção ou teste de preço.</p><div class="form-grid"><label class="field"><span>Categoria</span><select id="bk-cat" class="input"><option value="">Todas</option>${cats.map(c => `<option value="${c.id}">${esc(c.icon)} ${esc(c.name)}</option>`).join('')}</select></label><label class="field"><span>Variação (%)</span><input id="bk-pct" class="input num" type="number" value="5" step="1" min="-50" max="100"></label></div><label class="check">Arredondar para final ,90 ${sw('bk-90', true)}</label><div class="sec-title">Prévia</div><div id="bk-prev"></div></div><div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="bk-go">Aplicar reajuste</button></div>`);
    const upd = () => $('#bk-prev').innerHTML = sample(); ['bk-cat', 'bk-pct', 'bk-90'].forEach(i => $('#' + i).addEventListener('input', upd)); upd();
    $('#bk-go').onclick = async () => { const p = +$('#bk-pct').value, cid = $('#bk-cat').value || null, r90 = $('#bk-90').checked; if (!p) return toast('Informe uma variação diferente de zero.', 'warn'); const ok = await confirmBox({ title: `Reajustar ${p > 0 ? '+' : ''}${p}%?`, text: 'Os novos preços aparecem no app imediatamente.', okLabel: 'Reajustar' }); if (!ok) return; const r = await send(`${ADMIN}/mimos/bulk_price`, 'POST', { category_id: cid, percent: p, round_90: r90 }, 'Preços reajustados'); if (r) { await this.loadCatalog(); this.show(); } };
  },

  /* Desempenho */
  async perf(b) {
    b.innerHTML = `<div class="row between" style="margin-bottom:14px"><span class="muted small">Tudo que foi enviado, com pagamento confirmado.</span>${seg('mx-days', [[7, '7 dias'], [30, '30 dias'], [90, '90 dias']], this.days)}</div><div id="mx-perf">${skel(8)}</div>`;
    bindSeg('mx-days', d => { this.days = +d; this.perf(b); });
    const a = await get(`${ADMIN}/mimos/analytics?days=${this.days}`); const box = $('#mx-perf'); if (!a) { box.innerHTML = empty('Sem dados de desempenho.'); return; }
    const k = a.kpis; const topCat = a.by_category[0]; const totCat = a.by_category.reduce((s, c) => s + c.gmv_cents, 0);
    box.innerHTML = `
      <div class="grid g4">${kpi({ label: 'Volume enviado (GMV)', value: brlK(k.gmv_cents), foot: delta(k.gmv_cents, k.gmv_prev_cents) + ' vs. período anterior', hero: true })}${kpi({ label: 'Mimos enviados', value: fmt(k.count), foot: delta(k.count, k.count_prev) })}${kpi({ label: 'Ticket médio', value: brl(k.avg_ticket_cents) })}${kpi({ label: `Receita GeoMatch (${feePct(this.rate('platform_fee_pct'))})`, value: brlK(k.platform_revenue_cents), foot: `Pix e cartão. Com saldo da carteira: ${feePct(this.rate('platform_fee_pct') + this.rate('gateway_fee_pct'))}` })}</div>
      <div class="grid g4 mt">${kpi({ label: 'Taxa de agradecimento', value: pct(k.thanks_rate), foot: 'Quem recebe e responde' })}${kpi({ label: 'Mandam de novo', value: pct(k.repeat_senders_pct), foot: 'Enviaram 2+ mimos' })}${kpi({ label: 'Mimos por celular', value: fmt(k.phone_gifts), foot: `${pct(k.phone_gift_signup_rate)} viraram cadastro` })}${kpi({ label: 'Estornos', value: pct(k.refund_rate), foot: `Personalizados: ${pct(k.custom_share)}` })}</div>
      <div class="callout ok mt">${ic('bolt')}<div><b>${esc(topCat.icon)} ${esc(topCat.name)} responde por ${pct(topCat.gmv_cents / totCat * 100, 0)} do volume.</b> Esse é o argumento comercial para parceiros dessa categoria: demanda real, com pagamento confirmado, sem ler conversa de ninguém. ${k.phone_gift_signup_rate > 30 ? `E ${pct(k.phone_gift_signup_rate, 0)} de quem recebe mimo por celular cria conta: mimo é canal de aquisição.` : ''}</div></div>
      ${panel('Volume por dia', '<div class="fig lg"><canvas id="mx-daily"></canvas></div>', { cls: 'mt' })}
      <div class="grid g2 mt">
        ${panel('Por categoria', bars(a.by_category.map(c => ({ t: c.icon + ' ' + c.name, v: c.gmv_cents })), { money: true }))}
        ${panel('Top 10 mimos', table([{ label: 'Mimo', render: i => `${esc(i.icon)} <b>${esc(i.name)}</b> <span class="small muted">${esc(i.category)}</span>` }, { label: 'Envios', num: true, render: i => fmt(i.count) }, { label: 'Volume', num: true, render: i => brlK(i.gmv_cents) }], a.top_items), { flush: true })}
      </div>
      <div class="grid g3 mt">
        ${panel('Nível escolhido', '<div class="fig sm"><canvas id="mx-tier"></canvas></div>')}
        ${panel('Forma de pagamento', '<div class="fig sm"><canvas id="mx-method"></canvas></div>')}
        ${panel('Quem manda para quem', bars(a.flows.map(f => ({ t: (GENDER[f.from] || f.from) + ' → ' + (GENDER[f.to] || f.to), v: f.pct, label: pct(f.pct, 0) })), { max: 100 }))}
      </div>
      <div class="grid g2 mt">
        ${panel('Horário dos envios', '<div class="fig"><canvas id="mx-hour"></canvas></div>', { sub: 'Horário de Brasília' })}
        ${panel('Cidades que mais mandam', table([{ label: 'Cidade', render: c => `<b>${esc(c.city)}</b> <span class="muted">${esc(c.state)}</span>` }, { label: 'Categoria líder', render: c => esc(c.top_category) }, { label: 'Volume 30d', num: true, render: c => brlK(c.gmv_cents) }], a.by_city || []), { flush: true })}
      </div>`;
    lineChart('mx-daily', a.daily.map(x => shortDate(x.date)), [{ label: 'Volume', data: a.daily.map(x => x.gmv_cents) }], true);
    donut('mx-tier', ['Simples', 'Especial', 'Premium'], [a.by_tier.simples, a.by_tier.especial, a.by_tier.premium], [cssv('--sand'), cssv('--gold'), cssv('--ink-2')]);
    donut('mx-method', ['Saldo', 'Pix', 'Cartão'], [a.by_method.wallet, a.by_method.pix, a.by_method.card], [cssv('--gold'), cssv('--green'), cssv('--blue')]);
    barChart('mx-hour', a.by_hour.map((_, h) => h + 'h'), [{ label: 'Envios', data: a.by_hour }]);
  },

  /* Envios */
  async tx(b) {
    b.innerHTML = `<section class="panel"><div class="toolbar"><input id="tx-q" class="input sm search" placeholder="Buscar por quem enviou, quem recebeu ou mimo"><select id="tx-st" class="input sm"><option value="">Todos os status</option>${Object.entries(MX_STATUS).map(([k, [l]]) => `<option value="${k}" ${this.txStatus === k ? 'selected' : ''}>${l}</option>`).join('')}</select></div><div id="tx-tbl">${skel(8)}</div></section>`;
    const load = async (p = 1) => {
      this.txPage = p; const d = await get(`${ADMIN}/mimos/transactions?page=${p}&${qs({ status: this.txStatus, q: $('#tx-q').value.trim() })}`); const box = $('#tx-tbl'); if (!d) { box.innerHTML = empty('Sem envios.'); return; }
      const rows = d.transactions || [];
      box.innerHTML = table([
        { label: 'Quando', render: t => `<span class="small">${fdt(t.created_at)}</span>` },
        { label: 'Mimo', render: t => `${esc(t.item.icon)} <b>${esc(t.item.name)}</b><div class="small muted">${esc(t.label || '')}${t.tier ? ' · ' + TIER_NAMES[t.tier] : ''}</div>` },
        { label: 'De', render: t => esc(t.sender.name) },
        { label: 'Para', render: t => t.receiver ? esc(t.receiver.name) : `<span class="muted">${esc(t.receiver_phone)}</span> ${pill('celular', 'blue')}` },
        { label: 'Pagamento', render: t => esc(MX_METHOD[t.method] || t.method) },
        { label: 'Valor', num: true, render: t => brl(t.amount_cents) },
        { label: 'Status', render: t => { const [l, tone] = MX_STATUS[t.status] || [t.status, '']; return pill(l, tone); } }
      ], rows, { onRow: true, emptyText: 'Nenhum envio com esses filtros.', stack: true }) + pager(d.pagination);
      bindRows(box, rows, t => this.txDetail(t, () => load(this.txPage)));
    };
    $('#tx-q').addEventListener('input', debounce(() => load(1))); $('#tx-st').onchange = e => { this.txStatus = e.target.value; load(1); };
    bindPager($('#tx-tbl'), load); load(this.txPage);
  },
  txDetail(t, reload) {
    const fee = this.fees(); const s = this.data.settings || {};
    const [l, tone] = MX_STATUS[t.status] || [t.status, ''];
    drawer(`${esc(t.item.icon)} ${esc(t.item.name)}`, `<div class="row" style="margin-bottom:14px">${pill(l, tone)} <span class="muted small">#${t.id} · ${fdt(t.created_at)}</span></div>
      <div class="grid g2">${kpi({ label: 'Valor pago', value: brl(t.amount_cents) })}${kpi({ label: 'Quem recebe fica com', value: brl(t.receiver_value_cents ?? Math.round(t.amount_cents * (1 - fee))) })}</div>
      <div class="panel mt" style="padding:16px">${[['Mimo', `${esc(t.label || '')}${t.tier ? ' (' + TIER_NAMES[t.tier] + ')' : ''}`], ['Enviado por', esc(t.sender.name) + ' · ' + esc(t.sender.email || '')], ['Recebido por', t.receiver ? esc(t.receiver.name) + ' · ' + esc(t.receiver.email || '') : esc(t.receiver_phone) + ' (convite por celular)'], ['Pagamento', esc(MX_METHOD[t.method] || t.method)], ['Taxa GeoMatch', brl(t.platform_fee_cents ?? Math.round(t.amount_cents * this.rate('platform_fee_pct') / 100))], ['Taxa Mercado Pago', brl(t.mp_fee_cents ?? Math.round(t.amount_cents * this.rate('gateway_fee_pct') / 100))], ['Cidade', esc(t.city || '—')]].map(([a, b]) => `<div class="row between" style="padding:7px 0;border-top:1px solid var(--line-2)"><span class="muted">${a}</span><span style="text-align:right">${b}</span></div>`).join('')}</div>`,
      t.status !== 'refunded' && t.status !== 'pending_payment' ? `<button class="btn danger" id="tx-refund">Estornar para quem enviou</button>` : '');
    const rf = $('#tx-refund'); if (rf) rf.onclick = async () => { const reason = await confirmBox({ title: 'Estornar este mimo?', text: 'Pago com Pix ou cartão: o Mercado Pago devolve para quem enviou. Pago com saldo: volta para o saldo da carteira. O valor sai do saldo de quem recebeu; se já foi sacado, a diferença vira pendência na conciliação.', okLabel: 'Estornar', danger: true, input: { label: 'Motivo', options: ['Pedido de quem enviou', 'Fraude ou golpe', 'Conta de quem recebeu banida', 'Erro de cobrança', 'Outro'] } }); if (!reason) return; const r = await send(`${ADMIN}/mimos/transactions/${t.id}/refund`, 'POST', { reason }, 'Mimo estornado'); if (r) { closeLayers(); reload(); } };
  },

  /* Regras */
  rules(b) {
    const s = Object.assign({}, this.data.settings);
    const ex = () => { const v = 5000; const pf = +$('#rs-pf').value || 0, gw = +$('#rs-gw').value || 0; return `Num mimo de <b>${brl(v)}</b>: GeoMatch fica com <b>${brl(v * pf / 100)}</b>, Mercado Pago com <b>${brl(v * gw / 100)}</b> e quem recebe com <b>${brl(v * (1 - (pf + gw) / 100))}</b>.`; };
    b.innerHTML = `<div class="grid g2">
      ${panel('Taxas', `<div class="form-grid"><label class="field"><span>Taxa GeoMatch (%)</span><input id="rs-pf" class="input num" type="number" step="0.5" min="0" max="30" value="${this.rate('platform_fee_pct')}"></label><label class="field"><span>Taxa Mercado Pago (%)</span><input id="rs-gw" class="input num" type="number" step="0.01" min="0" max="15" value="${this.rate('gateway_fee_pct')}"><div class="hint">Repasse do custo do gateway.</div></label></div><div class="callout" id="rs-ex">${ic('info')}<div>${ex()}</div></div>`)}
      ${panel('Mimo personalizado', `<label class="check" style="margin-bottom:12px"><span>Permitir mimo personalizado<small>A pessoa escreve o que é e escolhe o valor.</small></span>${sw('rs-custom', s.custom_enabled)}</label><div class="form-grid"><label class="field"><span>Valor mínimo (R$)</span><input id="rs-cmin" class="input num" value="${moneyIn(s.custom_min_cents || 0)}" inputmode="decimal"></label><label class="field"><span>Valor máximo (R$)</span><input id="rs-cmax" class="input num" value="${moneyIn(s.custom_max_cents || 0)}" inputmode="decimal"></label></div>`)}
      ${panel('Mimo por celular (quem ainda não tem conta)', `<label class="check" style="margin-bottom:12px"><span>Permitir enviar para um número de celular<small>Quem recebe ganha um convite para criar conta e resgatar.</small></span>${sw('rs-phone', s.phone_gift_enabled)}</label><label class="field"><span>Prazo para resgatar (dias)</span><input id="rs-claim" class="input num" type="number" min="1" max="180" value="${s.gift_claim_days ?? 30}"><div class="hint">O resgate e a devolução dos convites ainda não existem no app: enquanto isso, o envio para celular fica desligado mesmo com esta chave ligada.</div></label>`)}
      ${panel('Carteira e proteção contra fraude', `<div class="form-grid"><label class="field"><span>Saque mínimo (R$)</span><input id="rs-wmin" class="input num" value="${moneyIn(s.min_withdrawal_cents || 0)}" inputmode="decimal"></label><label class="field"><span>Depósito mínimo (R$)</span><input id="rs-dmin" class="input num" value="${moneyIn(s.min_deposit_cents || 0)}" inputmode="decimal"></label><label class="field full"><span>Limite de envio por pessoa por dia (R$)</span><input id="rs-limit" class="input num" value="${moneyIn(s.daily_send_limit_cents || 0)}" inputmode="decimal"><div class="hint">Trava contra cartão roubado e lavagem.</div></label></div><label class="check"><span>Exigir verificação de identidade para sacar<small>Recomendado. Sem isso, o Pix pode sair para conta de terceiro.</small></span>${sw('rs-kyc', s.kyc_required_to_withdraw)}</label><label class="check mt" style="margin-top:8px"><span>Botão "Agradecer" para quem recebe</span>${sw('rs-thanks', s.thanks_enabled !== false)}</label>`)}
    </div><div class="row mt" style="justify-content:flex-end"><button id="rs-save" class="btn primary">Salvar regras</button></div>`;
    ['rs-pf', 'rs-gw'].forEach(i => $('#' + i).addEventListener('input', () => $('#rs-ex div').innerHTML = ex()));
    $('#rs-save').onclick = async () => {
      const body = { platform_fee_pct: +$('#rs-pf').value, gateway_fee_pct: +$('#rs-gw').value, custom_enabled: $('#rs-custom').checked, custom_min_cents: parseMoney($('#rs-cmin').value), custom_max_cents: parseMoney($('#rs-cmax').value), phone_gift_enabled: $('#rs-phone').checked, gift_claim_days: +$('#rs-claim').value, min_withdrawal_cents: parseMoney($('#rs-wmin').value), min_deposit_cents: parseMoney($('#rs-dmin').value), daily_send_limit_cents: parseMoney($('#rs-limit').value), kyc_required_to_withdraw: $('#rs-kyc').checked, thanks_enabled: $('#rs-thanks').checked };
      if (body.custom_min_cents >= body.custom_max_cents) return toast('O mínimo do mimo personalizado precisa ser menor que o máximo.', 'warn');
      if (body.platform_fee_pct !== this.rate('platform_fee_pct')) { const ok = await confirmBox({ title: 'Mudar a taxa da plataforma?', text: `De ${feePct(this.rate('platform_fee_pct'))} para ${feePct(body.platform_fee_pct)}. Vale para os próximos mimos. Atualize também os Termos de Uso e a tela "Como funcionam os Mimos?".`, okLabel: 'Mudar taxa' }); if (!ok) return; }
      const r = await send(`${ADMIN}/mimos/settings`, 'PATCH', { settings: body }, 'Regras salvas'); if (r) Object.assign(this.data.settings, body);
    };
  }
};

/* ── Carteira e saques ── */
MODULES.wallet = {
  tab: 'queue',
  async render(v) {
    const s = await get(`${ADMIN}/wallet/summary`);
    const rec = s && s.reconciliation || {};
    v.innerHTML = `${lede(s ? `${fmt(s.pending_payouts_count)} saques esperando aprovação, somando ${brl(s.pending_payouts_cents)}.` : 'Carteira e saques', 'Dinheiro de usuário é sagrado: aprove rápido o que é legítimo e segure o que tem cara de golpe. Cada decisão fica na auditoria.')}
      <div class="grid g4">${kpi({ label: 'Saldo em custódia', value: brlK(s && s.custody_cents), foot: 'Soma das carteiras dos usuários', hero: true })}${kpi({ label: 'Saques pendentes', value: brl(s && s.pending_payouts_cents), foot: s ? `${fmt(s.pending_payouts_count)} pedidos · média ${fmt1(s.avg_payout_hours)} h para pagar` : '' })}${kpi({ label: 'Entrou · 30 dias', value: brlK(s && s.deposits_30d_cents), foot: 'Depósitos via Mercado Pago' })}${kpi({ label: 'Saiu · 30 dias', value: brlK(s && s.withdrawals_30d_cents), foot: 'Saques via Pix' })}</div>
      <div class="callout ${rec.divergences ? 'warn' : 'ok'} mt">${ic(rec.divergences ? 'alert' : 'check')}<div><b>Conciliação com o Mercado Pago: ${rec.divergences ? fmt(rec.divergences) + ' divergência(s)' : 'tudo bate'}.</b> Última checagem ${ago(rec.last_run_at)}${rec.pending_deposits ? ` · ${fmt(rec.pending_deposits)} depósito(s) Pix aguardando compensação` : ''}.</div></div>
      <div class="tabs mt2" id="wl-tabs">${[['queue', 'Fila de saques'], ['done', 'Saques processados'], ['ledger', 'Extrato geral'], ['flow', 'Entradas e saídas'], ['banned', 'Banidos com saldo']].map(([k, l]) => `<button data-t="${k}" class="${this.tab === k ? 'on' : ''}">${l}</button>`).join('')}</div><div id="wl-body"></div>`;
    $('#wl-tabs').onclick = e => { const b = e.target.closest('button'); if (!b) return; this.tab = b.dataset.t; $$('#wl-tabs button').forEach(x => x.classList.toggle('on', x === b)); this.show(s); };
    this.show(s);
  },
  async show(s) {
    const b = $('#wl-body'); b.innerHTML = skel(6);
    // Item 10: banidos que ainda têm dinheiro. Nada é zerado: depois das 48 horas o valor fica guardado e sai pelo suporte
    if (this.tab === 'banned') {
      const d = await get(`${ADMIN}/wallet/banned`); const rows = d && d.accounts || [];
      b.innerHTML = panel('Contas banidas que ainda têm dinheiro', table([
        { label: 'Pessoa', render: a => `<div class="cell-user">${avatar(a, 28)}<div><b>${esc(a.name)}</b><small>${esc(a.email || '')}</small></div></div>` },
        { label: 'Motivo', render: a => esc(a.ban.reason || '—') },
        { label: 'Banida em', render: a => `<span class="small">${fdt(a.ban.banned_at)}</span>` },
        { label: 'Saldo', num: true, render: a => `<b>${brl(a.ban.balance_cents)}</b>` },
        { label: 'Aviso', render: () => pill('App e e-mail enviados', 'green') },
        { label: 'Prazo para sacar', render: a => a.ban.can_withdraw ? pill('Faltam ' + a.ban.hours_left + ' h', a.ban.hours_left < 24 ? 'amber' : 'blue') : pill('Venceu: valor guardado, sai pelo suporte') }
      ], rows, { stack: true, emptyText: 'Nenhuma conta banida com saldo.', onRow: true }), { flush: true, id: 'ban', sub: `Os Termos prometem aviso e 48 horas para retirar o saldo.${d && d.total_cents ? ' Total guardado: ' + brl(d.total_cents) + '.' : ''}` });
      bindRows($('#wl-body'), rows, a => openUser(a));
      return;
    }
    if (this.tab === 'flow') { b.innerHTML = panel('Depósitos × saques por dia', '<div class="fig lg"><canvas id="wl-flow"></canvas></div>'); const d = s && s.daily || []; barChart('wl-flow', d.map(x => shortDate(x.date)), [{ label: 'Depósitos', data: d.map(x => x.deposits_cents), color: cssv('--green') }, { label: 'Saques', data: d.map(x => x.withdrawals_cents), color: cssv('--gold') }], { money: true }); return; }
    if (this.tab === 'ledger') { const d = await get(`${ADMIN}/wallet/ledger`); const T = { deposit: 'Depósito', withdrawal: 'Saque Pix', mimo_sent: 'Mimo enviado', mimo_received: 'Mimo recebido', fee: 'Taxa GeoMatch', refund: 'Estorno', plan: 'Plano pago com saldo' }; b.innerHTML = panel('', table([{ label: 'Quando', render: e => `<span class="small">${fdt(e.created_at)}</span>` }, { label: 'Tipo', render: e => esc(T[e.type] || e.type) }, { label: 'Usuário', render: e => esc(e.user.name) }, { label: 'Referência', render: e => `<code class="small">${esc(e.reference)}</code>` }, { label: 'Valor', num: true, render: e => `<span style="color:${e.amount_cents >= 0 ? 'var(--green)' : 'var(--ink)'}">${e.amount_cents >= 0 ? '+' : '−'} ${brl(Math.abs(e.amount_cents))}</span>` }, { label: 'Saldo depois', num: true, render: e => brl(e.balance_after_cents) }], d && d.entries || [], { stack: true }), { flush: true }); return; }
    const d = await get(`${ADMIN}/payouts`); const mode = d && d.mode || 'manual'; let rows = d && d.payouts || []; const pv = d && d.provider || {}; const bank = pv.label || 'banco'; this.bank = bank;
    rows = this.tab === 'queue' ? rows.filter(p => p.status === 'pending' || p.status === 'approved') : rows.filter(p => p.status === 'paid' || p.status === 'rejected');
    const modeNote = mode === 'automatic' ? `Pix automático ligado: ao aprovar, o ${bank} envia o Pix e dá baixa sozinho.` : mode === 'test' ? `Pix automático em TESTE (sandbox do ${bank}): nenhum dinheiro de verdade sai.` : 'Pix manual: depois de aprovar, envie o Pix pelo app do banco da empresa para a chave do usuário e clique em “Marcar como pago”.';
    const short = pv.balance_cents != null && pv.balance_cents < (pv.approved_total_cents || 0);
    const balanceNote = pv.key === 'inter' && mode !== 'manual' ? `<div class="callout ${short ? 'warn' : 'ok'}" style="margin:12px 16px 0">${ic(short ? 'alert' : 'info')}<div><b>Saldo no Banco Inter: ${pv.balance_cents != null ? brl(pv.balance_cents) : 'não consultado'}</b> · aprovados esperando envio: ${brl(pv.approved_total_cents || 0)}${short ? '. O saldo não cobre os saques aprovados: transfira para a conta do Inter.' : pv.balance_cents == null ? ' (a integração precisa do escopo extrato.read)' : ''}</div></div>` : '';
    const minBar = `<div class="callout" style="margin:12px 16px 0;align-items:center">${ic('info')}<div class="row" style="flex-wrap:wrap;gap:8px;align-items:center"><b>Saque mínimo</b><span>R$</span><input id="wd-min" class="input num" style="width:110px" value="${moneyIn(pv.min_withdrawal_cents || 0)}" inputmode="decimal"><button class="btn sm" id="wd-min-save">Salvar</button><span class="small muted">Vale na hora para os próximos pedidos; os já feitos não mudam.</span></div></div>`;
    b.innerHTML = (this.tab === 'queue' ? minBar + balanceNote : '') + panel(this.tab === 'queue' ? 'Pedidos de saque' : '', table([
      { label: 'Pedido', render: p => `<span class="small">${fdt(p.created_at)}</span><div class="small muted">há ${ago(p.created_at)}</div>` },
      { label: 'Usuário', render: p => `<div class="cell-user">${avatar(p.user, 28)}<div><b>${esc(p.user.name)}</b><small>${p.user.verified ? 'Verificado' : 'Sem verificação'} · conta de ${fmt(p.user.account_age_days)} dias</small></div></div>` },
      { label: 'Chave Pix', render: p => `<span class="small">${esc(p.pix_key_type.toUpperCase())}</span> <code class="small">${esc(p.pix_key_masked)}</code>` },
      { label: 'Risco', render: p => this.risk(p.risk) },
      { label: 'Valor', num: true, render: p => `<b>${brl(p.amount_cents)}</b>` },
      { label: this.tab === 'queue' ? '' : 'Status', render: p => p.status === 'pending' ? `<div class="row" style="flex-wrap:nowrap"><button class="btn sm ok" data-ap="${p.id}">Aprovar</button><button class="btn sm danger" data-rj="${p.id}">Recusar</button></div>` : p.status === 'approved' ? this.approvedCell(p, mode) : p.status === 'paid' ? pill('Pago', 'green') : pill('Recusado', 'red') }
    ], rows, { onRow: true, emptyText: this.tab === 'queue' ? 'Nenhum saque esperando. Fila zerada.' : 'Nenhum saque processado ainda.', stack: true }), { flush: true, sub: this.tab === 'queue' ? esc(modeNote) + ' · <a href="/admin/saques">Ver detalhes do envio</a>' : '' });
    const act = async (id, kind) => {
      const p = rows.find(x => x.id == id);
      if (kind === 'paid') { const ok = await confirmBox({ title: `Marcar ${brl(p.amount_cents)} como pago?`, text: `Confirme que você já enviou o Pix para ${p.user.name}. O valor sai da carteira dele.`, okLabel: 'Já enviei o Pix' }); if (!ok) return; if (await send(`${ADMIN}/payouts/${id}/mark_paid`, 'PATCH', null, 'Saque marcado como pago')) { refreshCounts(); this.render($('#view')); } return; }
      if (kind === 'return') { const reason = await confirmBox({ title: `Devolver ${brl(p.amount_cents)} para a carteira?`, text: `O valor volta para o saldo de ${p.user.name} no GeoMatch e ele recebe um aviso. Antes, confira no app do banco que o Pix NÃO saiu.`, okLabel: 'Devolver', input: { label: 'Motivo', options: ['Chave Pix inválida', 'Chave de outra pessoa', 'Envio do Pix falhou', 'Pedido do usuário', 'Outro'] } }); if (!reason) return; if (await send(`${ADMIN}/payouts/${id}/return_to_wallet`, 'PATCH', { reason }, 'Valor devolvido para a carteira')) { refreshCounts(); this.render($('#view')); } return; }
      if (kind === 'approve') { const high = p.risk && p.risk.score >= 50; const auto = mode !== 'manual'; const ok = await confirmBox({ title: `Aprovar ${brl(p.amount_cents)} para ${p.user.name}?`, text: (high ? 'Atenção: este pedido tem risco alto. Confira os sinais antes de pagar. ' : '') + (auto ? `O ${this.bank || 'banco'} envia o Pix para a chave informada. Não dá para desfazer.` : 'Depois de aprovar, envie o Pix pelo app do banco da empresa e volte aqui para marcar como pago.'), okLabel: auto ? 'Aprovar e pagar' : 'Aprovar', danger: high }); if (!ok) return; if (await send(`${ADMIN}/payouts/${id}/approve`, 'PATCH', null, auto ? 'Saque aprovado: o Pix está sendo enviado' : 'Saque aprovado: agora envie o Pix')) { refreshCounts(); this.render($('#view')); } }
      else { const reason = await confirmBox({ title: 'Recusar este saque?', text: 'O valor volta para a carteira do usuário e ele recebe o motivo.', okLabel: 'Recusar', danger: true, input: { label: 'Motivo', options: ['Chave Pix de outro titular', 'Precisa verificar a identidade', 'Suspeita de fraude', 'Mimos estornados', 'Outro'] } }); if (!reason) return; if (await send(`${ADMIN}/payouts/${id}/reject`, 'PATCH', { reason }, 'Saque recusado')) { refreshCounts(); this.render($('#view')); } }
    };
    b.onclick = e => { const a = e.target.closest('[data-ap]'), r = e.target.closest('[data-rj]'), pd = e.target.closest('[data-pd]'); if (a) act(a.dataset.ap, 'approve'); if (r) act(r.dataset.rj, 'reject'); if (pd) act(pd.dataset.pd, 'paid'); const rtb = e.target.closest('[data-rt]'); if (rtb) act(rtb.dataset.rt, 'return'); };
    const ms = $('#wd-min-save'); if (ms) ms.onclick = async () => {
      const cents = parseMoney($('#wd-min').value);
      if (cents <= 0) return toast('Informe um saque mínimo maior que zero.', 'warn');
      if (cents > 1000000) return toast('O saque mínimo não pode passar de R$ 10.000,00.', 'warn');
      if (cents === pv.min_withdrawal_cents) return toast('Esse já é o valor atual.', 'warn');
      const ok = await confirmBox({ title: `Saque mínimo de ${brl(cents)}?`, text: `Hoje é ${brl(pv.min_withdrawal_cents || 0)}. Vale na hora para os próximos pedidos de saque.`, okLabel: 'Salvar' }); if (!ok) return;
      if (await send(`${ADMIN}/mimos/settings`, 'PATCH', { settings: { min_withdrawal_cents: cents } }, `Saque mínimo: ${brl(cents)}`)) { pv.min_withdrawal_cents = cents; }
    };
    bindRows(b, rows, p => this.detail(p, act));
  },
  approvedCell(p, mode) {
    const back = `<button class="btn sm" data-rt="${p.id}">Devolver à carteira</button>`;
    if (p.payout_status === 'failed') return `<div class="row" style="flex-wrap:nowrap">${pill('Envio falhou', 'red')}<a class="btn sm" href="/admin/saques?status=approved">Tentar de novo</a>${back}</div>`;
    if (p.awaiting_bank_approval) return `<div class="row" style="flex-wrap:nowrap">${pill('Aprovar no app do Inter', 'amber')}<a class="btn sm" href="/admin/saques?status=approved">Atualizar</a></div>`;
    if (p.payout_in_flight || (mode !== 'manual' && p.payout_status && p.payout_status !== 'manual')) return pill(`${this.bank || 'Banco'} enviando`, 'amber');
    return `<div class="row" style="flex-wrap:nowrap">${pill('Aprovado · aguardando Pix', 'amber')}<button class="btn sm ok" data-pd="${p.id}">Marcar como pago</button>${back}</div>`;
  },
  risk(r) { if (!r) return '—'; const tone = r.score >= 50 ? 'red' : r.score >= 25 ? 'amber' : 'green'; return `<div class="risk">${pill((r.score >= 50 ? 'Alto ' : r.score >= 25 ? 'Médio ' : 'Baixo ') + r.score, tone)}${(r.flags || []).slice(0, 2).map(f => pill(f.label)).join('')}${r.flags && r.flags.length > 2 ? pill('+' + (r.flags.length - 2)) : ''}</div>`; },
  detail(p, act) {
    drawer(`Saque de ${brl(p.amount_cents)}`, `<div class="row" style="margin-bottom:16px">${avatar(p.user, 48)}<div><b style="font-size:16px">${esc(p.user.name)}</b><div class="small muted">${esc(p.user.email || '')}</div></div></div>
      <div class="grid g3">${kpi({ label: 'Conta criada há', value: fmt(p.user.account_age_days) + ' d' })}${kpi({ label: 'Mimos recebidos 30d', value: fmt(p.user.mimos_received_30d) })}${kpi({ label: 'De quantas contas', value: fmt(p.user.distinct_senders_30d) })}</div>
      <div class="sec-title">Sinais de risco</div>${p.risk && p.risk.flags.length ? p.risk.flags.map(f => `<div class="callout warn" style="margin-bottom:8px">${ic('alert')}<div>${esc(f.label)}</div></div>`).join('') : `<div class="callout ok">${ic('check')}<div>Nenhum sinal de risco.</div></div>`}
      <div class="sec-title">Pagamento</div><div class="small">Chave ${esc(p.pix_key_type.toUpperCase())}: <code>${esc(p.pix_key_masked)}</code><br>${p.holder_name ? `Titular informado: <b>${esc(p.holder_name)}</b>${p.holder_cpf_masked ? ' · CPF ' + esc(p.holder_cpf_masked) : ''}<br><span class="muted">Confira no app do banco, antes de aprovar o Pix, se quem recebe é esta pessoa.</span><br>` : ''}Pedido em ${fdt(p.created_at)}${p.processed_at ? '<br>Processado em ' + fdt(p.processed_at) : ''}${p.reject_reason ? '<br>Motivo da recusa: ' + esc(p.reject_reason) : ''}</div>`,
      p.status === 'pending' ? `<button class="btn danger" id="pd-rj">Recusar</button><button class="btn primary" id="pd-ap">Aprovar e pagar</button>` : p.status === 'approved' && !p.payout_in_flight && p.payout_status !== 'succeeded' ? `<button class="btn" id="pd-rt">Devolver para a carteira</button>` : '');
    const a = $('#pd-ap'), r = $('#pd-rj'), rt = $('#pd-rt'); if (a) a.onclick = () => { closeLayers(); act(p.id, 'approve'); }; if (r) r.onclick = () => { closeLayers(); act(p.id, 'reject'); }; if (rt) rt.onclick = () => { closeLayers(); act(p.id, 'return'); };
  }
};

/* ── Planos ── */
const PLAN_FEATURES = [['unlimited_map', 'Interação ilimitada no mapa'], ['see_who_liked', 'Ver quem te deu oi'], ['see_my_likes', 'Ver para quem você deu oi'], ['unlimited_messages', 'Mensagens ilimitadas'], ['has_incognito', 'Modo oculto'], ['hide_age', 'Esconder minha idade'], ['explore_cities', 'Explorar outras cidades'], ['rewind', 'Voltar perfil pulado'], ['has_boost', 'Boost']];
/* Item 14: estes três mudam só na tela "Free, Plus e Gold" (aqui salvavam sem mudar o app) */
const TIER_ONLY = ['unlimited_map', 'unlimited_messages', 'has_incognito'];
const planHas = (p, k) => k === 'has_incognito' || k === 'has_boost' ? !!p[k] : !!(p.features && p.features[k]);
MODULES.plans = {
  async render(v) {
    const d = await get(`${ADMIN}/plans`); const plans = (d && d.plans || []).slice().sort((a, b) => (a.price_cents || 0) - (b.price_cents || 0)); this.plans = plans;
    const mrr = plans.reduce((a, p) => a + (p.active && p.price_cents > 0 ? p.price_cents * (p.active_subscriptions || 0) : 0), 0);
    v.innerHTML = `${lede('Planos de assinatura', 'O que cada plano libera no app. Mudanças valem para quem assinar a partir de agora; assinantes atuais mantêm o preço até renovar.', `<button id="pl-new" class="btn primary">${ic('plus')} Novo plano</button>`)}
      <div class="grid g4">${kpi({ label: 'Assinaturas pagas', value: fmt(plans.reduce((a, p) => a + (p.price_cents > 0 ? p.active_subscriptions || 0 : 0), 0)) })}${kpi({ label: 'MRR', value: brlK(mrr) })}${kpi({ label: 'Planos ativos', value: fmt(plans.filter(p => p.active).length) })}${kpi({ label: 'Inativos', value: fmt(plans.filter(p => !p.active).length) })}</div>
      ${panel('Comparativo', `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>Recurso</th>${plans.map(p => `<th class="num" style="text-align:center">${esc(p.name)} ${p.is_recommended ? pill('Recomendado', 'gold') : ''}${p.active ? '' : ' ' + pill('Inativo', 'red')}</th>`).join('')}</tr></thead><tbody>
        <tr><td><b>Preço</b></td>${plans.map(p => `<td class="num" style="text-align:center"><b>${p.price_cents ? brl(p.price_cents) : 'Grátis'}</b>${p.price_cents ? `<span class="muted small">/${Math.max(1, Math.round((p.duration_days || 30) / 30))} mês</span>` : ''}</td>`).join('')}</tr>
        <tr><td>Assinantes</td>${plans.map(p => `<td class="num" style="text-align:center">${p.price_cents ? fmt(p.active_subscriptions) : '—'}</td>`).join('')}</tr>
        <tr><td>Ois a cada 5 h</td>${plans.map(p => `<td class="num" style="text-align:center">${p.likes_limit != null ? fmt(p.likes_limit) : 'Sem limite'}</td>`).join('')}</tr>
        <tr><td>Mensagens a cada 24 h</td>${plans.map(p => `<td class="num" style="text-align:center">${p.messages_limit != null ? fmt(p.messages_limit) : 'Sem limite'}</td>`).join('')}</tr>
        ${PLAN_FEATURES.map(([k, l]) => `<tr><td>${l}</td>${plans.map(p => `<td style="text-align:center">${planHas(p, k) ? `<span style="color:var(--green)">${ic('check')}</span>` : '<span class="faint">—</span>'}</td>`).join('')}</tr>`).join('')}
        <tr><td></td>${plans.map(p => `<td style="text-align:center"><button class="btn sm" data-edit="${p.id}">${ic('edit')} Editar</button></td>`).join('')}</tr>
      </tbody></table></div>`, { cls: 'mt', flush: true })}
      <div class="callout mt">${ic('info')}<div><b>Os textos da tela /plans do app</b> vêm destes recursos. Se o backend ainda não guarda os recursos novos (ver quem te deu oi, esconder idade, explorar cidades, voltar perfil…), eles são enviados no campo <code>features</code> e o backend precisa salvar. Veja API_BACKEND.md.</div></div>`;
    $('#pl-new').onclick = () => this.edit(null);
    v.onclick = e => { const b = e.target.closest('[data-edit]'); if (b) this.edit(plans.find(p => p.id == b.dataset.edit)); };
  },
  edit(p) {
    const isNew = !p; p = p || { code: '', name: '', description: '', price_cents: 0, price_currency: 'BRL', duration_days: 30, max_likes_per_day: 50, has_boost: false, has_incognito: false, active: true, is_recommended: false, features: {} };
    drawer(isNew ? 'Novo plano' : `Editar ${esc(p.name)}`, `<form id="pl-form"><div class="form-grid">
      <label class="field"><span>Nome</span><input class="input" name="name" value="${esc(p.name)}" required></label>
      <label class="field"><span>Código</span><input class="input" name="code" value="${esc(p.code)}" ${isNew ? '' : 'readonly'} pattern="[a-z0-9_]+"><div class="hint">Usado pelo app e pelo Mercado Pago. Não muda depois.</div></label>
      <label class="field full"><span>Descrição (aparece no app)</span><input class="input" name="description" value="${esc(p.description || '')}" maxlength="90"></label>
      <label class="field"><span>Preço (R$)</span><input class="input num" name="price" value="${moneyIn(p.price_cents || 0)}" inputmode="decimal"></label>
      <label class="field"><span>Duração (dias)</span><input class="input num" name="duration_days" type="number" min="0" value="${p.duration_days ?? 30}"></label>
    </div>
    <div class="callout mt">${ic('info')}<div>Ois, mensagens e modo oculto mudam na tela <a href="#tiers"><b>Free, Plus e Gold</b></a>, que vale no app na hora.</div></div>
    <div class="sec-title">O que o plano libera</div><div class="stack" style="gap:8px">${PLAN_FEATURES.filter(([k]) => !TIER_ONLY.includes(k)).map(([k, l]) => `<label class="check">${l}${sw('pf-' + k, planHas(p, k))}</label>`).join('')}</div>
    <div class="sec-title">Exibição</div><div class="stack" style="gap:8px"><label class="check"><span>Plano ativo<small>Inativo some da tela de planos; assinantes atuais continuam.</small></span>${sw('pf-active', p.active)}</label><label class="check"><span>Selo "Recomendado"</span>${sw('pf-rec', p.is_recommended)}</label></div></form>`,
      `<button class="btn" data-close>Cancelar</button><button class="btn primary" id="pl-save">${isNew ? 'Criar plano' : 'Salvar'}</button>`);
    $('#pl-save').onclick = async () => {
      const fd = new FormData($('#pl-form')); const feats = {}; PLAN_FEATURES.filter(([k]) => !TIER_ONLY.includes(k)).forEach(([k]) => { feats[k] = $('#pf-' + k).checked; });
      const dd = +fd.get('duration_days') || 30;
      const body = { plan: { code: fd.get('code').trim(), name: fd.get('name').trim(), description: fd.get('description').trim(), price_cents: parseMoney(fd.get('price')), price_currency: 'BRL', duration_days: dd, duration_months: Math.max(1, Math.round(dd / 30)), has_boost: feats.has_boost, active: $('#pf-active').checked, is_recommended: $('#pf-rec').checked, features: feats } };
      if (!body.plan.name || !body.plan.code) return toast('Preencha nome e código.', 'warn');
      if (!isNew && body.plan.price_cents !== p.price_cents) { const ok = await confirmBox({ title: 'Mudar o preço?', text: `De ${brl(p.price_cents)} para ${brl(body.plan.price_cents)}. Vale para novas assinaturas.`, okLabel: 'Mudar preço' }); if (!ok) return; }
      const r = isNew ? await send(`${ADMIN}/plans`, 'POST', body, 'Plano criado') : await send(`${ADMIN}/plans/${p.id}`, 'PATCH', body, 'Plano salvo');
      if (r) { closeLayers(); this.render($('#view')); }
    };
  }
};


/* ── Item 14: Free, Plus e Gold lado a lado (um lugar só: PlanRules) ── */
const TIER_LOOK = { free: ['linear-gradient(160deg,#5a5a5e,#29292b)', '#e9e9ea'], plus: ['linear-gradient(160deg,#8448e0,#5b2bb4 55%,#2b1460)', '#ddd0ff'], gold: ['linear-gradient(160deg,#5a4930,#2e2619 55%,#1b1712)', '#d9b56d'] };
MODULES.tiers = {
  async render(v) {
    v.innerHTML = `${lede('Free, Plus e Gold', 'Tudo que muda aqui vale no app na hora. Se um limite piorar para quem já paga, ele recebe um aviso e a mudança só vale na renovação dele.')}<div id="tr-body">${skel(6)}</div>`;
    await this.load();
  },
  async load() {
    const d = await get(`${ADMIN}/tiers`); const b = $('#tr-body'); if (!d) { b.innerHTML = empty('Indisponível.'); return; }
    this.d = d; const feats = d.features || {};
    const lim = (id, val, label, hint) => `<div class="field"><span>${label}</span><div class="row" style="gap:10px;align-items:center"><label class="row small" style="gap:6px">${sw(id + '-u', val == null, `data-unl="${id}"`)} Sem limite</label><input class="input num sm" id="${id}" type="number" min="0" style="width:90px" value="${val == null ? '' : val}" ${val == null ? 'disabled' : ''}></div><div class="hint">${hint}</div></div>`;
    b.innerHTML = `<div class="grid g3">${(d.tiers || []).map(t => { const [bg, ink] = TIER_LOOK[t.code] || TIER_LOOK.free; return `<section class="panel" id="tier-${t.code}" style="overflow:hidden;padding:0">
      <div style="background:${bg};color:${ink};padding:18px 18px 14px"><div style="font-size:12px;letter-spacing:.12em;text-transform:uppercase;opacity:.85">GeoMatch</div><div style="font-size:24px;font-weight:800">${esc(t.name)}</div><div class="small" style="opacity:.85">${t.code === 'free' ? `${fmt(t.subscribers)} contas` : `${fmt(t.subscribers)} assinantes · ${fmt(t.coupon_users)} com cupom`}</div></div>
      <div style="padding:16px" class="stack">
        ${t.code === 'free' ? '' : `<label class="field"><span>Preço por mês (R$)</span><input class="input num" id="${t.code}-price" value="${moneyIn(t.price_cents || 0)}" inputmode="decimal"><div class="hint">Vale para quem assinar ou renovar.</div></label>`}
        ${lim(t.code + '-likes', t.likes_limit, `Ois a cada ${d.windows.likes_hours} h`, 'O mesmo contador do app (o Free começa em 47).')}
        ${lim(t.code + '-msgs', t.messages_limit, `Mensagens a cada ${d.windows.messages_hours} h`, 'Crédito avulso continua liberando mensagem.')}
        <div class="sec-title">Recursos</div>
        ${Object.entries(feats).map(([k, l]) => `<label class="check"><span>${esc(l)}${k === 'reply_prompts' && t.code === 'gold' ? '<small>Sempre ligado no Gold</small>' : ''}</span>${sw(`${t.code}-f-${k}`, !!t.features[k], k === 'reply_prompts' && t.code === 'gold' ? 'disabled' : '')}</label>`).join('')}
        ${t.kept_until_renewal ? `<div class="callout">${ic('info')}<div>Quem pagou antes de ${fdate(t.kept_until_renewal.since)} mantém o valor antigo até renovar.</div></div>` : ''}
        <button class="btn primary" data-save="${t.id}" data-code="${t.code}">Salvar o ${esc(t.name)}</button>
      </div></section>`; }).join('')}</div>`;
    b.onchange = e => { const u = e.target.closest('[data-unl]'); if (u) { const inp = $('#' + u.dataset.unl); inp.disabled = u.checked; if (!u.checked && inp.value === '') inp.value = 0; } };
    b.onclick = async e => {
      const btn = e.target.closest('[data-save]'); if (!btn) return; const code = btn.dataset.code; const t = d.tiers.find(x => x.code === code);
      const val = id => $(`#${id}-u`).checked ? null : Math.max(0, +$('#' + id).value || 0);
      const tier = { likes_limit: val(code + '-likes'), messages_limit: val(code + '-msgs'), features: {} };
      Object.keys(feats).forEach(k => { tier.features[k] = $(`#${code}-f-${k}`).checked; });
      if (code !== 'free') tier.price_cents = parseMoney($(`#${code}-price`).value);
      if (tier.likes_limit === 0) return toast('Ois: escolha sem limite ou pelo menos 1.', 'warn');
      if (tier.price_cents != null && tier.price_cents !== t.price_cents && !await confirmBox({ title: `Mudar o preço do ${t.name}?`, text: `De ${brl(t.price_cents)} para ${brl(tier.price_cents)}. Quem já paga mantém o preço até renovar.`, okLabel: 'Mudar preço' })) return;
      const r = await send(`${ADMIN}/tiers/${t.id}`, 'PATCH', { tier: Object.assign({}, tier, { likes_limit: tier.likes_limit == null ? 'unlimited' : tier.likes_limit, messages_limit: tier.messages_limit == null ? 'unlimited' : tier.messages_limit }) }, `${t.name} salvo`);
      if (r) { if (r.kept_until_renewal && r.kept_until_renewal.length) toast('Quem já paga mantém o valor antigo até renovar e recebeu um aviso.'); this.load(); }
    };
  }
};

/* ── Item 15: Cupons e parcerias (ativação pelo site, /cupom/CODIGO) ── */
MODULES.coupons = {
  async render(v) {
    v.innerHTML = `${lede('Cupons e parcerias', 'Evento, parceria, presente, divulgador ou códigos únicos. Quem ativa recebe tudo do plano escolhido pelo prazo do cupom e, no fim, volta sozinho ao plano que tinha.', `<button class="btn primary" id="cp-new">${ic('plus')} Novo cupom</button>`)}<div id="cp-body">${skel(6)}</div>`;
    $('#cp-new').onclick = () => this.edit(); await this.load();
  },
  async load() {
    const d = await get(`${ADMIN}/coupons`); const b = $('#cp-body'); if (!d) { b.innerHTML = empty('Indisponível.'); return; }
    if (!d.details) { b.innerHTML = empty('Falta rodar o SQL da migration 20261229150000.'); return; }
    this.d = d; const list = d.coupons || [];
    b.innerHTML = panel('', table([
      { label: 'Cupom', render: c => `<b>${esc(c.code)}</b><div class="small muted">${esc(c.kind_label)}${c.partner ? ' · ' + esc(c.partner) : ''}${c.target_email ? ' · só ' + esc(c.target_email) : ''}${c.new_accounts_only ? ' · só conta nova' : ''}</div>` },
      { label: 'Dá', render: c => `${pill(c.plan_code === 'gold' ? 'Gold' : 'Plus', c.plan_code === 'gold' ? 'gold' : '')} <span class="small">${fmt(c.duration_days)} dias</span>` },
      { label: 'Vagas', num: true, render: c => `${fmt(c.used_count)}${c.usage_limit ? ' / ' + fmt(c.usage_limit) : ''}` },
      { label: 'Resultado', render: c => `<span class="small">${fmt(c.results.activated)} ativaram · ${fmt(c.results.new_accounts)} contas novas · ${fmt(c.results.subscribed_after)} assinaram depois</span>` },
      { label: 'Prazo', render: c => `<span class="small">${c.starts_at ? 'de ' + fdate(c.starts_at) + ' ' : ''}${c.expires_at ? 'até ' + fdate(c.expires_at) : 'sem data final'}</span>` },
      { label: 'Situação', render: c => c.active ? (c.available ? pill('Ativo', 'green') : pill('Esgotado ou vencido', 'amber')) : pill('Pausado') },
      { label: '', render: c => `<div class="row" style="gap:6px;justify-content:flex-end">${c.link ? `<button class="btn sm" data-qr="${c.id}">QR e cartaz</button>` : `<button class="btn sm" data-csv="${c.batch_key}">${ic('download')} Códigos</button>`}<button class="btn sm ${c.active ? '' : 'primary'}" data-pause="${c.id}">${c.active ? 'Pausar' : 'Retomar'}</button></div>` }
    ], list, { emptyText: 'Nenhum cupom ainda.', stack: true }), { flush: true })
      + `<div class="callout mt">${ic('info')}<div><b>iPhone:</b> pela regra 3.1.1 da Apple, o app não ativa cupom. O campo some no app do iPhone e a pessoa ativa pelo site. Confirme com a Apple antes de enviar a versão.</div></div>`;
    b.onclick = async e => {
      const q = e.target.closest('[data-qr]'), p = e.target.closest('[data-pause]'), c = e.target.closest('[data-csv]');
      if (q) return this.qr(list.find(x => String(x.id) === q.dataset.qr));
      if (c) { const r = await api(`${ADMIN}/coupons/batch/${encodeURIComponent(c.dataset.csv)}`); if (r.ok && r.data instanceof Blob) { const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(r.data), download: `geomatch_cupons_${c.dataset.csv}.csv` }); document.body.appendChild(a); a.click(); a.remove(); } else toast('Não foi possível baixar.', 'err'); return; }
      if (p) { const x = list.find(y => String(y.id) === p.dataset.pause); if (x.active && !await confirmBox({ title: `Pausar ${x.code}?`, text: 'Ninguém mais ativa. Quem já ativou continua com o plano até o fim do prazo.', okLabel: 'Pausar' })) return; if (await send(`${ADMIN}/coupons/${encodeURIComponent(x.id)}`, 'PATCH', { coupon: { active: !x.active } }, x.active ? 'Cupom pausado' : 'Cupom retomado')) this.load(); }
    };
  },
  qr(c) {
    const m = modal(`<div class="modal-b"><h3>${esc(c.code)}</h3><div class="otp-qr" style="margin:14px auto;max-width:220px">${c.qr_svg || ''}</div><div class="field"><span>Link</span><input class="input" readonly value="${esc(c.link)}" id="cp-link"></div></div><div class="modal-f"><button class="btn" id="cp-copy">${ic('copy')} Copiar link</button><button class="btn primary" id="cp-poster">${ic('download')} Cartaz para imprimir</button></div>`);
    $('#cp-copy', m).onclick = () => { navigator.clipboard && navigator.clipboard.writeText(c.link); toast('Link copiado'); };
    $('#cp-poster', m).onclick = () => { const w = window.open('', '_blank'); if (!w) return toast('Libere as janelas para abrir o cartaz.', 'warn'); w.document.write(`<!doctype html><html lang="pt-BR"><meta charset="utf-8"><title>Cartaz ${esc(c.code)}</title><style>body{font-family:system-ui,sans-serif;text-align:center;padding:40px;color:#15110c}h1{font-size:42px;margin:0 0 8px}p{font-size:20px;margin:6px 0}.qr{width:320px;margin:24px auto}.code{font-size:34px;font-weight:800;letter-spacing:.08em;border:3px dashed #c9a052;display:inline-block;padding:10px 24px;border-radius:14px}small{color:#666}</style><h1>GeoMatch ${c.plan_code === 'gold' ? 'Gold' : 'Plus'} grátis</h1><p>${fmt(c.duration_days)} dias${c.partner ? ' · oferecido por ' + esc(c.partner) : ''}</p><div class="qr">${c.qr_svg || ''}</div><p>Aponte a câmera ou entre em</p><p><b>${esc(c.link.replace(/^https?:\/\//, ''))}</b></p><p class="code">${esc(c.code)}</p>${c.expires_at ? `<p><small>Ative até ${fdate(c.expires_at)}.</small></p>` : ''}<script>setTimeout(()=>print(),300)<\/script></html>`); w.document.close(); };
  },
  edit() {
    const kinds = (this.d && this.d.kinds) || { event: 'Evento' };
    drawer('Novo cupom', `<form id="cp-form"><div class="form-grid">
      <label class="field"><span>Tipo</span><select class="input" name="kind">${Object.entries(kinds).map(([k, l]) => `<option value="${k}">${esc(l)}</option>`).join('')}</select></label>
      <label class="field"><span>Plano</span><select class="input" name="plan_code"><option value="gold">Gold</option><option value="plus">Plus</option></select></label>
      <label class="field"><span>Código</span><input class="input" name="code" placeholder="Ex.: FESTA7 (vazio = gera)" style="text-transform:uppercase" maxlength="40"><div class="hint">No lote, vira o começo de cada código.</div></label>
      <label class="field"><span>Dias de plano</span><input class="input num" name="duration_days" type="number" min="1" max="366" value="7"></label>
      <label class="field"><span>Vagas</span><input class="input num" name="usage_limit" type="number" min="0" value="300"><div class="hint">0 = sem limite</div></label>
      <label class="field"><span>Códigos únicos (lote)</span><input class="input num" name="batch_count" type="number" min="0" max="2000" value="0"><div class="hint">0 = um código só. Cada código do lote vale uma vez.</div></label>
      <label class="field"><span>Começa em</span><input class="input" name="starts_at" type="datetime-local"></label>
      <label class="field"><span>Ativar até</span><input class="input" name="expires_at" type="datetime-local"></label>
      <label class="field"><span>Parceiro</span><input class="input" name="partner" maxlength="80" placeholder="Ex.: Bar do Porto"></label>
      <label class="field"><span>Só para esta pessoa (e-mail)</span><input class="input" name="target_email" type="email"></label>
      <label class="field full"><span>Anotação interna</span><input class="input" name="description" maxlength="200"></label>
    </div><label class="check mt"><span>Só conta nova<small>Criada nos últimos 3 dias</small></span>${sw('cp-new-only', false)}</label></form>`,
      `<button class="btn" data-close>Cancelar</button><button class="btn primary" id="cp-save">Criar</button>`);
    $('#cp-save').onclick = async () => {
      const fd = new FormData($('#cp-form')); const iso = x => x ? new Date(x).toISOString() : null;
      const coupon = { kind: fd.get('kind'), plan_code: fd.get('plan_code'), code: fd.get('code').trim().toUpperCase(), duration_days: +fd.get('duration_days'), usage_limit: +fd.get('usage_limit') || null, batch_count: +fd.get('batch_count') || 0, starts_at: iso(fd.get('starts_at')), expires_at: iso(fd.get('expires_at')), partner: fd.get('partner').trim(), target_email: fd.get('target_email').trim(), description: fd.get('description').trim(), new_accounts_only: $('#cp-new-only').checked };
      if (!coupon.duration_days) return toast('Informe os dias de plano.', 'warn');
      const r = await send(`${ADMIN}/coupons`, 'POST', { coupon }, coupon.batch_count > 1 ? `Lote de ${coupon.batch_count} códigos criado` : 'Cupom criado');
      if (r) { closeLayers(); this.load(); }
    };
  }
};

/* ───────── Anúncios (item 17 do painel do ADM 2) ─────────
   Imagem ou vídeo curto, textos, botões, onde aparece, para quem e quando. Início: 1 a cada
   N pessoas passadas, até M a cada 5 h; Mimos: 1 fixo no topo. Só números vão para a marca. */
const AD_STATUS = { live: ['No ar', 'green'], scheduled: ['Agendado', 'blue'], paused: ['Pausado', ''], ended: ['Terminou', 'amber'], removed: ['Tirado do ar', 'red'] };
const AD_CLICK_L = { site: 'site', instagram: 'Instagram', whatsapp: 'WhatsApp', share: 'mandou na conversa' };
const adLocal = x => x ? new Date(new Date(x).getTime() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 16) : '';
MODULES.ads = {
  async render(v) {
    v.innerHTML = `${lede('Anúncios', 'Envie uma imagem ou um vídeo curto e escolha onde aparece, para quais planos, em qual cidade e em quais datas. O anúncio entra e sai sozinho nas datas marcadas.', `<button class="btn primary" id="ad-new">${ic('plus')} Novo anúncio</button>`)}<div id="ad-body">${skel(6)}</div>`;
    $('#ad-new').onclick = () => this.edit(); await this.load();
  },
  async load() {
    const d = await get(`${ADMIN}/ads`); const b = $('#ad-body'); if (!d) { b.innerHTML = empty('Indisponível. Se o banco ainda não tem a tabela, rode o SQL da migration 20261229160000.'); return; }
    this.d = d; const list = d.ads || []; const st = d.settings || {};
    const who = a => [(a.plan_codes || []).map(p => p[0].toUpperCase() + p.slice(1)).join(', '), a.city || 'todas as cidades', a.min_age || a.max_age ? `${a.min_age || 18}–${a.max_age || '99'} anos` : null].filter(Boolean).join(' · ');
    const taps = a => Object.entries(a.clicks || {}).filter(([, n]) => n).map(([k, n]) => `${fmt(n)} ${AD_CLICK_L[k]}`).join(' · ') || 'nenhum toque';
    b.innerHTML = panel('Como entram no Início', `<form id="ad-rules" class="form-grid">
        <label class="field"><span>1 anúncio a cada</span><input class="input num" name="ads_every_people" type="number" min="1" max="100" value="${st.ads_every_people ?? 13}"><div class="hint">pessoas passadas (“Dar um oi” + “Pular”)</div></label>
        <label class="field"><span>No máximo, a cada 5 horas</span><input class="input num" name="ads_max_per_window" type="number" min="0" max="20" value="${st.ads_max_per_window ?? 3}"><div class="hint">anúncios por pessoa (0 = nenhum no Início)</div></label>
        <label class="field"><span>“Pular” libera depois de</span><input class="input num" name="ads_skip_seconds" type="number" min="0" max="30" value="${st.ads_skip_seconds ?? 5}"><div class="hint">segundos, com a contagem na tela</div></label>
      </form><div class="small muted mt">O contador volta ao zero a cada 5 horas, também no Plus e no Gold. O anúncio não gasta oi. Nos Mimos, 1 anúncio fica fixo no topo e não entra nessa conta. Gold que ocultou os anúncios no app não vê nenhum.</div>`,
      { act: `<button class="btn sm primary" id="ad-rules-save">Salvar</button>` })
      + panel('Por que não aparece?', `<form id="ad-why" class="row" style="gap:8px;flex-wrap:wrap"><input class="input" name="q" style="flex:1;min-width:220px" placeholder="E-mail, ID ou nome de quem testou"><button class="btn primary">Verificar</button></form><div class="small muted mt">Confere, para essa pessoa, as mesmas regras que o app usa. Só lê: não gasta anúncio nem mexe no contador dela.</div><div id="ad-why-out"></div>`)
      + panel('', table([
        { label: 'Anúncio', render: a => `<div class="row" style="gap:10px;align-items:center">${a.media_url ? (a.media_kind === 'video' ? `<video src="${esc(a.media_url)}" muted playsinline style="width:44px;height:56px;object-fit:cover;border-radius:8px"></video>` : `<img src="${esc(a.media_url)}" alt="" style="width:44px;height:56px;object-fit:cover;border-radius:8px">`) : ''}<div><b>${esc(a.title)}</b><div class="small muted">${esc(a.brand)}${a.adult ? ' · +18' : ''}</div></div></div>` },
        { label: 'Lugar', render: a => esc(a.placement_label) },
        { label: 'Para quem', render: a => `<span class="small">${esc(who(a))}</span>` },
        { label: 'Datas', render: a => `<span class="small">${a.starts_at ? 'de ' + fdate(a.starts_at) + ' ' : ''}${a.ends_at ? 'até ' + fdate(a.ends_at) : 'sem data final'}</span>` },
        { label: 'Apareceu', num: true, render: a => fmt(a.impressions || 0) },
        { label: 'Toques', render: a => `<span class="small">${esc(taps(a))}</span>` },
        { label: 'Situação', render: a => pill(...(AD_STATUS[a.status] || [a.status, ''])) },
        { label: '', render: a => `<div class="row" style="gap:6px;justify-content:flex-end"><button class="btn sm" data-rep="${a.id}">Relatório</button><button class="btn sm" data-ed="${a.id}">Editar</button><button class="btn sm ${a.active ? '' : 'primary'}" data-pause="${a.id}">${a.active ? 'Pausar' : 'Retomar'}</button><button class="btn sm danger" data-del="${a.id}">Tirar do ar</button></div>` }
      ], list, { emptyText: 'Nenhum anúncio ainda. Sem anúncio no ar, o app mostra só as pessoas.', stack: true }), { flush: true })
      + `<div class="callout mt">${ic('alert')}<div><b>Antes de pôr o primeiro anúncio no ar:</b> avise os assinantes do Plus (hoje pagam e não veem anúncio), coloque os anúncios na Política de Privacidade e informe no cadastro da Google Play e da App Store que o app tem anúncios. Bebida, aposta ou remédio têm regra própria: confira com um advogado antes de aceitar.</div></div>`;
    $('#ad-rules-save').onclick = async () => {
      const fd = new FormData($('#ad-rules')); const settings = Object.fromEntries(['ads_every_people', 'ads_max_per_window', 'ads_skip_seconds'].map(k => [k, +fd.get(k)]));
      if (await send(`${ADMIN}/ads/settings`, 'PATCH', { settings }, 'Regras salvas')) this.load();
    };
    $('#ad-why').onsubmit = async e => { e.preventDefault(); this.why(new FormData(e.target).get('q')); };
    b.onclick = async e => {
      const by = k => { const el = e.target.closest(`[data-${k}]`); return el && list.find(x => String(x.id) === el.dataset[k]); };
      let a;
      if ((a = by('ed'))) return this.edit(a);
      if ((a = by('rep'))) return this.report(a);
      if ((a = by('pause'))) { if (await send(`${ADMIN}/ads/${a.id}`, 'PATCH', { ad: { active: !a.active } }, a.active ? 'Anúncio pausado' : 'Anúncio retomado')) this.load(); return; }
      if ((a = by('del'))) { if (!await confirmBox({ title: `Tirar “${a.title}” do ar?`, text: 'Ele some do app na hora. Os números ficam guardados na Auditoria.', okLabel: 'Tirar do ar', danger: true })) return; if (await send(`${ADMIN}/ads/${a.id}`, 'DELETE', null, 'Anúncio tirado do ar')) this.load(); }
    };
  },
  async why(q) {
    const out = $('#ad-why-out'); q = String(q || '').trim(); if (!q) return;
    out.innerHTML = skel(3);
    const r = await api(`${ADMIN}/ads/diagnose?q=${encodeURIComponent(q)}`);
    if (!r.ok) { out.innerHTML = `<div class="callout warn mt">${ic('alert')}<div>${esc((r.data && r.data.error) || 'Não deu para verificar agora.')}</div></div>`; return; }
    const d = r.data; const p = d.person; const st = d.settings || {}; const every = st.ads_every_people || 13; const max = st.ads_max_per_window ?? 3;
    const hhmm = x => new Date(x).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
    const line = (ok, html) => `<div class="row" style="gap:10px;align-items:flex-start;padding:8px 0;border-top:1px solid var(--line)"><span style="color:var(--${ok ? 'green' : 'red'});flex:none">${ic(ok ? 'check' : 'x')}</span><div>${html}</div></div>`;
    const rows = [];
    if (d.hidden) rows.push(line(false, `<b>${esc(p.name)} está com “Não ver anúncios” ligado</b> (todo ${esc(p.plan)} começa assim). Não vê nenhum anúncio, nem no Início nem nos Mimos. Para testar, desligue em Meu Perfil › Privacidade e localização ou use uma conta Free ou Plus.`));
    else rows.push(line(true, `Vê anúncios (plano ${esc(p.plan)}${p.can_hide ? ', com “Não ver anúncios” desligado' : ''}).`));
    if (!d.counter_ready) rows.push(line(false, '<b>O contador do Início não existe no banco.</b> Rode as 3 linhas <code>ALTER TABLE users ADD COLUMN IF NOT EXISTS ad_…</code> do SQL da migration 20261229160000. Sem elas, nenhum anúncio entra no Início (os Mimos funcionam).'));
    else if (max <= 0) rows.push(line(false, 'Início: a regra está em “no máximo 0 a cada 5 horas”, então o Início não mostra anúncio.'));
    else if (d.shown >= max) rows.push(line(false, `Início: já entraram ${d.shown} anúncios nas últimas 5 horas (o máximo é ${max}). O próximo só depois das ${hhmm(d.resets_at)}.`));
    else { const left = (d.shown + 1) * every - d.swipes; rows.push(line(left <= 0, `Início: passou ${d.swipes} ${d.swipes === 1 ? 'pessoa' : 'pessoas'} nas últimas 5 horas. ${left <= 0 ? 'O anúncio entra na próxima pessoa.' : `O próximo anúncio entra depois de passar mais ${left} (1 a cada ${every}, contando “Dar um oi” e “Pular” na tela Início; mapa e perfil não contam).`}`)); }
    const ads = d.ads || [];
    if (!ads.length) rows.push(line(false, 'Não há nenhum anúncio criado.'));
    ads.forEach(a => rows.push(line(!a.misses.length, `<b>${esc(a.title)}</b> <span class="muted">· ${esc(a.placement_label)}</span><br>${a.misses.length ? 'Não aparece: ' + esc(a.misses.join('; ')) + '.' : (a.placement === 'mimos' ? 'Pode aparecer: fica no topo do catálogo de Mimos (“Enviar um Mimo”) toda vez que abre.' : 'Pode aparecer quando chegar a vez no Início.')}`)));
    const okHome = ads.some(a => !a.misses.length && a.placement === 'home');
    if (okHome && d.shown > 0 && ads.filter(a => a.placement === 'home').every(a => !a.impressions)) rows.push(line(false, `O app já escolheu o anúncio para ${esc(p.name)}, mas ele nunca apareceu na tela. Isso acontece quando a imagem ou o vídeo não abre no celular em 8 segundos: o anúncio some sozinho e entra a próxima pessoa. Use vídeo MP4 e confira se a mídia abre na lista acima.`));
    out.innerHTML = `<div class="mt"><b>${esc(p.name)}</b> <span class="small muted">· ID ${p.id} · ${esc(p.plan)} · ${esc(p.city || 'sem cidade')}${p.age ? ' · ' + p.age + ' anos' : ''}</span>${rows.join('')}</div>`;
  },
  report(a) {
    const w = window.open('', '_blank'); if (!w) return toast('Libere as janelas para abrir o relatório.', 'warn');
    const rows = Object.entries(a.clicks || {}).map(([k, n]) => `<tr><td>Toques em ${esc(AD_CLICK_L[k])}</td><td>${fmt(n)}</td></tr>`).join('');
    w.document.write(`<!doctype html><html lang="pt-BR"><meta charset="utf-8"><title>Relatório ${esc(a.brand)}</title><style>body{font-family:system-ui,sans-serif;padding:40px;color:#15110c;max-width:640px}h1{margin:0 0 4px}table{width:100%;border-collapse:collapse;margin-top:20px}td{padding:10px;border-bottom:1px solid #ddd}td:last-child{text-align:right;font-weight:700}small{color:#666}</style><h1>${esc(a.brand)} na GeoMatch</h1><p>${esc(a.title)} · ${esc(a.placement_label)}</p><p><small>${a.starts_at ? 'De ' + fdate(a.starts_at) : 'Desde ' + fdate(a.created_at)}${a.ends_at ? ' até ' + fdate(a.ends_at) : ''}</small></p><table><tr><td>Vezes que o anúncio apareceu</td><td>${fmt(a.impressions || 0)}</td></tr>${rows}</table><p><small>Só números somados. A GeoMatch não passa dados de quem viu ou tocou.</small></p><script>setTimeout(()=>print(),300)<\/script></html>`); w.document.close();
  },
  edit(a = null) {
    const d = this.d || {}; const places = d.placements || { home: 'Início', mimos: 'Mimos' }; const plans = d.plans || ['free', 'plus', 'gold']; const maxSec = d.max_video_seconds || 90;
    const val = k => esc(a && a[k] != null ? a[k] : '');
    let secs = a ? a.video_seconds : null;
    drawer(a ? 'Editar anúncio' : 'Novo anúncio', `<form id="ad-form"><div class="form-grid">
      <label class="field full"><span>Imagem ou vídeo (até ${maxSec} s)</span><input class="input" type="file" name="media" accept="image/*,video/mp4,video/quicktime,video/webm" id="ad-file"><div class="hint" id="ad-file-hint">${a && a.media_url ? 'Já tem mídia. Envie outra só para trocar.' : 'O vídeo começa sem som no app.'}</div></label>
      <label class="field"><span>Marca</span><input class="input" name="brand" maxlength="60" value="${val('brand')}" placeholder="Ex.: Bar do Porto"></label>
      <label class="field"><span>Título</span><input class="input" name="title" maxlength="80" value="${val('title')}" placeholder="Ex.: Chopp em dobro"></label>
      <label class="field full"><span>Frase</span><input class="input" name="phrase" maxlength="160" value="${val('phrase')}" placeholder="Ex.: Se conectaram? Chama pra um chopp."></label>
      <label class="field full"><span>Destaque</span><input class="input" name="highlight" maxlength="60" value="${val('highlight')}" placeholder="Ex.: Parceiro GeoMatch · Edição Verão"></label>
      <label class="field"><span>Site (https://)</span><input class="input" name="site_url" value="${val('site_url')}" placeholder="https://"></label>
      <label class="field"><span>Texto do botão do site</span><input class="input" name="site_label" maxlength="60" value="${val('site_label')}" placeholder="Ver oferta"></label>
      <label class="field"><span>Instagram</span><input class="input" name="instagram" value="${a && a.instagram ? '@' + esc(a.instagram) : ''}" placeholder="@perfil"></label>
      <label class="field"><span>WhatsApp (com DDD)</span><input class="input" name="whatsapp" value="${a && a.whatsapp ? esc(a.whatsapp.replace(/^55/, '')) : ''}" placeholder="(73) 99999-0000"></label>
      <div class="field full"><div class="hint">Só os botões preenchidos aparecem. O primeiro da ordem site → Instagram → WhatsApp fica em destaque e é o link do botão dourado do Início. Os links abrem fora do app.</div></div>
      <label class="field full"><span>Aviso no rodapé</span><input class="input" name="footer_notice" maxlength="200" value="${val('footer_notice')}" placeholder="Ex.: Beba com moderação. Venda proibida para menores de 18 anos."></label>
      <label class="field"><span>Onde aparece</span><select class="input" name="placement">${Object.entries(places).map(([k, l]) => `<option value="${k}" ${a && a.placement === k ? 'selected' : ''}>${esc(l)}</option>`).join('')}</select></label>
      <label class="field"><span>Cidade</span><input class="input" name="city" value="${val('city')}" placeholder="Ex.: Itabuna"><div class="hint">Deixe vazio para mostrar em todas as cidades.</div></label>
      <label class="field"><span>Idade mínima</span><input class="input num" name="min_age" type="number" min="18" max="99" value="${val('min_age')}"></label>
      <label class="field"><span>Idade máxima</span><input class="input num" name="max_age" type="number" min="18" max="99" value="${val('max_age')}"></label>
      <label class="field"><span>Começa em</span><input class="input" name="starts_at" type="datetime-local" value="${adLocal(a && a.starts_at)}"></label>
      <label class="field"><span>Termina em</span><input class="input" name="ends_at" type="datetime-local" value="${adLocal(a && a.ends_at)}"></label>
    </div>
    <div class="field mt"><span>Planos que veem</span><div class="row" style="gap:14px;flex-wrap:wrap">${plans.map(p => `<label class="row" style="gap:6px"><input type="checkbox" name="plan_codes" value="${p}" ${!a || (a.plan_codes || []).includes(p) ? 'checked' : ''}> ${p[0].toUpperCase() + p.slice(1)}</label>`).join('')}</div><div class="hint">Gold que ocultou os anúncios no app não vê, mesmo marcado aqui.</div></div>
    <label class="check mt" id="ad-share-row"><span>Botão “Mandar para a pessoa”<small>Só nos Mimos: manda o anúncio na conversa com a conexão</small></span>${sw('ad-share', a ? !!a.share_button : false)}</label>
    <label class="check mt"><span>Selo +18<small>Aparece no canto do anúncio</small></span>${sw('ad-adult', a ? !!a.adult : false)}</label></form>`,
      `<button class="btn" data-close>Cancelar</button><button class="btn primary" id="ad-save">${a ? 'Salvar' : 'Criar'}</button>`);
    const place = $('#ad-form [name=placement]'); const shareRow = () => { $('#ad-share-row').style.display = place.value === 'mimos' ? '' : 'none'; };
    place.onchange = shareRow; shareRow();
    $('#ad-file').onchange = e => {
      const f = e.target.files[0]; secs = null; if (!f) return;
      if (!f.type.startsWith('video/')) { $('#ad-file-hint').textContent = `Imagem: ${f.name}`; return; }
      const v = document.createElement('video'); v.preload = 'metadata';
      const notMp4 = f.type !== 'video/mp4' ? ' Prefira MP4: vídeo .mov do iPhone ou .webm pode não abrir em alguns celulares, e aí o anúncio é pulado.' : '';
      v.onloadedmetadata = () => { secs = Math.ceil(v.duration || 0); URL.revokeObjectURL(v.src); $('#ad-file-hint').textContent = (secs > maxSec ? `Este vídeo tem ${secs} s. Use um de até ${maxSec} s.` : `Vídeo de ${secs} s. Começa sem som no app.`) + notMp4; };
      v.src = URL.createObjectURL(f);
    };
    $('#ad-save').onclick = async () => {
      const src = new FormData($('#ad-form')); const file = $('#ad-file').files[0];
      if (!a && !file) return toast('Envie a imagem ou o vídeo.', 'warn');
      if (file && file.type.startsWith('video/') && (secs == null || secs > maxSec)) return toast(secs == null ? 'Espere o vídeo carregar e tente de novo.' : `Vídeo de até ${maxSec} segundos.`, 'warn');
      const plansOn = src.getAll('plan_codes'); if (!plansOn.length) return toast('Escolha pelo menos um plano.', 'warn');
      const iso = x => x ? new Date(x).toISOString() : '';
      const fd = new FormData();
      ['brand', 'title', 'phrase', 'highlight', 'site_url', 'site_label', 'instagram', 'whatsapp', 'footer_notice', 'placement', 'city', 'min_age', 'max_age'].forEach(k => fd.append(`ad[${k}]`, (src.get(k) || '').trim()));
      fd.append('ad[starts_at]', iso(src.get('starts_at'))); fd.append('ad[ends_at]', iso(src.get('ends_at')));
      fd.append('ad[adult]', $('#ad-adult').checked ? 'true' : 'false');
      fd.append('ad[share_button]', src.get('placement') === 'mimos' && $('#ad-share').checked ? 'true' : 'false');
      plansOn.forEach(p => fd.append('ad[plan_codes][]', p));
      if (file) { fd.append('ad[media]', file); if (file.type.startsWith('video/')) fd.append('ad[video_seconds]', String(secs)); }
      const r = await api(a ? `${ADMIN}/ads/${a.id}` : `${ADMIN}/ads`, { method: a ? 'PATCH' : 'POST', form: fd });
      if (r.ok) { toast((a ? 'Anúncio salvo' : 'Anúncio criado') + (S.demo ? ' (demonstração: nada foi gravado no servidor)' : '')); closeLayers(); this.load(); }
      else toast((r.data && r.data.error) || 'Não foi possível salvar.', 'err');
    };
  }
};

/* ───────── Parceiros e vouchers (item 16 do painel do ADM 2) ─────────
   Parceiros, o que foi retirado e quanto falta pagar. Nasce desligado: os Termos (9.1 e
   9.2) precisam mudar antes. Só o dono liga; só dono e financeiro marcam como pago. */
const VC_TONE = { issued: 'blue', redeemed: 'green', converted: 'amber', returned: 'amber', canceled: '' };
MODULES.vouchers = {
  async render(v) {
    v.innerHTML = `${lede('Parceiros e vouchers', 'A loja parceira vende o produto dela pelo Mimo: quem recebe ganha um QR Code, retira na loja e a loja confirma a entrega na página /loja. Aqui ficam os parceiros, o que foi retirado e quanto falta pagar.', `<button class="btn primary" id="vc-new">${ic('plus')} Novo parceiro</button>`)}<div id="vc-body">${skel(6)}</div>`;
    $('#vc-new').onclick = () => this.partner(); await this.load();
  },
  async load() {
    const r = await api(`${ADMIN}/vouchers`); const b = $('#vc-body');
    if (!r.ok) { b.innerHTML = empty((r.data && r.data.error) || 'Indisponível.'); return; }
    const d = this.d = r.data; const t = d.totals || {}; const parts = d.partners || [];
    b.innerHTML = `<div class="callout ${d.enabled ? '' : 'warn'}">${ic(d.enabled ? 'check' : 'alert')}<div>${d.enabled ? '<b>Vouchers ligados.</b> Mimos de voucher com parceiro ativo e estoque aparecem no app.' : '<b>Vouchers desligados.</b> Antes de ligar, os Termos precisam mudar: o item 9.1 diz que a pessoa não compra o produto ilustrado e o 9.2 que quem recebe fica com 88%. Um advogado deve revisar os Termos, o contrato com o parceiro e a regra de desistência em 7 dias; um contador deve dizer quem emite a nota fiscal.'}</div><button class="btn sm ${d.enabled ? '' : 'primary'}" id="vc-toggle" style="margin-left:auto;flex-shrink:0">${d.enabled ? 'Desligar' : 'Ligar vouchers'}</button></div>`
      + `<div class="grid g3 mt">${kpi({ label: 'Falta pagar aos parceiros', value: brl(t.owed_cents || 0), foot: 'retirados e ainda não pagos' })}${kpi({ label: 'Para retirar', value: brl(t.open_cents || 0), foot: 'valor dos parceiros nos vouchers emitidos' })}${kpi({ label: 'Parceiros', value: fmt(parts.length), foot: `${fmt(parts.filter(p => p.status === 'active').length)} ativos` })}</div>`
      + panel('Parceiros', table([
        { label: 'Parceiro', render: p => `<b>${esc(p.name)}</b><div class="small muted">${[p.kind, p.city, p.contact].filter(Boolean).map(esc).join(' · ') || '—'}</div>` },
        { label: 'Vouchers', render: p => `<span class="small">${fmt(p.counts.issued || 0)} para retirar · ${fmt(p.counts.redeemed || 0)} retirados</span>` },
        { label: 'Falta pagar', num: true, render: p => p.owed_cents ? `<b>${brl(p.owed_cents)}</b>` : '—' },
        { label: 'Situação', render: p => pill(p.status === 'active' ? 'Ativo' : 'Pausado', p.status === 'active' ? 'green' : '') },
        { label: '', render: p => `<div class="row" style="gap:6px;justify-content:flex-end;flex-wrap:wrap"><button class="btn sm" data-ped="${p.id}">Editar</button>${d.can_pay ? `<button class="btn sm" data-acc="${p.id}">${p.has_access ? 'Novo acesso da loja' : 'Acesso da loja'}</button>` : ''}<button class="btn sm" data-codes="${p.id}">Lista de códigos</button>${d.can_pay && p.owed_cents ? `<button class="btn sm primary" data-pay="${p.id}">Marcar como pago</button>` : ''}</div>` }
      ], parts, { emptyText: 'Nenhum parceiro ainda. Comece com um só, por um mês.', stack: true }), { flush: true })
      + panel('Vouchers', table([
        { label: 'Produto', render: x => `<b>${esc(x.product || '—')}</b><div class="small muted">${esc(x.partner || '')} · final ${esc(x.code_tail)}</div>` },
        { label: 'Para', render: x => esc(x.receiver || '—') },
        { label: 'Situação', render: x => pill(x.status_label, VC_TONE[x.status] || '') + (x.partner_paid_at ? ' ' + pill('Pago à loja', 'green') : '') },
        { label: 'Parceiro recebe', num: true, render: x => brl(x.payout_cents) },
        { label: 'Datas', render: x => `<span class="small">emitido ${fdate(x.created_at)}${x.redeemed_at ? ' · retirado ' + fdate(x.redeemed_at) : x.expires_at ? ' · vence ' + fdate(x.expires_at) : ''}</span>` }
      ], d.vouchers || [], { emptyText: 'Nenhum voucher emitido ainda.', stack: true }), { flush: true })
      + `<div class="small muted mt">O mimo de voucher é criado em Mimos → Novo mimo → “O que a pessoa recebe”. Vencido sem uso, vira saldo para quem recebeu ou volta para quem enviou, como escolhido no mimo. No estorno, o voucher a retirar é cancelado; já retirado, não estorna sozinho.</div>`;
    $('#vc-toggle').onclick = () => this.toggle(d.enabled);
    b.onclick = e => {
      const by = k => { const el = e.target.closest(`[data-${k}]`); return el && parts.find(p => String(p.id) === el.dataset[k]); };
      let p;
      if ((p = by('ped'))) return this.partner(p);
      if ((p = by('acc'))) return this.access(p);
      if ((p = by('codes'))) return this.codes(p);
      if ((p = by('pay'))) return this.pay(p);
    };
  },
  async toggle(on) {
    if (on) { if (await send(`${ADMIN}/vouchers/settings`, 'PATCH', { enabled: false }, 'Vouchers desligados')) this.load(); return; }
    const m = modal(`<div class="modal-b"><h3>Ligar os vouchers?</h3><p class="muted">Os mimos de voucher passam a aparecer no app. Só ligue depois de publicar os Termos novos (itens 9.1 e 9.2) revisados por um advogado.</p><label class="check"><span>Os Termos já foram mudados<small>Fica registrado na Auditoria</small></span>${sw('vc-terms', false)}</label></div><div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="vc-on">Ligar</button></div>`);
    $('#vc-on', m).onclick = async () => { if (!$('#vc-terms').checked) return toast('Confirme que os Termos já foram mudados.', 'warn'); if (await send(`${ADMIN}/vouchers/settings`, 'PATCH', { enabled: true, terms_updated: true }, 'Vouchers ligados')) { closeLayers(); this.load(); } };
  },
  partner(p = null) {
    const kinds = (this.d && this.d.kinds) || [];
    drawer(p ? 'Editar parceiro' : 'Novo parceiro', `<form id="vc-form"><div class="form-grid">
      <label class="field full"><span>Nome</span><input class="input" name="name" maxlength="80" value="${esc(p ? p.name : '')}" required></label>
      <label class="field"><span>Tipo</span><select class="input" name="kind">${kinds.map(k => `<option value="${k}" ${p && p.kind === k ? 'selected' : ''}>${k[0].toUpperCase() + k.slice(1)}</option>`).join('')}</select></label>
      <label class="field"><span>Cidade</span><input class="input" name="city" value="${esc(p ? p.city || '' : '')}"></label>
      <label class="field full"><span>Contato</span><input class="input" name="contact" value="${esc(p ? p.contact || '' : '')}" placeholder="Nome e telefone de quem cuida"></label>
      <label class="field"><span>Situação</span><select class="input" name="status"><option value="active" ${!p || p.status === 'active' ? 'selected' : ''}>Ativo</option><option value="paused" ${p && p.status === 'paused' ? 'selected' : ''}>Pausado (os mimos saem do app)</option></select></label>
    </div></form>`, `<button class="btn" data-close>Cancelar</button><button class="btn primary" id="vc-save">${p ? 'Salvar' : 'Cadastrar'}</button>`);
    $('#vc-save').onclick = async () => {
      const partner = Object.fromEntries(new FormData($('#vc-form'))); if (!partner.name.trim()) return toast('Dê um nome ao parceiro.', 'warn');
      if (await send(p ? `${ADMIN}/vouchers/partners/${p.id}` : `${ADMIN}/vouchers/partners`, p ? 'PATCH' : 'POST', { partner }, p ? 'Parceiro salvo' : 'Parceiro cadastrado')) { closeLayers(); this.load(); }
    };
  },
  async access(p) {
    if (p.has_access && !await confirmBox({ title: 'Gerar um acesso novo?', text: 'O código antigo da loja deixa de valer na hora.', okLabel: 'Gerar' })) return;
    const r = await send(`${ADMIN}/vouchers/partners/${p.id}/access`, 'POST', {}, 'Acesso gerado'); if (!r) return;
    modal(`<div class="modal-b"><h3>Acesso da ${esc(p.name)}</h3><p class="muted">Mande para a loja por um canal seguro. Ele aparece só agora.</p><div class="field"><span>Página</span><input class="input" readonly value="${esc(r.url || '')}"></div><div class="field"><span>Código de acesso</span><input class="input" readonly value="${esc(r.access_code || '')}" style="font-size:20px;letter-spacing:.08em"></div></div><div class="modal-f"><button class="btn primary" data-close>Pronto</button></div>`);
    this.load();
  },
  codes(p) {
    const items = ((this.d && this.d.items) || []).filter(i => i.partner_id === p.id && i.codes_source === 'partner_list');
    if (!items.length) return toast('Crie em Mimos um mimo de voucher deste parceiro com “Lista de códigos da loja”.', 'warn');
    const m = modal(`<div class="modal-b"><h3>Lista de códigos · ${esc(p.name)}</h3><label class="field"><span>Mimo</span><select class="input" id="pc-item">${items.map(i => `<option value="${i.id}">${esc(i.name)} (${fmt(i.stock_left || 0)} livres)</option>`).join('')}</select></label><label class="field"><span>Códigos (um por linha)</span><textarea class="input" id="pc-list" rows="8"></textarea></label><div class="small muted">Cada código vai para um voucher só. Quando a lista acaba, o mimo sai do app sozinho. Com códigos da loja, a GeoMatch só sabe que foi usado se a loja confirmar na página /loja.</div></div><div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="pc-go">Adicionar</button></div>`);
    $('#pc-go', m).onclick = async () => { const r = await send(`${ADMIN}/vouchers/partners/${p.id}/codes`, 'POST', { mimo_item_id: +$('#pc-item').value, codes: $('#pc-list').value }, 'Códigos adicionados'); if (r) { closeLayers(); toast(`${fmt(r.added || 0)} novos · ${fmt(r.duplicates || 0)} repetidos`); this.load(); } };
  },
  async pay(p) {
    const ref = await confirmBox({ title: `Marcar ${brl(p.owed_cents)} como pago à ${p.name}?`, text: 'Todos os vouchers retirados e ainda não pagos deste parceiro. Faça o Pix antes e anote a referência.', okLabel: 'Marcar como pago', input: { label: 'Referência do pagamento (ex.: id do Pix)', placeholder: 'E2E…' } });
    if (ref === null) return;
    if (await send(`${ADMIN}/vouchers/partners/${p.id}/pay`, 'POST', { reference: ref }, 'Parceiro marcado como pago')) this.load();
  }
};
