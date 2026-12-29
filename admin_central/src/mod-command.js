/* ═══════════ COMANDO: Visão geral · Mapa · Usuários · Cidades ═══════════ */

/* ── Visão geral ── */
MODULES.overview = {
  async render(v) {
    const [st, an, rev, mimo, act, site] = await Promise.all([get(`${ADMIN}/stats`), get(`${ADMIN}/analytics?from=${localYMD(new Date(Date.now() - 29 * 864e5))}&to=${localYMD()}`), get(`${ADMIN}/revenue`), get(`${ADMIN}/mimos/analytics?days=30`), get(`${ADMIN}/activity`), canSee('visits') ? get(`${ADMIN}/visits/today`) : null]);
    const u = st && st.users || {}, e = st && st.engagement || {}, mo = st && st.moderation || {};
    const rc = e.real_connections_7d, rcp = e.real_connections_prev_7d;
    const stick = u.dau && u.mau ? u.dau / u.mau * 100 : null;
    const q = [
      ['kyc', 'Verificações aguardando', 'Documento + selfie para revisar', S.counts.pending_kyc, 'shield', 'var(--amber-soft)', 'var(--amber)'],
      ['reports', 'Denúncias abertas', 'Meta: responder em até 12 h', mo.pending_reports, 'flag', 'var(--red-soft)', 'var(--red)'],
      ['wallet', 'Saques Pix para aprovar', 'Dinheiro de usuário parado', S.counts.pending_payouts, 'wallet', 'var(--gold-soft)', 'var(--gold-ink)'],
      ['stories', 'Stories denunciados', 'Somem em 24 h, revise antes', mo.reported_stories, 'story', 'var(--blue-soft)', 'var(--blue)'],
      ['growth', 'Contas com cara de robô', 'Mais de 500 ois por hora', an && an.bot_alerts ? an.bot_alerts.length : null, 'bolt', 'var(--surface-2)', 'var(--ink-2)']
    ];
    const totalQ = q.reduce((a, x) => a + (x[3] || 0), 0);
    const revTot = rev ? rev.revenue_30d_cents : null;
    v.innerHTML = `
      ${lede(rc ? `${fmt(rc)} conexões reais nos últimos 7 dias${rcp ? `, ${rc >= rcp ? 'mais' : 'menos'} que na semana anterior` : ''}.` : 'Como o GeoMatch está agora.', 'Conexão real = conexão em que as duas pessoas trocaram pelo menos 5 mensagens. É a métrica que diz se o app cumpre a promessa.')}
      <div class="grid g4">
        ${kpi({ label: 'Conexões reais · 7 dias', value: fmt(rc), foot: delta(rc, rcp) + ' vs. semana anterior', hero: true, icon: 'heart' })}
        ${kpi({ label: 'Usuários', value: fmt(u.total), foot: `<b style="color:var(--green)">+${fmt(u.new_today)}</b> hoje · ${fmt(u.verified)} verificados`, icon: 'users', spark: 'sp-users' })}
        ${kpi({ label: 'Online agora', value: fmt(u.active_now), foot: stick ? `DAU/MAU ${pct(stick)} · ${stick >= 20 ? 'saudável' : 'abaixo de 20%'}` : 'Últimos 5 minutos', icon: 'map' })}
        ${kpi({ label: 'Receita · 30 dias', value: brlK(revTot), foot: rev ? delta(revTot, rev.revenue_prev_30d_cents) + ` MRR ${brlK(rev.mrr_cents)}` : (st && st.revenue ? 'MRR R$ ' + fmt(st.revenue.mrr_brl) : ''), icon: 'money', spark: 'sp-rev' })}
      </div>
      <div class="grid g4 mt">
        ${kpi({ label: 'Conexões · 7 dias', value: fmt(e.matches_7d || e.total_matches), foot: `${fmt(e.total_matches)} no total` })}
        ${kpi({ label: 'Mensagens hoje', value: fmt(e.messages_today), foot: an ? `${fmt1(an.engagement.avg_messages_per_match)} por conexão` : '' })}
        ${kpi({ label: 'Mimos · 30 dias', value: mimo ? fmt(mimo.kpis.count) : '—', foot: mimo ? `GMV ${brlK(mimo.kpis.gmv_cents)} ${delta(mimo.kpis.gmv_cents, mimo.kpis.gmv_prev_cents)}` : '' })}
        ${kpi({ label: 'Retenção D7', value: an ? pct(an.retention.d7.rate) : '—', foot: an ? `D1 ${pct(an.retention.d1.rate)} · D30 ${pct(an.retention.d30.rate)}` : '' })}
      </div>
      ${site ? `<a class="panel site-today mt" href="#visits">${ic('eye')}<span><b>Site hoje</b><small>${site.enabled ? 'Contagem ligada' : 'Contagem desligada: ligue em Visitas depois de atualizar a Política'}</small></span><span class="st-n"><b>${fmt(site.visits)}</b><small>visitas</small></span><span class="st-n"><b>${fmt(site.online_now)}</b><small>no site agora</small></span><span class="st-n"><b>${fmt(site.signups)}</b><small>criaram conta</small></span></a>` : ''}
      <div class="grid g-2-1 mt">
        ${panel('Precisa de você', `<div class="queue">${q.map(([r, t, s, n, icn, bg, fg]) => `<a class="q-item${n ? '' : ' calm'}" href="#${r}"><span class="q-ico" style="background:${bg};color:${fg}">${ic(icn)}</span><span class="t"><b>${t}</b><small>${s}</small></span><span class="n">${n == null ? '—' : fmt(n)}</span></a>`).join('')}</div>`, { flush: true, sub: totalQ ? `${fmt(totalQ)} itens esperando decisão` : 'Fila zerada. Bom trabalho.' })}
        ${panel('Agora no app', `<div class="feed" id="feed">${feedHTML(act && act.events)}</div>`, { flush: true, act: '<span class="live"><i></i></span>' })}
      </div>
      <div class="grid g-2-1 mt">
        ${panel('Novos cadastros por dia', '<div class="fig"><canvas id="ov-growth"></canvas></div>', { sub: 'Últimos 30 dias' })}
        ${panel('Mapa ao vivo', `<div id="ov-map" class="map sm"></div>`, { flush: true, act: `<a class="btn sm" href="#map">Abrir mapa</a>` })}
      </div>`;
    const daily = an && an.growth ? an.growth.daily : [];
    if (daily.length) { lineChart('ov-growth', daily.map(d => shortDate(d.date)), [{ label: 'Cadastros', data: daily.map(d => d.count) }]); spark('sp-users', daily.map(d => d.count)); }
    if (rev && rev.months) spark('sp-rev', rev.months.map(m => m.subscriptions_cents + m.mimo_fees_cents), cssv('--green'));
    const map = makeMap('ov-map', [-14, -41], 4, { scrollWheelZoom: false });
    const lm = await get(`${ADMIN}/live_map`);
    if (map && lm) (lm.users || []).forEach(x => x.lat && L.marker([x.lat, x.lng], { icon: dotIcon(cssv('--green'), 8) }).addTo(map));
  },
  async live() { const act = await get(`${ADMIN}/activity`); const f = $('#feed'); if (f && act) f.innerHTML = feedHTML(act.events); }
};
const FEED_IC = { signup: ['users', 'var(--blue)'], match: ['heart', '#C25B7A'], mimo: ['gift', 'var(--gold-ink)'], subscription: ['tag', 'var(--green)'], verified: ['shield', 'var(--green)'], report: ['flag', 'var(--red)'], payout: ['wallet', 'var(--amber)'] };
function feedHTML(ev) { if (!ev || !ev.length) return empty('Sem eventos recentes', 'O backend ainda não envia /admin/activity.'); return ev.map(x => `<div class="feed-item"><span class="ic" style="color:${(FEED_IC[x.kind] || [])[1] || 'var(--muted)'}">${ic((FEED_IC[x.kind] || ['info'])[0])}</span><span>${esc(x.text)}</span><time>${ago(x.at)}</time></div>`).join(''); }

