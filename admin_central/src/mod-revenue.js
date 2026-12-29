/* ═══════════ RECEITA: Receita · Mimos · Carteira · Planos ═══════════ */

/* ── Receita ── */
MODULES.revenue = {
  async render(v) {
    const [r, perf] = await Promise.all([get(`${ADMIN}/revenue`), get(`${ADMIN}/performance`)]);
    if (!r) { v.innerHTML = empty('Não foi possível carregar a receita.'); return; }
    const src = r.by_source_30d || {}; const tot = (src.subscriptions_cents || 0) + (src.mimo_fees_cents || 0) + (src.avulso_cents || 0);
    const mimoShare = tot ? src.mimo_fees_cents / tot * 100 : 0;
    v.innerHTML = `${lede(`MRR de ${brlK(r.mrr_cents)} e ${pct(mimoShare, 0)} da receita já vem dos mimos.`, 'Três motores: assinaturas (Plus e Gold), taxa de 8% sobre mimos e compras avulsas. A receita de mimos cresce sem depender de paywall, e não cobra de quem recebe.')}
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
  fees() { const s = this.data.settings || {}; return ((s.platform_fee_pct ?? 8) + (s.gateway_fee_pct ?? 4)) / 100; },
  show() { const b = $('#mx-body'); if (!b) return; ({ catalog: () => this.catalog(b), perf: () => this.perf(b), tx: () => this.tx(b), rules: () => this.rules(b) })[this.tab](); },

  /* Catálogo */
  catalog(b) {
    const cats = this.data.categories; const all = cats.flatMap(c => c.items);
    const active = all.filter(i => i.active !== false);
    const prices = active.flatMap(i => i.tiers.map(t => t.price_cents));
    b.innerHTML = `
      <div class="grid g4">${kpi({ label: 'Mimos no catálogo', value: fmt(all.length), foot: `${fmt(active.length)} visíveis no app · ${fmt(cats.length)} categorias` })}${kpi({ label: 'Opções de preço', value: fmt(active.length * 3), foot: 'Simples · Especial · Premium' })}${kpi({ label: 'Faixa de preço', value: prices.length ? brl(Math.min(...prices)) : '—', foot: prices.length ? 'até ' + brl(Math.max(...prices)) : '' })}${kpi({ label: 'Quem recebe fica com', value: pct((1 - this.fees()) * 100, 0), foot: `GeoMatch ${this.data.settings.platform_fee_pct ?? 8}% · Mercado Pago ${this.data.settings.gateway_fee_pct ?? 4}%` })}</div>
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
  card(i) { const st = i.stats || {}; return `<article class="mimo${i.active === false ? ' off' : ''}" data-id="${i.id}" tabindex="0"><div class="mimo-top"><span class="mimo-ico">${esc(i.icon || '🎁')}</span><div style="flex:1"><b>${esc(i.name)}${i.featured ? ' <span class="pill gold" style="font-size:10px;padding:0 6px;vertical-align:1px">Em alta</span>' : ''}</b><small>${fmt(st.sent_30d || 0)} enviados · ${brlK(st.gmv_30d_cents || 0)} em 30 dias</small></div>${sw('t' + i.id, i.active !== false, `data-toggle="${i.id}" aria-label="Mostrar ${esc(i.name)} no app"`)}</div><div class="tiers">${i.tiers.map(t => `<div class="tier"><small title="${esc(t.label)}">${esc(t.label || TIER_NAMES[t.key])}</small><b>${brl(t.price_cents)}</b></div>`).join('')}</div></article>`; },
  findItem(id) { for (const c of this.data.categories) { const i = c.items.find(x => x.id === id); if (i) return Object.assign(i, { category_id: c.id }); } return null; },
  async moveCat(id, dir) { const cs = this.data.categories; const i = cs.findIndex(c => c.id === id); const j = i + dir; if (j < 0 || j >= cs.length) return; [cs[i], cs[j]] = [cs[j], cs[i]]; cs.forEach((c, k) => c.position = k + 1); this.paintList(); await send(`${ADMIN}/mimos/reorder`, 'PATCH', { categories: cs.map(c => c.id) }, 'Ordem das categorias salva'); },

  edit(item, catId) {
    const isNew = !item; const cats = this.data.categories;
    const it = item ? JSON.parse(JSON.stringify(item)) : { name: '', icon: '🎁', description: '', active: true, featured: false, category_id: catId || (this.cat !== 'all' ? +this.cat : cats[0] && cats[0].id), tiers: ['simples', 'especial', 'premium'].map(k => ({ key: k, name: TIER_NAMES[k], label: '', price_cents: 0 })) };
    const fee = this.fees();
    const d = drawer(isNew ? 'Novo mimo' : 'Editar mimo', `<div class="grid g-1-2" style="grid-template-columns:minmax(0,1.2fr) 300px;gap:24px;align-items:start" id="mx-ed">
      <form id="mx-form" class="stack" style="gap:0">
        <div class="form-grid">
          <label class="field"><span>Nome</span><input class="input" name="name" value="${esc(it.name)}" maxlength="40" required></label>
          <label class="field"><span>Ícone (emoji)</span><input class="input" name="icon" value="${esc(it.icon)}" maxlength="4" style="font-size:20px"></label>
          <label class="field full"><span>Categoria</span><select class="input" name="category_id">${cats.map(c => `<option value="${c.id}" ${c.id == it.category_id ? 'selected' : ''}>${esc(c.icon)} ${esc(c.name)}</option>`).join('')}</select></label>
          <label class="field full"><span>Descrição curta (opcional)</span><input class="input" name="description" value="${esc(it.description || '')}" maxlength="80" placeholder="Aparece em “Como funcionam os Mimos?”"></label>
        </div>
        <div class="sec-title">Níveis e preços</div>
        <div class="stack" style="gap:10px">${it.tiers.map((t, k) => `<div class="panel" style="padding:12px 14px;box-shadow:none"><div class="row between" style="margin-bottom:8px"><b>${TIER_NAMES[t.key] || t.name}</b><span class="small muted" data-recv="${k}"></span></div><div class="form-grid"><label class="field" style="margin:0"><span>O que é</span><input class="input sm" name="label${k}" value="${esc(t.label || '')}" placeholder="${k === 0 ? 'ex.: coco gelado' : k === 1 ? 'ex.: coco grande' : 'ex.: garrafa 1L'}" maxlength="40"></label><label class="field" style="margin:0"><span>Preço (R$)</span><input class="input sm num" name="price${k}" value="${moneyIn(t.price_cents)}" inputmode="decimal"></label></div></div>`).join('')}</div>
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
    const read = () => { const fd = new FormData(f); return { name: fd.get('name').trim(), icon: fd.get('icon').trim() || '🎁', category_id: +fd.get('category_id'), description: fd.get('description').trim(), active: $('#mx-active').checked, featured: $('#mx-featured').checked, tiers: it.tiers.map((t, k) => ({ key: t.key, name: TIER_NAMES[t.key] || t.name, label: fd.get('label' + k).trim(), price_cents: parseMoney(fd.get('price' + k)) })) }; };
    const paint = () => {
      const x = read(); const c = cats.find(z => z.id === x.category_id) || {};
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
      const x = read(); const r = isNew ? await send(`${ADMIN}/mimos/items`, 'POST', { item: x }, 'Mimo criado') : await send(`${ADMIN}/mimos/items/${it.id}`, 'PATCH', { item: x }, 'Mimo atualizado');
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
    const cats = this.data.categories; const sample = () => { const cid = $('#bk-cat').value; const p = +$('#bk-pct').value || 0; const r90 = $('#bk-90').checked; const its = cats.filter(c => !cid || c.id == cid).flatMap(c => c.items).slice(0, 4); return its.map(i => { const t = i.tiers[1]; let nv = Math.round(t.price_cents * (1 + p / 100)); if (r90) nv = Math.max(90, Math.round(nv / 100) * 100 - 10); return `<div class="row between small" style="padding:6px 0;border-top:1px solid var(--line-2)"><span>${esc(i.icon)} ${esc(i.name)} · Especial</span><span class="num">${brl(t.price_cents)} → <b>${brl(nv)}</b></span></div>`; }).join(''); };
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
      <div class="grid g4">${kpi({ label: 'Volume enviado (GMV)', value: brlK(k.gmv_cents), foot: delta(k.gmv_cents, k.gmv_prev_cents) + ' vs. período anterior', hero: true })}${kpi({ label: 'Mimos enviados', value: fmt(k.count), foot: delta(k.count, k.count_prev) })}${kpi({ label: 'Ticket médio', value: brl(k.avg_ticket_cents) })}${kpi({ label: 'Receita GeoMatch (8%)', value: brlK(k.platform_revenue_cents), foot: 'Taxa da plataforma' })}</div>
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
      <div class="grid g2">${kpi({ label: 'Valor pago', value: brl(t.amount_cents) })}${kpi({ label: 'Quem recebe fica com', value: brl(Math.round(t.amount_cents * (1 - fee))) })}</div>
      <div class="panel mt" style="padding:16px">${[['Mimo', `${esc(t.label || '')}${t.tier ? ' (' + TIER_NAMES[t.tier] + ')' : ''}`], ['Enviado por', esc(t.sender.name) + ' · ' + esc(t.sender.email || '')], ['Recebido por', t.receiver ? esc(t.receiver.name) + ' · ' + esc(t.receiver.email || '') : esc(t.receiver_phone) + ' (convite por celular)'], ['Pagamento', esc(MX_METHOD[t.method] || t.method)], ['Taxa GeoMatch', brl(Math.round(t.amount_cents * (s.platform_fee_pct ?? 8) / 100))], ['Taxa Mercado Pago', brl(Math.round(t.amount_cents * (s.gateway_fee_pct ?? 4) / 100))], ['Cidade', esc(t.city || '—')]].map(([a, b]) => `<div class="row between" style="padding:7px 0;border-top:1px solid var(--line-2)"><span class="muted">${a}</span><span style="text-align:right">${b}</span></div>`).join('')}</div>`,
      t.status !== 'refunded' && t.status !== 'pending_payment' ? `<button class="btn danger" id="tx-refund">Estornar para quem enviou</button>` : '');
    const rf = $('#tx-refund'); if (rf) rf.onclick = async () => { const reason = await confirmBox({ title: 'Estornar este mimo?', text: 'Pago com Pix ou cartão: o Mercado Pago devolve para quem enviou. Pago com saldo: volta para o saldo da carteira. O valor sai do saldo de quem recebeu; se já foi sacado, a diferença vira pendência na conciliação.', okLabel: 'Estornar', danger: true, input: { label: 'Motivo', options: ['Pedido de quem enviou', 'Fraude ou golpe', 'Conta de quem recebeu banida', 'Erro de cobrança', 'Outro'] } }); if (!reason) return; const r = await send(`${ADMIN}/mimos/transactions/${t.id}/refund`, 'POST', { reason }, 'Mimo estornado'); if (r) { closeLayers(); reload(); } };
  },

  /* Regras */
  rules(b) {
    const s = Object.assign({}, this.data.settings);
    const ex = () => { const v = 5000; const pf = +$('#rs-pf').value || 0, gw = +$('#rs-gw').value || 0; return `Num mimo de <b>${brl(v)}</b>: GeoMatch fica com <b>${brl(v * pf / 100)}</b>, Mercado Pago com <b>${brl(v * gw / 100)}</b> e quem recebe com <b>${brl(v * (1 - (pf + gw) / 100))}</b>.`; };
    b.innerHTML = `<div class="grid g2">
      ${panel('Taxas', `<div class="form-grid"><label class="field"><span>Taxa GeoMatch (%)</span><input id="rs-pf" class="input num" type="number" step="0.5" min="0" max="30" value="${s.platform_fee_pct ?? 8}"></label><label class="field"><span>Taxa Mercado Pago (%)</span><input id="rs-gw" class="input num" type="number" step="0.01" min="0" max="15" value="${s.gateway_fee_pct ?? 4}"><div class="hint">Repasse do custo do gateway.</div></label></div><div class="callout" id="rs-ex">${ic('info')}<div>${ex()}</div></div>`)}
      ${panel('Mimo personalizado', `<label class="check" style="margin-bottom:12px"><span>Permitir mimo personalizado<small>A pessoa escreve o que é e escolhe o valor.</small></span>${sw('rs-custom', s.custom_enabled)}</label><div class="form-grid"><label class="field"><span>Valor mínimo (R$)</span><input id="rs-cmin" class="input num" value="${moneyIn(s.custom_min_cents || 0)}" inputmode="decimal"></label><label class="field"><span>Valor máximo (R$)</span><input id="rs-cmax" class="input num" value="${moneyIn(s.custom_max_cents || 0)}" inputmode="decimal"></label></div>`)}
      ${panel('Mimo por celular (quem ainda não tem conta)', `<label class="check" style="margin-bottom:12px"><span>Permitir enviar para um número de celular<small>Quem recebe ganha um convite para criar conta e resgatar.</small></span>${sw('rs-phone', s.phone_gift_enabled)}</label><label class="field"><span>Prazo para resgatar (dias)</span><input id="rs-claim" class="input num" type="number" min="1" max="180" value="${s.gift_claim_days ?? 30}"><div class="hint">O resgate e a devolução dos convites ainda não existem no app: enquanto isso, o envio para celular fica desligado mesmo com esta chave ligada.</div></label>`)}
      ${panel('Carteira e proteção contra fraude', `<div class="form-grid"><label class="field"><span>Saque mínimo (R$)</span><input id="rs-wmin" class="input num" value="${moneyIn(s.min_withdrawal_cents || 0)}" inputmode="decimal"></label><label class="field"><span>Depósito mínimo (R$)</span><input id="rs-dmin" class="input num" value="${moneyIn(s.min_deposit_cents || 0)}" inputmode="decimal"></label><label class="field full"><span>Limite de envio por pessoa por dia (R$)</span><input id="rs-limit" class="input num" value="${moneyIn(s.daily_send_limit_cents || 0)}" inputmode="decimal"><div class="hint">Trava contra cartão roubado e lavagem.</div></label></div><label class="check"><span>Exigir verificação de identidade para sacar<small>Recomendado. Sem isso, o Pix pode sair para conta de terceiro.</small></span>${sw('rs-kyc', s.kyc_required_to_withdraw)}</label><label class="check mt" style="margin-top:8px"><span>Botão "Agradecer" para quem recebe</span>${sw('rs-thanks', s.thanks_enabled !== false)}</label>`)}
    </div><div class="row mt" style="justify-content:flex-end"><button id="rs-save" class="btn primary">Salvar regras</button></div>`;
    ['rs-pf', 'rs-gw'].forEach(i => $('#' + i).addEventListener('input', () => $('#rs-ex div').innerHTML = ex()));
    $('#rs-save').onclick = async () => {
      const body = { platform_fee_pct: +$('#rs-pf').value, gateway_fee_pct: +$('#rs-gw').value, custom_enabled: $('#rs-custom').checked, custom_min_cents: parseMoney($('#rs-cmin').value), custom_max_cents: parseMoney($('#rs-cmax').value), phone_gift_enabled: $('#rs-phone').checked, gift_claim_days: +$('#rs-claim').value, min_withdrawal_cents: parseMoney($('#rs-wmin').value), min_deposit_cents: parseMoney($('#rs-dmin').value), daily_send_limit_cents: parseMoney($('#rs-limit').value), kyc_required_to_withdraw: $('#rs-kyc').checked, thanks_enabled: $('#rs-thanks').checked };
      if (body.custom_min_cents >= body.custom_max_cents) return toast('O mínimo do mimo personalizado precisa ser menor que o máximo.', 'warn');
      if (body.platform_fee_pct !== (s.platform_fee_pct ?? 8)) { const ok = await confirmBox({ title: 'Mudar a taxa da plataforma?', text: `De ${s.platform_fee_pct ?? 8}% para ${body.platform_fee_pct}%. Vale para os próximos mimos. Atualize também os Termos de Uso e a tela "Como funcionam os Mimos?".`, okLabel: 'Mudar taxa' }); if (!ok) return; }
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
const PLAN_FEATURES = [['unlimited_map', 'Interação ilimitada no mapa'], ['see_who_liked', 'Ver quem curtiu você'], ['see_my_likes', 'Ver quem você curtiu'], ['unlimited_messages', 'Mensagens ilimitadas'], ['has_incognito', 'Modo oculto'], ['hide_age', 'Esconder minha idade'], ['explore_cities', 'Explorar outras cidades'], ['rewind', 'Voltar perfil não curtido'], ['has_boost', 'Boost']];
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
        <tr><td>Curtidas por dia</td>${plans.map(p => `<td class="num" style="text-align:center">${p.max_likes_per_day ? fmt(p.max_likes_per_day) : 'Ilimitado'}</td>`).join('')}</tr>
        ${PLAN_FEATURES.map(([k, l]) => `<tr><td>${l}</td>${plans.map(p => `<td style="text-align:center">${planHas(p, k) ? `<span style="color:var(--green)">${ic('check')}</span>` : '<span class="faint">—</span>'}</td>`).join('')}</tr>`).join('')}
        <tr><td></td>${plans.map(p => `<td style="text-align:center"><button class="btn sm" data-edit="${p.id}">${ic('edit')} Editar</button></td>`).join('')}</tr>
      </tbody></table></div>`, { cls: 'mt', flush: true })}
      <div class="callout mt">${ic('info')}<div><b>Os textos da tela /plans do app</b> vêm destes recursos. Se o backend ainda não guarda os recursos novos (ver quem curtiu, esconder idade, explorar cidades, voltar perfil…), eles são enviados no campo <code>features</code> e o backend precisa salvar. Veja API_BACKEND.md.</div></div>`;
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
      <label class="field"><span>Curtidas por dia</span><input class="input num" name="max_likes_per_day" type="number" min="0" value="${p.max_likes_per_day ?? 0}"><div class="hint">0 = ilimitado</div></label>
    </div>
    <div class="sec-title">O que o plano libera</div><div class="stack" style="gap:8px">${PLAN_FEATURES.map(([k, l]) => `<label class="check">${l}${sw('pf-' + k, planHas(p, k))}</label>`).join('')}</div>
    <div class="sec-title">Exibição</div><div class="stack" style="gap:8px"><label class="check"><span>Plano ativo<small>Inativo some da tela de planos; assinantes atuais continuam.</small></span>${sw('pf-active', p.active)}</label><label class="check"><span>Selo "Recomendado"</span>${sw('pf-rec', p.is_recommended)}</label></div></form>`,
      `<button class="btn" data-close>Cancelar</button><button class="btn primary" id="pl-save">${isNew ? 'Criar plano' : 'Salvar'}</button>`);
    $('#pl-save').onclick = async () => {
      const fd = new FormData($('#pl-form')); const feats = {}; PLAN_FEATURES.forEach(([k]) => { feats[k] = $('#pf-' + k).checked; });
      const dd = +fd.get('duration_days') || 30;
      const body = { plan: { code: fd.get('code').trim(), name: fd.get('name').trim(), description: fd.get('description').trim(), price_cents: parseMoney(fd.get('price')), price_currency: 'BRL', duration_days: dd, duration_months: Math.max(1, Math.round(dd / 30)), max_likes_per_day: +fd.get('max_likes_per_day') || 0, has_boost: feats.has_boost, has_incognito: feats.has_incognito, active: $('#pf-active').checked, is_recommended: $('#pf-rec').checked, features: feats } };
      if (!body.plan.name || !body.plan.code) return toast('Preencha nome e código.', 'warn');
      if (!isNew && body.plan.price_cents !== p.price_cents) { const ok = await confirmBox({ title: 'Mudar o preço?', text: `De ${brl(p.price_cents)} para ${brl(body.plan.price_cents)}. Vale para novas assinaturas.`, okLabel: 'Mudar preço' }); if (!ok) return; }
      const r = isNew ? await send(`${ADMIN}/plans`, 'POST', body, 'Plano criado') : await send(`${ADMIN}/plans/${p.id}`, 'PATCH', body, 'Plano salvo');
      if (r) { closeLayers(); this.render($('#view')); }
    };
  }
};
