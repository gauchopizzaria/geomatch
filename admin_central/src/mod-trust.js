/* ═══════════ CONFIANÇA: Verificação · Denúncias · Stories · Segurança ═══════════ */
const KYC_REASON = { no_face_in_selfie: 'Rosto não aparece na selfie', explicit_content: 'Conteúdo impróprio', name_not_found_in_document: 'Nome não bate com o documento', face_mismatch: 'Rosto diferente do documento', api_error: 'Erro na análise automática', no_face_detected: 'Rosto não detectado', name_not_found_in_photo: 'Nome não encontrado' };
const AI_ST = { approved: ['IA aprovou', 'green', 'var(--green)'], rejected: ['IA recusou', 'red', 'var(--red)'], manual_review: ['IA pede revisão', 'amber', 'var(--amber)'], error: ['Erro na IA', 'red', 'var(--red)'] };

MODULES.kyc = {
  tab: 'pending',
  async render(v) {
    const d = await get(`${ADMIN}/moderation`); this.d = d || { pending: [], verified: [], rejected: [] };
    v.innerHTML = `${lede(`${fmt(this.d.pending.length)} pessoas esperando verificação.`, 'Perfil verificado é o selo de confiança do GeoMatch. A IA faz a primeira leitura; aqui você decide os casos em dúvida comparando documento e selfie.')}
      <div class="tabs" id="ky-tabs">${[['pending', 'Pendentes', this.d.pending.length], ['verified', 'Verificados', this.d.verified.length], ['rejected', 'Recusados', this.d.rejected.length]].map(([k, l, n]) => `<button data-t="${k}" class="${this.tab === k ? 'on' : ''}">${l} <span class="pill">${fmt(n)}</span></button>`).join('')}</div>
      <div id="ky-list"></div>`;
    $('#ky-tabs').onclick = e => { const b = e.target.closest('button'); if (!b) return; this.tab = b.dataset.t; $$('#ky-tabs button').forEach(x => x.classList.toggle('on', x === b)); this.paint(); };
    this.paint();
  },
  paint() {
    const list = this.d[this.tab] || []; const box = $('#ky-list');
    if (!list.length) { box.innerHTML = panel('', empty(this.tab === 'pending' ? 'Nenhuma verificação pendente' : 'Nada por aqui', this.tab === 'pending' ? 'Fila zerada.' : '')); return; }
    const img = (src, lbl) => `<figure><figcaption>${lbl}</figcaption>${src ? `<img src="${esc(src)}" alt="${lbl}" data-zoom="${esc(src)}">` : `<div class="ph">Não enviado</div>`}</figure>`;
    box.innerHTML = `<div class="kyc-grid">${list.map(u => { const [al, at, ac] = AI_ST[u.ai_moderation_status] || ['IA pendente', '', 'var(--faint)']; const sc = u.ai_moderation_score != null ? Math.round(u.ai_moderation_score * 100) : null; return `<article class="panel kyc" id="ky-${u.id}">
      <div class="row" style="flex-wrap:nowrap;gap:12px"><div class="score-ring" style="--p:${sc || 0};--c:${ac}" title="Confiança da IA"><span>${sc == null ? '—' : sc}</span></div><div style="flex:1"><b>${esc(u.name)}</b><div class="small muted">${esc(u.email)} · ${fdate(u.created_at)}</div><div class="row" style="margin-top:6px">${pill(al, at)}${u.ai_moderation_details && u.ai_moderation_details.reason ? pill(KYC_REASON[u.ai_moderation_details.reason] || u.ai_moderation_details.reason, 'red') : ''}</div></div></div>
      ${this.tab === 'verified' ? `<div class="kyc-docs" style="grid-template-columns:1fr 2fr">${img(u.avatar_url, 'Foto de perfil')}</div>` : `<div class="kyc-docs">${img(u.document_front_url, 'Frente')}${img(u.document_back_url, 'Verso')}${img(u.selfie_with_document_url, 'Selfie')}</div>`}
      <div class="row">${this.tab === 'pending' ? `<button class="btn sm ok" data-a="verify_user" data-id="${u.id}">${ic('check')} Aprovar</button><button class="btn sm" data-a="reject_photo" data-id="${u.id}">Recusar</button>` : ''}${this.tab === 'rejected' ? `<button class="btn sm" data-a="undo_rejection" data-id="${u.id}">Desfazer recusa</button>` : ''}<button class="btn sm" data-a="reanalyze" data-id="${u.id}">${ic('refresh')} Reanalisar com IA</button><button class="btn sm danger" data-a="ban_user" data-id="${u.id}" style="margin-left:auto">Banir</button></div>
    </article>`; }).join('')}</div>`;
    box.onclick = async e => {
      const z = e.target.closest('[data-zoom]'); if (z) { modal(`<div class="modal-b"><img src="${esc(z.dataset.zoom)}" alt="" style="width:100%;border-radius:12px"></div><div class="modal-f"><button class="btn" data-close>Fechar</button></div>`, true); return; }
      const b = e.target.closest('[data-a]'); if (!b) return; const id = b.dataset.id, a = b.dataset.a;
      let body = null;
      if (a === 'reject_photo') { const r = await confirmBox({ title: 'Recusar verificação?', text: 'A pessoa recebe o motivo e pode reenviar.', okLabel: 'Recusar', danger: true, input: { label: 'Motivo', options: Object.values(KYC_REASON).slice(0, 4).concat(['Documento ilegível', 'Outro']) } }); if (!r) return; body = { reason: r }; }
      if (a === 'ban_user') { const reason = await banPrompt(); if (!reason) return; body = Object.assign({}, body || {}, { reason }); }
      const r = a === 'reanalyze' ? await send(`${ADMIN}/moderation/${id}/reanalyze`, 'POST', null, 'Enviado para nova análise da IA') : await send(`${ADMIN}/moderation/${id}/${a}`, 'PATCH', body, { verify_user: 'Perfil verificado', reject_photo: 'Verificação recusada', undo_rejection: 'Recusa desfeita: a pessoa pode reenviar', ban_user: 'Conta banida' }[a]);
      if (r && a !== 'reanalyze') { const card = $('#ky-' + id); if (card) card.remove(); ['pending', 'verified', 'rejected'].forEach(k => this.d[k] = this.d[k].filter(u => u.id != id)); refreshCounts(); if (!$('#ky-list .kyc')) this.paint(); }
    };
  }
};