/* ── Mapa ── */
MODULES.map = {
  filters: {}, heat: false, recent: false,
  async render(v) {
    v.innerHTML = `${lede('Quem está no mapa agora', 'A mesma regra do mapa do app: posição dos últimos 5 minutos, sem ocultos, banidos nem quem desligou a localização. O mapa de calor mostra onde a densidade já sustenta a promessa dos 300 metros.')}
      <section class="panel">
        <div class="toolbar">
          <input id="mf-city" class="input sm" placeholder="Cidade">
          <input id="mf-state" class="input sm" placeholder="UF" style="min-width:70px;width:80px">
          <select id="mf-gender" class="input sm"><option value="">Todos os gêneros</option><option value="male">Masculino</option><option value="female">Feminino</option><option value="non_binary">Não-binário</option></select>
          <select id="mf-age" class="input sm"><option value="">Todas as idades</option><option>18-25</option><option>26-35</option><option>36-45</option><option>46+</option></select>
          <button id="mf-go" class="btn sm primary">Aplicar</button><button id="mf-clear" class="btn sm ghost">Limpar</button>
          <span class="grow" style="flex:1"></span>
          <label class="row small" style="gap:8px">${sw('mf-recent', this.recent)} Quem saiu (7 dias, em cinza)</label><label class="row small" style="gap:8px">${sw('mf-heat', this.heat)} Mapa de calor</label>
          <span class="small muted" id="mf-count"></span>
        </div>
        <div id="live-map" class="map"></div>
      </section>`;
    this.map = makeMap('live-map');
    $('#mf-go').onclick = () => { this.filters = { city: $('#mf-city').value.trim(), state: $('#mf-state').value.trim(), gender: $('#mf-gender').value, age_range: $('#mf-age').value }; this.load(); };
    $('#mf-clear').onclick = () => { this.filters = {}; ['mf-city', 'mf-state', 'mf-gender', 'mf-age'].forEach(i => $('#' + i).value = ''); this.load(); };
    $('#mf-heat').onchange = e => { this.heat = e.target.checked; this.load(); };
    $('#mf-recent').onchange = e => { this.recent = e.target.checked; this.load(); };
    await this.load();
  },
  async load() {
    if (!this.map) return; const seq = this.seq = (this.seq || 0) + 1; const layer = L.layerGroup(); const done = () => { if (seq !== this.seq || !this.map || S.route !== 'map') return false; this.layer && this.layer.remove(); this.layer = layer.addTo(this.map); return true; };
    if (this.heat && L.heatLayer) { const d = await get(`${ADMIN}/heatmap?precision=2`); if (d) L.heatLayer(d.clusters.map(c => [c.lat, c.lng, c.intensity]), { radius: 26, blur: 18, maxZoom: 12, gradient: { .2: '#E6CFA8', .5: '#C9A052', .8: '#C8643B', 1: '#8A2A1A' } }).addTo(layer); }
    const d = await get(`${ADMIN}/live_map?${qs(Object.assign({}, this.filters, { recent: this.recent ? 1 : '' }))}`); if (!d) return done();
    const us = d.users || []; const on = d.on_map_count != null ? d.on_map_count : us.filter(x => x.on_map || x.is_online).length;
    $('#mf-count').textContent = `${fmt(on)} no mapa agora` + (this.recent ? ` · ${fmt(us.length - on)} saíram (cinza)` : '');
    if (!this.heat) us.forEach(x => { const now = x.on_map != null ? x.on_map : x.is_online; if (x.lat) L.marker([x.lat, x.lng], { icon: dotIcon(now ? cssv('--green') : cssv('--faint'), now ? 11 : 8, now) }).bindPopup(`<b>#${x.id}</b><br>${now ? 'No mapa agora' : 'Saiu do mapa · posição de ' + ago(x.last_location_at || x.last_seen_at)}`).addTo(layer); });
    done();
  },
  live() { if (this.map && this.map._popup && this.map.hasLayer(this.map._popup)) return; this.load(); }
};

/* ── Usuários ── */
MODULES.users = {
  page: 1, f: {},
  async render(v) {
    const pl = await get(`${ADMIN}/plans`);
    const plans = (pl && pl.plans || []).filter(p => p.active !== false); this.plans = plans;
    v.innerHTML = `${lede('Usuários', 'Busque, filtre e abra o perfil completo: plano, carteira, mimos, denúncias e linha do tempo.')}
      <section class="panel">
        <div class="toolbar">
          <input id="uf-q" class="input sm search" placeholder="Nome ou e-mail" value="${esc(this.f.q || '')}">
          <select id="uf-plan" class="input sm"><option value="">Todos os planos</option>${plans.map(p => `<option value="${p.id}">${esc(p.name)}</option>`).join('')}</select>
          <select id="uf-gender" class="input sm"><option value="">Gênero</option><option value="male">Masculino</option><option value="female">Feminino</option><option value="non_binary">Não-binário</option></select>
          <select id="uf-age" class="input sm"><option value="">Idade</option><option>18-25</option><option>26-35</option><option>36-45</option><option>46+</option></select>
          <input id="uf-city" class="input sm" placeholder="Cidade">
          <select id="uf-verified" class="input sm"><option value="">Verificação</option><option value="true">Verificados</option><option value="false">Não verificados</option></select>
          <label class="row small" style="gap:6px"><input type="checkbox" id="uf-banned"> Só banidos</label>
          ${S.demo || (S.me && S.me.owner) ? `<button id="uf-csv" class="btn sm">${ic('download')} CSV</button>` : ''}
        </div>
        <div id="u-table">${skel(8)}</div>
      </section><div id="u-loc" class="grid g2 mt"></div>`;
    const reload = () => { this.f = { q: $('#uf-q').value.trim(), plan_id: $('#uf-plan').value, gender: $('#uf-gender').value, age_range: $('#uf-age').value, city: $('#uf-city').value.trim(), verified: $('#uf-verified').value, banned: $('#uf-banned').checked ? 'true' : '' }; this.load(1); };
    $('#uf-q').addEventListener('input', debounce(reload)); $('#uf-city').addEventListener('input', debounce(reload));
    ['uf-plan', 'uf-gender', 'uf-age', 'uf-verified', 'uf-banned'].forEach(i => $('#' + i).addEventListener('change', reload));
    if ($('#uf-csv')) $('#uf-csv').onclick = () => this.csv();
    bindPager($('#u-table'), p => this.load(p));
    this.devices();
    await this.load(this.page);
  },
  async load(p = 1) {
    this.page = p; const box = $('#u-table'); const d = await get(`${ADMIN}/users?page=${p}&${qs(this.f)}`);
    if (!d) { box.innerHTML = empty('Não foi possível carregar os usuários.'); return; }
    this.rows = d.users || [];
    box.innerHTML = table([
      { label: 'Pessoa', render: u => `<div class="cell-user">${avatar(u)}<div><b>${esc(u.name)} ${u.admin ? pill('Admin', 'gold') : ''}</b><small>${esc(u.email)}</small></div></div>` },
      { label: 'Plano', render: u => `${pill(u.plan || 'Free', u.plan === 'Gold' ? 'gold' : u.plan === 'Plus' ? 'blue' : '')}${u.plan_is_admin_grant ? ' ' + pill('Cortesia', 'amber') : ''}` },
      { label: 'Cidade', render: u => esc([u.city, u.state].filter(Boolean).join(' · ') || '—') },
      { label: 'Verificação', render: u => u.verified == null ? '<span class="faint">—</span>' : u.verified ? pill('Verificado', 'green') : pill('Pendente') },
      { label: 'Cadastro', render: u => fdate(u.created_at) },
      { label: 'Último acesso', render: u => u.is_online ? pill('Online', 'green') : ago(u.last_seen_at) },
      { label: 'Status', render: u => u.banned ? pill('Banido', 'red') : pill('Ativo', 'green') }
    ], this.rows, { onRow: true, emptyText: 'Nenhum usuário com esses filtros.', stack: true }) + pager(d.pagination);
    bindRows(box, this.rows, u => openUser(u));
  },
  /* Itens 2 e 6: permissão de localização (a escolha guardada e a do celular) e versões do app */
  async devices() {
    const d = await get(`${ADMIN}/devices`); const el = $('#u-loc'); if (!el) return; if (!d) { el.innerHTML = ''; return; }
    const ch = d.choices || [], total = ch.reduce((a, c) => a + c.count, 0) || 1;
    const choice = panel('Localização: o que cada pessoa escolheu no GeoMatch', bars(ch.map(c => ({ t: c.label, v: c.count, label: `${fmt(c.count)} · ${pct(c.count / total * 100, 0)}` }))), { sub: 'Se alguém diz que sumiu do mapa, veja a escolha na ficha da pessoa antes de procurar defeito.' });
    const dev = (d.device || []).filter(x => x.total);
    const device = panel('Permissão no celular (o app informa ao abrir)', !d.reported ? empty('Falta rodar o SQL da migration 20261229140000.') : dev.length ? dev.map(x => `<div class="sec-title">${esc(x.label)} · ${fmt(x.total)}</div>${x.permissions.filter(p => p.count).map(p => `<div class="row small" style="justify-content:space-between"><span>${esc(p.label)}</span><b>${fmt(p.count)}</b></div>`).join('')}`).join('') + `<div class="sec-title">Versões do app · 30 dias</div>${(d.versions || []).map(v => `<div class="row small" style="justify-content:space-between"><span>${esc(v.label)} ${esc(v.version)}</span><b>${fmt(v.count)}</b></div>`).join('') || '<div class="small muted">Nenhum app informou a versão ainda.</div>'}` : empty('Nenhum aparelho informou ainda.', 'Os apps passam a contar ao abrir; no iPhone, "durante o uso" e "sempre" só aparecem se o app enviar.'));
    el.innerHTML = choice + device;
  },
  /* Item 13: a planilha sai do servidor, só para o dono, sem e-mail por padrão e com registro na Auditoria */
  csv() {
    if (!S.demo && !(S.me && S.me.owner)) return toast('Só o dono baixa a lista de usuários.', 'warn');
    const m = modal(`<div class="modal-b"><h3>Baixar a lista de usuários</h3><p class="small muted" style="margin-top:6px">Sai com os filtros da tela. Fica registrado na Auditoria quem baixou, quando, os filtros e o motivo.</p>
      <label class="check" style="margin-top:14px"><input type="checkbox" id="ux-email"><span>Incluir o e-mail<small>Pede o motivo e o código do celular</small></span></label>
      <div id="ux-more" class="hidden"><label class="field"><span>Motivo</span><input id="ux-reason" class="input" maxlength="300" placeholder="Ex.: convite para o evento de sábado, pedido do Samuel"></label><label class="field"><span>Código do celular</span><input id="ux-code" class="input otp-input" inputmode="numeric" autocomplete="one-time-code" maxlength="11"></label></div></div>
      <div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="ux-go">${ic('download')} Baixar</button></div>`);
    $('#ux-email', m).onchange = e => $('#ux-more', m).classList.toggle('hidden', !e.target.checked);
    $('#ux-go', m).onclick = async () => {
      const withEmail = $('#ux-email', m).checked;
      const body = Object.assign({}, this.f, { include_email: withEmail, reason: withEmail ? $('#ux-reason', m).value.trim() : '', code: withEmail ? $('#ux-code', m).value.trim() : '' });
      if (S.demo) { closeLayers(); return toast('Na demonstração a planilha não é gerada.', 'warn'); }
      const r = await api(`${ADMIN}/users/export`, { method: 'POST', body });
      if (!r.ok || !(r.data instanceof Blob)) return toast((r.data && r.data.error) || 'Não foi possível gerar a planilha.', 'err');
      const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(r.data), download: `geomatch_usuarios_${localYMD()}.csv` }); document.body.appendChild(a); a.click(); a.remove();
      closeLayers(); toast('Planilha baixada. O download ficou na Auditoria.');
    };
  }
};
function downloadText(text, name, type = 'text/csv;charset=utf-8') { if (window.GM_SHOWCASE) return toast('Nesta prévia online o download fica bloqueado. No painel real o arquivo baixa na hora.', 'warn'); const b = new Blob(['﻿' + text], { type }); const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(b), download: name }); document.body.appendChild(a); a.click(); a.remove(); }