const RPT_CAT = { harassment: ['Assédio', '#B8291F'], fake_profile: ['Perfil falso', '#C8643B'], spam: ['Spam', '#B7791F'], inappropriate_content: ['Conteúdo impróprio', '#A07ACB'], underage: ['Menor de idade', '#C25B7A'], scam: ['Golpe', '#8A2A1A'], other: ['Outros', '#7A756E'] };
MODULES.reports = {
  f: { status: 'pending', category: '' }, page: 1,
  async render(v) {
    v.innerHTML = `${lede('Denúncias', 'Assédio, golpe e menor de idade vêm primeiro. Meta: toda denúncia respondida em até 12 horas.')}<div id="rp-top">${skel(3)}</div>
      <section class="panel mt"><div class="toolbar">${seg('rp-st', [['pending', 'Pendentes'], ['resolved', 'Resolvidas'], ['', 'Todas']], this.f.status)}<select id="rp-cat" class="input sm"><option value="">Todas as categorias</option>${Object.entries(RPT_CAT).map(([k, [l]]) => `<option value="${k}" ${this.f.category === k ? 'selected' : ''}>${l}</option>`).join('')}</select></div><div id="rp-tbl">${skel(8)}</div></section>`;
    bindSeg('rp-st', s => { this.f.status = s; this.load(1); });
    $('#rp-cat').onchange = e => { this.f.category = e.target.value; this.load(1); };
    bindPager($('#rp-tbl'), p => this.load(p));
    await this.load(this.page);
  },
  async load(p = 1) {
    this.page = p; const d = await get(`${ADMIN}/reports?page=${p}&${qs(this.f)}`); if (!d) { $('#rp-tbl').innerHTML = empty('Não foi possível carregar.'); return; }
    const bc = d.by_category || {}; const st = d.stats || {};
    $('#rp-top').innerHTML = `<div class="grid g4">${kpi({ label: 'Pendentes', value: `<span style="color:var(--red)">${fmt(st.pending)}</span>` })}${kpi({ label: 'Resolvidas', value: fmt(st.resolved) })}${kpi({ label: 'Contas banidas', value: fmt(st.banned) })}${kpi({ label: 'Tempo de resposta', value: st.median_response_hours != null ? fmt1(st.median_response_hours) + ' h' : '—', foot: 'Mediana · meta 12 h' })}</div>
      <div class="chips mt">${Object.entries(RPT_CAT).map(([k, [l, c]]) => `<button class="chip ${this.f.category === k ? 'on' : ''}" data-cat="${k}"><span class="dot" style="background:${c};margin-right:6px"></span>${l}<span class="c">${fmt(bc[k] || 0)}</span></button>`).join('')}</div>`;
    $('#rp-top').onclick = e => { const c = e.target.closest('[data-cat]'); if (!c) return; this.f.category = this.f.category === c.dataset.cat ? '' : c.dataset.cat; $('#rp-cat').value = this.f.category; this.load(1); };
    const rows = d.reports || []; this.rows = rows;
    const urgent = r => ['underage', 'scam', 'harassment'].includes(r.category) && !r.resolved;
    $('#rp-tbl').innerHTML = table([
      { label: '', render: r => urgent(r) ? `<span title="Prioridade" style="color:var(--red)">${ic('alert')}</span>` : '' },
      { label: 'Categoria', render: r => { const [l, c] = RPT_CAT[r.category] || [r.category, '#999']; return `<span class="pill" style="color:${c};background:${c}18;border-color:transparent">${l}</span>`; } },
      { label: 'Denunciado', render: r => r.reported ? `<b>${esc(r.reported.name)}</b>${r.reported.reports_count > 1 ? `<div class="small" style="color:var(--red)">${fmt(r.reported.reports_count)} denúncias</div>` : ''}` : '<span class="muted">—</span>' },
      { label: 'Relato', render: r => `<span class="small">${esc((r.description || '').slice(0, 90))}${(r.description || '').length > 90 ? '…' : ''}</span>${r.photos ? ` ${pill(r.photos + ' print' + (r.photos > 1 ? 's' : ''), 'blue')}` : ''}` },
      { label: 'Quem denunciou', render: r => r.reporter ? esc(r.reporter.name) : '—' },
      { label: 'Quando', render: r => `<span class="small">${ago(r.created_at)}</span>` },
      { label: 'Status', render: r => r.resolved ? pill('Resolvida', 'green') : pill('Pendente', 'red') }
    ], rows, { onRow: true, emptyText: 'Nenhuma denúncia com esses filtros.', stack: true }) + pager(d.pagination);
    bindRows($('#rp-tbl'), rows, r => this.detail(r));
  },
  detail(r) {
    const [l, c] = RPT_CAT[r.category] || [r.category, '#999'];
    drawer(`Denúncia #${r.id}`, `<div class="row" style="margin-bottom:14px"><span class="pill" style="color:${c};background:${c}18;border-color:transparent">${l}</span>${r.resolved ? pill('Resolvida', 'green') : pill('Pendente', 'red')}<span class="small muted">${fdt(r.created_at)}</span></div>
      <div class="panel" style="padding:16px"><div class="small muted" style="margin-bottom:6px">Relato</div><div style="font-size:15px">${esc(r.description || 'Sem descrição.')}</div>${r.photos ? `<div class="small muted mt">${fmt(r.photos)} print(s) anexado(s): abra no perfil para ver.</div>` : ''}</div>
      <div class="grid g2 mt">
        <div class="panel" style="padding:14px"><div class="small muted">Denunciado</div>${r.reported ? `<div class="cell-user mt" style="margin-top:8px">${avatar(r.reported, 36)}<div><b>${esc(r.reported.name)}</b><small>${esc(r.reported.email || '')}</small></div></div><div class="small mt" style="margin-top:8px">${fmt(r.reported.reports_count || 1)} denúncia(s) no total ${r.reported.banned ? pill('Já banido', 'red') : ''}</div><div class="row mt" style="margin-top:10px"><button class="btn sm" id="rd-open">Ver conta</button></div>` : '<div class="muted small mt">Não informado pelo backend.</div>'}</div>
        <div class="panel" style="padding:14px"><div class="small muted">Quem denunciou</div>${r.reporter ? `<div class="cell-user mt" style="margin-top:8px">${avatar(r.reporter, 36)}<div><b>${esc(r.reporter.name)}</b><small>${esc(r.reporter.email || '')}</small></div></div>` : '—'}</div>
      </div>
      ${r.category === 'underage' ? `<div class="callout warn mt">${ic('alert')}<div><b>Possível menor de idade.</b> Suspenda a conta até confirmar a idade pelo documento. É obrigação legal (ECA) e regra das lojas de apps.</div></div>` : ''}
      ${r.category === 'scam' ? `<div class="callout warn mt">${ic('alert')}<div><b>Golpe.</b> Confira se a conta denunciada tem saques pendentes na Carteira e segure antes de pagar.</div></div>` : ''}`,
      `${r.reported && !r.reported.banned ? `<button class="btn danger" id="rd-ban">Banir denunciado e resolver</button>` : ''}<button class="btn ${r.resolved ? '' : 'primary'}" id="rd-res">${r.resolved ? 'Reabrir' : 'Marcar como resolvida'}</button>`);
    $('#rd-res').onclick = async () => { const x = await send(`${ADMIN}/reports/${r.id}/resolve`, 'PATCH', null, r.resolved ? 'Denúncia reaberta' : 'Denúncia resolvida'); if (x) { closeLayers(); refreshCounts(); this.load(this.page); } };
    const bb = $('#rd-ban'); if (bb) bb.onclick = async () => { if (!await confirmBox({ title: `Banir ${r.reported.name}?`, text: 'A conta perde o acesso e a denúncia é marcada como resolvida.', okLabel: 'Banir e resolver', danger: true })) return; const a = await send(`${ADMIN}/users/${r.reported.id}/ban`, 'PATCH', null, 'Conta banida'); if (a && !r.resolved) await send(`${ADMIN}/reports/${r.id}/resolve`, 'PATCH', null, 'Denúncia resolvida'); closeLayers(); refreshCounts(); this.load(this.page); };
    const op = $('#rd-open'); if (op) op.onclick = () => { closeLayers(); setTimeout(() => openUser(r.reported), 240); };
  }
};