async function openUser(base) {
  const d = drawer(esc(base.name), skel(8), '', esc(base.email || ''));
  const full = await get(`${ADMIN}/users/${base.id}`); const u = Object.assign({}, base, full || {});
  const pl = MODULES.users.plans || ((await get(`${ADMIN}/plans`)) || {}).plans || [];
  d.querySelector('.drawer-b').innerHTML = `
    <div class="row" style="gap:14px;margin-bottom:18px">${avatar(u, 64)}<div style="flex:1"><h3 style="font-size:20px">${esc(u.name)}</h3><div class="muted small">${esc([GENDER[u.gender], u.age ? u.age + ' anos' : '', u.city, u.state].filter(Boolean).join(' · '))}</div><div class="row mt" style="margin-top:8px">${pill(u.plan || 'Free', u.plan === 'Gold' ? 'gold' : u.plan === 'Plus' ? 'blue' : '')}${u.verified ? pill('Verificado', 'green') : pill('Sem verificação')}${u.banned ? pill('Banido', 'red') : ''}${u.is_online ? pill('Online agora', 'green') : ''}</div></div><a class="btn sm" href="/users/${u.id}" target="_blank" rel="noopener">${ic('ext')} Perfil no app</a></div>
    ${u.ban ? banCallout(u.ban) : ''}
    <div class="grid g4">${[['Conexões', fmt(u.matches_count)], ['Mensagens', fmt(u.messages_count)], ['Ois enviados', fmt(u.likes_given)], ['Ois recebidos', fmt(u.likes_received)]].map(([l, x]) => `<div class="panel kpi" style="padding:12px 14px"><div class="lbl">${l}</div><div class="val" style="font-size:22px">${x}</div></div>`).join('')}</div>
    <div class="grid g3 mt">${[['Saldo na carteira', brl(u.wallet_cents)], ['Mimos enviados', u.mimos ? brl(u.mimos.sent_cents) : fmt(u.mimos_sent)], ['Mimos recebidos', u.mimos ? brl(u.mimos.received_cents) : fmt(u.mimos_received)]].map(([l, x]) => `<div class="panel kpi" style="padding:12px 14px"><div class="lbl">${l}</div><div class="val" style="font-size:20px">${x}</div></div>`).join('')}</div>
    ${u.reports_against ? `<div class="callout warn mt">${ic('alert')}<div><b>${fmt(u.reports_against)} denúncia(s) contra esta conta.</b> <a href="#reports">Ver denúncias</a></div></div>` : ''}
    <div class="sec-title">Plano</div>
    <div class="row"><select id="ud-plan" class="input sm" style="max-width:220px">${pl.map(p => `<option value="${p.id}" ${p.name === (u.plan || 'Free') ? 'selected' : ''}>${esc(p.name)}</option>`).join('')}</select><button id="ud-plan-save" class="btn sm primary">Trocar plano</button><span class="small muted">Plano pago dado pelo admin vira "cortesia".</span></div>
    ${u.timeline ? `<div class="sec-title">Linha do tempo</div>${u.timeline.map(t => `<div class="feed-item" style="padding:8px 0"><span class="ic">•</span><span>${esc(t.text)}</span><time>${fdt(t.at)}</time></div>`).join('')}` : ''}
    ${u.location ? `<div class="sec-title">Localização</div><div class="small">${esc(u.location.choice_label || '—')}${u.location.device_permission_label ? ` · no celular: <b>${esc(u.location.device_permission_label)}</b> (${esc(u.location.platform_label || '')}${u.location.app_version ? ' ' + esc(u.location.app_version) : ''}, ${ago(u.location.reported_at)})` : ' · o celular ainda não informou'}</div>` : ''}
    ${u.devices ? `<div class="sec-title">Dispositivos</div>${u.devices.map(x => `<div class="small muted">${esc(x.platform)} · app ${esc(x.app_version)} · ${esc(x.last_ip_city || '')}</div>`).join('')}` : ''}
    <div class="sec-title">Dados cadastrais</div>
    <div class="small muted">ID ${u.id} · ${esc(u.email)} · cadastro ${fdate(u.created_at)} · último acesso ${fdt(u.last_seen_at)} · ${esc(u.education_label || '')}</div>`;
  d.querySelector('.drawer-h').insertAdjacentHTML('beforeend', '');
  const foot = document.createElement('div'); foot.className = 'drawer-f';
  foot.innerHTML = `<a class="btn" href="#logs" data-close>Ver auditoria</a>${u.admin ? '' : `<button id="ud-ban" class="btn ${u.banned ? 'ok' : 'danger'}">${u.banned ? 'Reativar conta' : 'Banir conta'}</button>`}`;
  d.appendChild(foot);
  $('#ud-plan-save').onclick = async () => { const r = await send(`${ADMIN}/users/${u.id}/update_subscription`, 'PATCH', { plan_id: $('#ud-plan').value }, 'Plano alterado'); if (r && MODULES[S.route].load) MODULES[S.route].load(MODULES.users.page); };
  const bb = $('#ud-ban'); if (bb) bb.onclick = async () => { let r; if (u.banned) { if (!await confirmBox({ title: 'Reativar esta conta?', text: 'A pessoa volta a acessar o app.', okLabel: 'Reativar' })) return; r = await send(`${ADMIN}/users/${u.id}/ban`, 'PATCH', null, 'Conta reativada'); } else r = await banUser(u.id); if (r) { closeLayers(); if (S.route === 'users') MODULES.users.load(MODULES.users.page); } };
}