/* Item 11: fila do filtro de fotos (Amazon Rekognition). Nota alta é barrada sozinha;
   a média espera aqui. Foto nova só aparece no app depois de liberada. */
MODULES.photos = {
  f: 'pending',
  async render(v) {
    v.innerHTML = `${lede('Fotos', 'A Amazon dá uma nota de certeza de nudez. Nota média fica aqui para você decidir; a foto nova só aparece no app depois de liberada.', seg('ph-f', [['pending', 'Na fila'], ['waiting', 'Esperando a Amazon'], ['blocked', 'Barradas'], ['approved', 'Liberadas']], this.f))}<div id="ph-body">${skel(6)}</div>`;
    bindSeg('ph-f', x => { this.f = x; this.load(); }); await this.load();
  },
  filterPanel(f) {
    const state = f.enabled ? pill('Ligado', 'green') : !f.table ? pill('Falta o SQL da tabela', 'amber') : !f.configured ? pill('Faltam as chaves da Amazon', 'amber') : pill('Desligado', '');
    const can = f.owner && f.table && f.configured;
    return panel('Filtro de fotos', `<div class="stack" style="gap:10px">
      <div class="row" style="gap:10px;flex-wrap:wrap">${state}<span class="small muted">Até ${f.review_min - 1}: aparece na hora · ${f.review_min} a ${f.block_min - 1}: vem para esta fila · ${f.block_min}+: barrada, e a pessoa recebe o motivo</span></div>
      ${f.owner ? `<div class="row" style="gap:10px;flex-wrap:wrap;align-items:end"><label class="field" style="margin:0"><span>Fila a partir de</span><input id="ph-rmin" class="input sm" type="number" min="1" max="99" value="${f.review_min}"></label><label class="field" style="margin:0"><span>Barrar a partir de</span><input id="ph-bmin" class="input sm" type="number" min="2" max="100" value="${f.block_min}"></label><button class="btn sm" id="ph-save">Salvar notas</button><button class="btn sm ${f.switched_on ? 'danger' : 'primary'}" id="ph-toggle" ${can || f.switched_on ? '' : 'disabled'}>${f.switched_on ? 'Desligar o filtro' : 'Ligar o filtro'}</button></div>` : '<div class="small muted">Só o dono liga, desliga e muda as notas.</div>'}
      ${f.enabled ? '' : `<div class="callout">${ic('info')}<div><b>Antes de ligar:</b> a Política de Privacidade precisa citar a Amazon como empresa que recebe as fotos para conferência.</div></div>`}
    </div>`, { id: 'phf' });
  },
  async load() {
    const d = await get(`${ADMIN}/photos?${qs({ status: this.f })}`); const b = $('#ph-body'); if (!d) { b.innerHTML = empty('Indisponível.'); return; }
    const f = d.filter || {}, c = d.counts || {}, list = d.items || [];
    const lbl = x => x.labels && x.labels.length ? x.labels.map(l => `${esc(l.name)} ${l.confidence}%`).join(' · ') : '';
    b.innerHTML = `${this.filterPanel(f)}<div class="grid g4 mt">${kpi({ label: 'Na fila', value: fmt(c.pending || 0) })}${kpi({ label: 'Esperando a Amazon', value: fmt(c.waiting || 0) })}${kpi({ label: 'Barradas · 30 d', value: fmt(c.blocked || 0) })}${kpi({ label: 'Liberadas · 30 d', value: fmt(c.approved || 0) })}</div>
      <div class="story-grid mt" id="phs">${list.map(x => `<div class="story" id="ph-${x.id}" style="background:#222">${x.image_url ? `<img src="${esc(x.image_url)}" alt="" style="filter:blur(${this.f === 'approved' ? 0 : 14}px)" data-unblur>` : x.video_url ? `<video src="${esc(x.video_url)}" muted playsinline style="position:absolute;inset:0;width:100%;height:100%;object-fit:cover;filter:blur(14px)" data-unblur></video>` : ''}<div class="who">${esc((x.user && x.user.name || '—').split(' ')[0])}<span style="margin-left:auto;opacity:.8;font-weight:500">${ago(x.created_at)}</span></div><div><div class="row small" style="margin-bottom:6px;gap:6px;flex-wrap:wrap"><span class="pill" style="background:rgba(0,0,0,.45);color:#fff;border:0">${esc(x.kind_label)}</span>${x.score != null ? `<span class="pill ${x.score >= f.block_min ? 'red' : x.score >= f.review_min ? 'amber' : 'green'}">Nota ${Math.round(x.score)}</span>` : ''}${x.appealed ? '<span class="pill gold">Pediu revisão</span>' : ''}${x.already_live ? '<span class="pill" style="background:rgba(0,0,0,.45);color:#fff;border:0">Já estava no ar</span>' : ''}</div><div class="small" style="margin-bottom:8px;text-shadow:0 1px 3px rgba(0,0,0,.6)">${lbl(x) || esc(x.note || '')}</div><div class="acts"><button class="btn sm" data-u="${x.user && x.user.id}">Conta</button>${x.status !== 'approved' ? `<button class="btn sm primary" data-ok="${x.id}">Liberar</button>` : ''}${x.status !== 'blocked' ? `<button class="btn sm danger" data-no="${x.id}">Barrar</button>` : ''}</div></div></div>`).join('') || empty(this.f === 'pending' ? 'Nenhuma foto na fila' : 'Nada por aqui')}</div>
      <div class="small muted mt">As fotos aparecem borradas: toque na imagem para ver.</div>`;
    b.onclick = async e => {
      const img = e.target.closest('[data-unblur]'); if (img) { img.style.filter = img.style.filter.includes('blur(0') ? 'blur(14px)' : 'blur(0px)'; return; }
      const u = e.target.closest('[data-u]'), ok = e.target.closest('[data-ok]'), no = e.target.closest('[data-no]');
      if (u && u.dataset.u) { const x = list.find(y => y.user && y.user.id == u.dataset.u); if (x) openUser(x.user); return; }
      if (ok) { if (await send(`${ADMIN}/photos/${ok.dataset.ok}/approve`, 'POST', {}, 'Foto liberada')) { $('#ph-' + ok.dataset.ok).remove(); refreshCounts(); } return; }
      if (no) { if (!await confirmBox({ title: 'Barrar esta foto?', text: 'Ela sai do app (se já estava), o arquivo é apagado e a pessoa recebe o motivo. Não dá para desfazer.', okLabel: 'Barrar', danger: true })) return; if (await send(`${ADMIN}/photos/${no.dataset.no}/block`, 'POST', {}, 'Foto barrada')) { $('#ph-' + no.dataset.no).remove(); refreshCounts(); } }
    };
    const save = $('#ph-save'); if (save) save.onclick = async () => { if (await send(`${ADMIN}/photos/settings`, 'PATCH', { filter: { review_min: +$('#ph-rmin').value, block_min: +$('#ph-bmin').value } }, 'Notas salvas')) this.load(); };
    const tg = $('#ph-toggle'); if (tg) tg.onclick = async () => { const on = !f.switched_on; if (on && !await confirmBox({ title: 'Ligar o filtro de fotos?', text: 'Toda foto nova passa pela Amazon antes de aparecer. Confirme que a Política de Privacidade já cita a Amazon.', okLabel: 'Ligar' })) return; if (await send(`${ADMIN}/photos/settings`, 'PATCH', { filter: { enabled: on } }, on ? 'Filtro ligado' : 'Filtro desligado')) this.load(); };
  }
};

MODULES.stories = {
  f: 'reported',
  async render(v) {
    v.innerHTML = `${lede('Stories', 'Somem em 24 horas, então a revisão precisa ser rápida. Os mais denunciados aparecem primeiro.', seg('st-f', [['reported', 'Denunciados'], ['', 'Todos ativos']], this.f))}<div id="st-body">${skel(6)}</div>`;
    bindSeg('st-f', x => { this.f = x; this.load(); }); await this.load();
  },
  async load() {
    const d = await get(`${ADMIN}/stories?${qs({ status: this.f })}`); const b = $('#st-body'); if (!d) { b.innerHTML = empty('Indisponível.'); return; }
    const st = d.stats || {}; const list = d.stories || [];
    b.innerHTML = `<div class="grid g4">${kpi({ label: 'Stories ativos', value: fmt(st.active) })}${kpi({ label: 'Denunciados', value: fmt(st.reported) })}${kpi({ label: 'Publicados · 24 h', value: fmt(st.posted_24h) })}${kpi({ label: 'Visualizações médias', value: fmt(st.avg_views) })}</div>
      <div class="story-grid mt">${list.map(s => `<div class="story" style="${s.media_url ? '' : `background:linear-gradient(160deg,hsl(${s.hue || 30} 35% 30%),hsl(${(s.hue || 30) + 30} 45% 60%))`}" id="sto-${s.id}">${s.media_url ? `<img src="${esc(s.media_url)}" alt="">` : ''}<div class="who">${avatar(s.user, 24)}<span>${esc(s.user.name.split(' ')[0])}</span><span style="margin-left:auto;opacity:.8;font-weight:500">${ago(s.created_at)}</span></div><div><div style="font-size:13px;font-weight:600;margin-bottom:8px;text-shadow:0 1px 3px rgba(0,0,0,.4)">${esc(s.caption || '')}</div><div class="row small" style="margin-bottom:8px;gap:6px">${s.reports_count ? `<span class="pill red">${fmt(s.reports_count)} denúncia${s.reports_count > 1 ? 's' : ''}</span>` : ''}<span class="pill" style="background:rgba(0,0,0,.35);color:#fff;border:0">${fmt(s.views)} views</span></div><div class="acts"><button class="btn sm" data-u="${s.user.id}">Conta</button><button class="btn sm danger" data-rm="${s.id}">Remover</button></div></div></div>`).join('') || empty(this.f ? 'Nenhum story denunciado' : 'Nenhum story ativo')}</div>`;
    b.onclick = async e => { const rm = e.target.closest('[data-rm]'), u = e.target.closest('[data-u]'); if (u) { const s = list.find(x => x.user.id == u.dataset.u); openUser(s.user); } if (rm) { if (!await confirmBox({ title: 'Remover este story?', text: 'Ele some do app na hora para todo mundo.', okLabel: 'Remover', danger: true })) return; if (await send(`${ADMIN}/stories/${rm.dataset.rm}`, 'DELETE', null, 'Story removido')) { $('#sto-' + rm.dataset.rm).remove(); refreshCounts(); } } };
  }
};