/* ── Cidades ── */
MODULES.cities = {
  async render(v) {
    const d = await get(`${ADMIN}/cities`); const rows = d && d.cities || [];
    const ready = c => c.avg_people_within_radius >= 8 ? ['Pronta', 'green'] : c.avg_people_within_radius >= 3 ? ['Aquecendo', 'amber'] : ['Fria', ''];
    const best = rows.slice().sort((a, b) => b.avg_people_within_radius - a.avg_people_within_radius)[0];
    v.innerHTML = `${lede(best ? `${esc(best.city)} é a cidade com mais gente a 300 metros: ${fmt1(best.avg_people_within_radius)} pessoas ativas em média.` : 'Densidade por cidade', 'Num app de proximidade, o que importa não é o total de cadastros, é quantas pessoas ativas cabem no raio. Abaixo de 3, a experiência é de mapa vazio: é aí que tráfego pago e parceiros locais rendem mais.')}
      <div class="grid g4">${kpi({ label: 'Cidades com usuários', value: fmt(rows.length) })}${kpi({ label: 'Prontas (8+ no raio)', value: fmt(rows.filter(c => ready(c)[0] === 'Pronta').length) })}${kpi({ label: 'Aquecendo (3–8)', value: fmt(rows.filter(c => ready(c)[0] === 'Aquecendo').length) })}${kpi({ label: 'Online agora', value: fmt(rows.reduce((a, c) => a + (c.online_now || 0), 0)) })}</div>
      <div class="grid g-2-1 mt">
        ${panel('Ranking de cidades', `<div id="c-tbl"></div>`, { flush: true, sub: 'Clique numa cidade para ver usuários dela' })}
        ${panel('Onde estão', '<div id="c-map" class="map sm" style="height:100%;min-height:420px"></div>', { flush: true })}
      </div>
      <div class="callout mt">${ic('info')}<div><b>Como ler.</b> "No raio" estima quantas pessoas ativas na semana existem, em média, num círculo de 300 m em volta de cada usuário daquela cidade. Use isso para decidir onde investir em campanha, parcerias com bares e eventos.</div></div>`;
    $('#c-tbl').innerHTML = table([
      { label: 'Cidade', render: c => `<b>${esc(c.city)}</b> <span class="muted">${esc(c.state)}</span>` },
      { label: 'Usuários', num: true, render: c => fmt(c.users) },
      { label: 'Ativos 7d', num: true, render: c => fmt(c.active_7d) },
      { label: 'No raio', num: true, render: c => fmt1(c.avg_people_within_radius) },
      { label: 'Conexão', num: true, render: c => pct(c.match_rate) },
      { label: 'Mulheres', num: true, render: c => pct(c.female_pct, 0) },
      { label: 'Pagantes', num: true, render: c => pct(c.paying_pct) },
      { label: 'Mimos 30d', num: true, render: c => brlK(c.mimo_gmv_30d_cents) },
      { label: 'Status', render: c => { const [t, tone] = ready(c); return pill(t, tone); } }
    ], rows, { onRow: true, emptyText: 'O backend ainda não envia /admin/cities.' });
    bindRows($('#c-tbl'), rows, c => { MODULES.users.f = { city: c.city }; location.hash = 'users'; });
    const map = makeMap('c-map', [-14, -41], 4, { scrollWheelZoom: false });
    if (map) { const mx = Math.max(...rows.map(c => c.users), 1); rows.forEach(c => c.lat && L.circleMarker([c.lat, c.lng], { radius: 6 + Math.sqrt(c.users / mx) * 22, color: cssv('--gold'), weight: 1.5, fillColor: cssv('--gold'), fillOpacity: .35 }).bindPopup(`<b>${esc(c.city)}</b><br>${fmt(c.users)} usuários · ${fmt1(c.avg_people_within_radius)} no raio`).addTo(map)); }
  }
};