MODULES.safety = {
  async render(v) {
    const d = await get(`${ADMIN}/safety`); if (!d) { v.innerHTML = empty('Indisponível.'); return; } const k = d.kpis;
    v.innerHTML = `${lede(`${fmt(k.location_shares_30d)} pessoas compartilharam a localização com alguém de confiança antes de um encontro.`, 'A Central de Segurança é diferencial do GeoMatch. Estes números mostram que ela é usada e servem de argumento para imprensa, investidores e Apple.')}
      <div class="grid g4">${kpi({ label: 'Localização compartilhada · 30d', value: fmt(k.location_shares_30d), icon: 'map' })}${kpi({ label: 'Alertas de pânico · 30d', value: fmt(k.panic_alerts_30d), icon: 'alert' })}${kpi({ label: 'Bloqueios · 30d', value: fmt(k.blocks_30d) })}${kpi({ label: 'Denúncias por mil usuários', value: fmt1(k.reports_per_1k) })}</div>
      <div class="grid g4 mt">${kpi({ label: 'Desfazer conexão · 30d', value: fmt(k.unmatches_30d) })}${kpi({ label: 'Banidos · 30d', value: fmt(k.banned_30d) })}${kpi({ label: 'Base verificada', value: pct(k.kyc_verified_pct) })}${kpi({ label: 'Resposta a denúncia', value: fmt1(k.median_report_response_hours) + ' h', foot: 'Mediana' })}</div>
      <div class="grid g2 mt">${panel('Uso por dia', '<div class="fig"><canvas id="sf-daily"></canvas></div>')}${panel('Alertas de pânico por horário', '<div class="fig"><canvas id="sf-hour"></canvas></div>', { sub: 'Mostra quando reforçar dicas de segurança no app' })}</div>
      ${panel('Alertas de pânico recentes', table([{ label: 'Quando', render: x => fdt(x.at) }, { label: 'Pessoa', render: x => `<b>${esc(x.user.name)}</b>` }, { label: 'Cidade', render: x => esc(x.city) }, { label: 'Com mapa', render: x => x.had_location ? pill('Sim', 'green') : pill('Sem GPS', 'amber') }, { label: 'Acompanhamento', render: x => x.followed_up ? pill('Feito', 'green') : `<button class="btn sm" data-fu="${x.id}">Marcar como acompanhado</button>` }], d.recent_panic || [], { emptyText: 'Nenhum alerta recente.' }), { cls: 'mt', flush: true, sub: 'O alerta é enviado pela própria pessoa aos contatos dela. Acompanhar = checar se ela está bem e se há denúncia ligada.' })}
      <div class="callout mt">${ic('info')}<div><b>Privacidade.</b> O GeoMatch registra só que o recurso foi usado, nunca para quem a localização foi enviada nem o conteúdo da mensagem.</div></div>`;
    const dl = d.daily || [];
    lineChart('sf-daily', dl.map(x => shortDate(x.date)), [{ label: 'Compartilhamentos', data: dl.map(x => x.shares) }, { label: 'Bloqueios', data: dl.map(x => x.blocks), color: cssv('--faint') }]);
    barChart('sf-hour', d.panic_by_hour.map((_, h) => h + 'h'), [{ label: 'Alertas', data: d.panic_by_hour, color: cssv('--red') }]);
    v.onclick = async e => { const b = e.target.closest('[data-fu]'); if (!b) return; if (S.demo || await send(`${ADMIN}/safety/panic/${b.dataset.fu}/follow_up`, 'PATCH', null, 'Marcado como acompanhado')) { b.outerHTML = pill('Feito', 'green'); if (S.demo) toast('Marcado como acompanhado (demonstração)'); } };
  }
};
