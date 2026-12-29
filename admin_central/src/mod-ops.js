/* ═══════════ INTELIGÊNCIA + OPERAÇÃO ═══════════ */
const EDU_L = { fundamental_incompleto: 'Fund. incompleto', fundamental_completo: 'Fund. completo', medio_incompleto: 'Médio incompleto', medio_completo: 'Médio completo', superior_incompleto: 'Superior incompleto', superior_completo: 'Superior completo', pos_graduacao: 'Pós-graduação', mestrado: 'Mestrado', doutorado: 'Doutorado' };

MODULES.market = {
  async render(v) {
    const [ins, cities] = await Promise.all([get(`${ADMIN}/insights`), get(`${ADMIN}/cities`)]);
    const cs = cities && cities.cities || [];
    const obj2rows = (o, lf = k => k) => Object.entries(o || {}).sort((a, b) => b[1] - a[1]).slice(0, 10).map(([k, v]) => ({ t: lf(k), v }));
    v.innerHTML = `${lede('Mercado e parceiros', 'Dados agregados para vender patrocínio, fechar parceria com bares e eventos e mostrar a investidores quem é o público do GeoMatch.', `<button id="mk-bi" class="btn">${ic('download')} Exportar BI (CSV)</button>`)}
      ${panel('Relatório para parceiros', `<div class="row" style="margin-bottom:14px"><select id="mk-city" class="input sm" style="max-width:240px">${cs.map(c => `<option>${esc(c.city)}</option>`).join('') || '<option>Salvador</option>'}</select>${seg('mk-days', [[30, '30 dias'], [90, '90 dias']], 30)}<button id="mk-gen" class="btn sm primary">Gerar relatório</button><span class="small muted">Uma página pronta para mandar a uma marca, bar, camarote ou evento.</span></div><div id="mk-report"></div>`, { sub: 'Só números agregados de grupos com 50+ pessoas. Nenhum dado individual, nenhuma mensagem.' })}
      <div class="grid g3 mt">
        ${panel('Faixa etária', '<div class="fig sm"><canvas id="mk-age"></canvas></div>')}
        ${panel('Escolaridade', '<div class="fig sm"><canvas id="mk-edu"></canvas></div>')}
        ${panel('Interesses declarados no perfil', bars(obj2rows(ins && ins.by_interest)))}
      </div>
      <div class="grid g2 mt">
        ${panel('Cidades', bars(obj2rows(ins && ins.top_cities)))}
        ${panel('Profissões', bars(obj2rows(ins && ins.top_occupations)))}
      </div>
      <div class="callout warn mt">${ic('lock')}<div><b>Linha vermelha da LGPD.</b> Conteúdo de conversa privada não pode ser vendido nem entregue a parceiro, nem agregado. O que se vende é audiência e intenção de consumo: perfil público agregado, interesses declarados, horários e categorias de mimos com pagamento confirmado. Isso precisa estar escrito na Política de Privacidade. A antiga tela de "Inteligência Política" foi retirada da Central: opinião política é dado sensível (art. 11) e o risco jurídico e de remoção da App Store é alto.</div></div>`;
    const age = ins && ins.by_age_range || {}; donut('mk-age', Object.keys(age), Object.values(age));
    const edu = ins && ins.by_education || {}; donut('mk-edu', Object.keys(edu).map(k => EDU_L[k] || k), Object.values(edu));
    let days = 30; bindSeg('mk-days', d => days = +d);
    $('#mk-gen').onclick = () => this.report($('#mk-city').value, days);
    $('#mk-bi').onclick = () => this.bi();
    if (cs.length) this.report(cs[0].city, 30);
  },
  async report(city, days) {
    const box = $('#mk-report'); box.innerHTML = skel(5);
    const r = await get(`${ADMIN}/market_report?${qs({ city, days })}`); if (!r) { box.innerHTML = empty('Não foi possível gerar.'); return; }
    if (r.insufficient) { box.innerHTML = empty(`Menos de ${fmt(r.min_group_size || 50)} pessoas em ${r.city}.`, ' Para proteger a privacidade, o relatório só sai para grupos com 50 ou mais pessoas.'); return; }
    r.age = Object.fromEntries(Object.entries(r.age || {}).filter(([, v]) => v != null)); if (!Object.keys(r.age).length) r.age = { '—': 0 };
    r.peak_hours = r.peak_hours || []; r.interests = r.interests || []; r.mimo_demand = r.mimo_demand || []; r.top_mimos = r.top_mimos || [];
    const a = r.audience;
    box.innerHTML = `<div id="print-area"><div class="report-sheet">
      <div class="row between"><div class="brand" style="color:#1C1C1E"><span class="brand-mark"><svg><use href="#pin"/></svg></span><span>GeoMatch<small style="color:#8A847E">Relatório de audiência</small></span></div><span class="small" style="color:#8A847E">${esc(r.city)} · ${esc(r.state)} · últimos ${fmt(r.period_days)} dias</span></div>
      <h1 style="margin-top:22px">${fmt(a.active_30d)} pessoas ativas em ${esc(r.city)}, conectando a até 300 metros umas das outras.</h1>
      <div class="rs-kpis"><div><b>${kfmt(a.total)}</b><small>perfis na cidade</small></div><div><b>${pct(a.female_pct, 0)}</b><small>mulheres</small></div><div><b>${pct(a.verified_pct, 0)}</b><small>identidade verificada</small></div><div><b>${esc(Object.entries(r.age).sort((x, y) => y[1] - x[1])[0][0])}</b><small>faixa etária principal</small></div></div>
      <div class="grid g2" style="gap:24px"><div><h4>Quando estão no app</h4>${bars(r.peak_hours.map(p => ({ t: p.label, v: p.idx, label: '' })), { max: 100 })}<h4>Do que gostam</h4>${bars(r.interests.map(([t, v]) => ({ t, v, label: v + '%' })), { max: 60 })}</div>
      <div><h4>O que mandam de presente (mimos pagos)</h4>${bars(r.mimo_demand.map(m => ({ t: m.icon + ' ' + m.name, v: m.share, label: m.share + '%' })), { max: Math.max(...r.mimo_demand.map(m => m.share)) })}<h4>Idade</h4>${bars(Object.entries(r.age).map(([t, v]) => ({ t, v, label: v + '%' })), { max: 60 })}<h4>Mimos mais enviados</h4><div class="chips">${r.top_mimos.map(m => `<span class="chip" style="cursor:default;background:#F8F1E8;border-color:#ECE4D8;color:#1C1C1E">${esc(m.icon)} ${esc(m.name)}</span>`).join('')}</div></div></div>
      <div class="foot">Dados agregados e anônimos de grupos com ${fmt(r.min_group_size || 50)}+ pessoas, conforme a LGPD e a Política de Privacidade do GeoMatch. Nenhuma informação individual ou conteúdo de conversa é compartilhado.</div>
    </div></div><div class="row mt" style="justify-content:flex-end"><button class="btn" id="mk-copy">${ic('copy')} Copiar resumo em texto</button><button class="btn primary" id="mk-print">${ic('file')} Imprimir / salvar PDF</button></div>`;
    $('#mk-print').onclick = () => window.GM_SHOWCASE ? toast('Nesta prévia online a impressão fica bloqueada. Use “Copiar resumo”.', 'warn') : window.print();
    $('#mk-copy').onclick = async () => { const t = `GeoMatch · ${r.city}/${r.state} · últimos ${r.period_days} dias\n• ${fmt(a.active_30d)} pessoas ativas (${fmt(a.total)} perfis)\n• ${pct(a.female_pct, 0)} mulheres · ${pct(a.verified_pct, 0)} com identidade verificada\n• Pico: ${r.peak_hours.slice(0, 2).map(p => p.label).join(' e ')}\n• Interesses: ${r.interests.slice(0, 4).map(i => i[0]).join(', ')}\n• Mimos que mais mandam: ${r.mimo_demand.slice(0, 3).map(m => m.name + ' (' + m.share + '%)').join(', ')}\nDados agregados e anônimos (LGPD).`; try { await navigator.clipboard.writeText(t); toast('Resumo copiado'); } catch (e) { toast('Não deu para copiar automaticamente.', 'warn'); } };
  },
  async bi() { if (S.demo) return toast('Na demonstração não há arquivo real para exportar.', 'warn'); const r = await api(`${ADMIN}/bi_export`); if (!r.ok) return toast('Erro ao gerar exportação.', 'err'); const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(r.data), download: `geomatch_bi_${localYMD()}.csv` }); document.body.appendChild(a); a.click(); a.remove(); }
};

/* ── Comunicação ── */
MODULES.broadcast = {
  async render(v) {
    const [d, cs] = await Promise.all([get(`${ADMIN}/broadcasts`), get(`${ADMIN}/cities`)]);
    const list = d && d.broadcasts || []; const cities = cs && cs.cities || [];
    v.innerHTML = `${lede('Comunicação', 'Push para segmentos certos, na hora certa. Pouco e relevante: push demais faz a pessoa desligar a notificação para sempre.')}
      <div class="grid g-1-2" style="grid-template-columns:minmax(0,1.1fr) minmax(0,1fr)">
        ${panel('Nova notificação', `<form id="bc-form"><label class="field"><span>Título</span><input class="input" name="title" maxlength="50" placeholder="Sextou no Rio Vermelho 🍻"></label><label class="field"><span>Mensagem</span><textarea class="input" name="body" maxlength="140" placeholder="Tem gente perto de você agora. Abre o mapa."></textarea><div class="hint"><span id="bc-n">0</span>/140</div></label>
          <div class="sec-title">Para quem</div><label class="field"><span>Tipo</span><select class="input" name="category"><option value="promotional">Promoção ou novidade (só quem autorizou)</option><option value="service">Serviço ou segurança (todas as contas)</option></select></label><div class="form-grid"><label class="field"><span>Cidade</span><select class="input" name="city"><option value="">Todas</option>${cities.map(c => `<option>${esc(c.city)}</option>`).join('')}</select></label><label class="field"><span>Plano</span><select class="input" name="plan"><option value="">Todos</option><option>Free</option><option>Plus</option><option>Gold</option></select></label><label class="field"><span>Gênero</span><select class="input" name="gender"><option value="">Todos</option><option value="male">Masculino</option><option value="female">Feminino</option><option value="non_binary">Não-binário</option></select></label><label class="field"><span>Sumidos há</span><select class="input" name="inactive_days"><option value="">Qualquer</option><option value="3">3+ dias</option><option value="7">7+ dias</option><option value="30">30+ dias</option></select></label></div>
          <div class="sec-title">Quando</div><div class="form-grid"><label class="field"><span>Abrir em</span><select class="input" name="deeplink"><option value="/discover_3d">Mapa</option><option value="/matches">Conversas</option><option value="/notifications">Conexões</option><option value="/plans">Planos</option><option value="/carteira">Carteira</option></select></label><label class="field"><span>Agendar (opcional)</span><input class="input" type="datetime-local" name="scheduled_at"></label></div>
          <div class="callout mt" id="bc-reach">${ic('users')}<div>Calculando alcance…</div></div>
          <div class="row mt" style="justify-content:flex-end"><button type="submit" class="btn primary">${ic('mega')} Enviar</button></div></form>`)}
        <div class="stack">${panel('Prévia', `<div class="phone" style="width:300px"><div class="phone-screen" style="min-height:220px;background:linear-gradient(160deg,#2a2018,#6b5236);padding:16px"><div style="color:#fff;text-align:center;font:600 46px var(--f-head);margin:8px 0 2px">21:30</div><div style="color:#EDE6DC;text-align:center;font-size:12px;margin-bottom:16px">sexta-feira</div><div style="background:rgba(255,255,255,.85);backdrop-filter:blur(8px);border-radius:16px;padding:10px 12px;display:flex;gap:10px"><span class="brand-mark" style="width:30px;height:30px;flex:none"><svg><use href="#pin"/></svg></span><div style="flex:1;min-width:0"><div class="row between" style="font-size:11px;color:#6E6A63"><b style="color:#1C1C1E">GeoMatch</b><span>agora</span></div><b id="pv-t" style="font-size:13px;display:block">Título</b><span id="pv-b" style="font-size:12.5px;color:#3a3530">Mensagem</span></div></div></div></div>`)}
        ${panel('Enviadas e agendadas', table([{ label: 'Notificação', render: b => `<b>${esc(b.title)}</b><div class="small muted">${esc(Object.values(b.segment || {}).join(' · ') || 'Todos')}</div>` }, { label: 'Alcance', num: true, render: b => fmt(b.reach) }, { label: 'Abertura', num: true, render: b => b.reach && b.opens ? pct(b.opens / b.reach * 100) : '—' }, { label: 'Status', render: b => b.status === 'scheduled' ? pill('Agendada ' + fdt(b.scheduled_at), 'amber') : pill('Enviada ' + ago(b.sent_at), 'green') }], list, { emptyText: 'Nenhuma notificação enviada.' }), { flush: true })}</div>
      </div>`;
    const f = $('#bc-form');
    const est = debounce(async () => { const fd = new FormData(f); const seg = { city: fd.get('city'), plan: fd.get('plan'), gender: fd.get('gender'), inactive_days: fd.get('inactive_days'), category: fd.get('category') }; const r = await get(`${ADMIN}/broadcasts/estimate?${qs(seg)}`); this.reach = r ? r.reach : null; $('#bc-reach div').innerHTML = r ? `Vai chegar a cerca de <b>${fmt(r.reach)} pessoas</b> com notificação ativada.` : 'Alcance indisponível.'; }, 300);
    const pv = () => { const fd = new FormData(f); $('#pv-t').textContent = fd.get('title') || 'Título'; $('#pv-b').textContent = fd.get('body') || 'Mensagem'; $('#bc-n').textContent = (fd.get('body') || '').length; };
    f.addEventListener('input', () => { pv(); est(); }); f.addEventListener('change', est); est();
    f.onsubmit = async e => { e.preventDefault(); const fd = new FormData(f); const b = { title: fd.get('title').trim(), body: fd.get('body').trim(), deeplink: fd.get('deeplink'), category: fd.get('category'), scheduled_at: fd.get('scheduled_at') ? new Date(fd.get('scheduled_at')).toISOString() : null, segment: Object.fromEntries(['city', 'plan', 'gender', 'inactive_days'].map(k => [k, fd.get(k)]).filter(([, x]) => x)), reach: this.reach };
      if (!b.title || !b.body) return toast('Preencha título e mensagem.', 'warn');
      if (!await confirmBox({ title: b.scheduled_at ? 'Agendar notificação?' : 'Enviar agora?', text: `Para cerca de ${fmt(this.reach)} pessoas. Não dá para desfazer depois de enviada.`, okLabel: b.scheduled_at ? 'Agendar' : 'Enviar' })) return;
      if (await send(`${ADMIN}/broadcasts`, 'POST', { broadcast: b }, b.scheduled_at ? 'Notificação agendada' : 'Notificação enviada')) this.render($('#view')); };
  }
};

/* ── Perfil e prompts ── */
MODULES.prompts = {
  async render(v) {
    const d = await get(`${ADMIN}/prompts`); const list = (d && d.prompts || []).slice().sort((a, b) => b.answers_count - a.answers_count); this.list = list;
    const best = list.slice().sort((a, b) => b.reply_rate - a.reply_rate)[0];
    v.innerHTML = `${lede(best ? `"${esc(best.text)}" é a pergunta que mais puxa conversa: ${pct(best.reply_rate, 0)} de respostas.` : 'Perguntas do perfil', 'As perguntas que as pessoas escolhem para responder no perfil. Boas perguntas viram assunto e conexão; as do Gold são incentivo para assinar.', `<button id="pr-new" class="btn primary">${ic('plus')} Nova pergunta</button>`)}
      ${panel('', table([{ label: 'Pergunta', render: p => `<b>${esc(p.text)}</b>` }, { label: 'Tema', render: p => pill(p.category) }, { label: 'Plano', render: p => p.gold_only ? pill('Gold', 'gold') : pill('Todos') }, { label: 'Respostas', num: true, render: p => fmt(p.answers_count) }, { label: 'Puxa conversa', num: true, render: p => pct(p.reply_rate, 0) }, { label: 'Ativa', render: p => sw('pr-' + p.id, p.active !== false, `data-pa="${p.id}" aria-label="Ativar pergunta"`) }], list, { onRow: true, emptyText: 'Nenhuma pergunta cadastrada.' }), { flush: true, sub: '"Puxa conversa" = % das vezes em que alguém respondeu à pergunta pelo chat' })}`;
    $('#pr-new').onclick = () => this.edit(null);
    bindRows(v, list, p => this.edit(p));
    v.onchange = async e => { const s = e.target.closest('[data-pa]'); if (!s) return; if (!await send(`${ADMIN}/prompts/${s.dataset.pa}`, 'PATCH', { prompt: { active: s.checked } }, s.checked ? 'Pergunta ativada' : 'Pergunta desativada')) s.checked = !s.checked; };
  },
  edit(p) {
    const isNew = !p; const m = modal(`<div class="modal-b"><h3>${isNew ? 'Nova pergunta' : 'Editar pergunta'}</h3><label class="field mt" style="margin-top:14px"><span>Texto</span><input id="pe-t" class="input" value="${esc(p ? p.text : '')}" maxlength="70" placeholder="Meu lugar favorito na cidade é…"></label><div class="form-grid"><label class="field"><span>Tema</span><select id="pe-c" class="input">${['Cidade', 'Rolê', 'Conexão', 'Personalidade', 'Gostos'].map(c => `<option ${p && p.category === c ? 'selected' : ''}>${c}</option>`).join('')}</select></label><label class="check" style="align-self:end">Só Gold ${sw('pe-g', p && p.gold_only)}</label></div></div><div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="pe-s">Salvar</button></div>`);
    $('#pe-s').onclick = async () => { const b = { prompt: { text: $('#pe-t').value.trim(), category: $('#pe-c').value, gold_only: $('#pe-g').checked, active: p ? p.active : true } }; if (!b.prompt.text) return toast('Escreva a pergunta.', 'warn'); const r = isNew ? await send(`${ADMIN}/prompts`, 'POST', b, 'Pergunta criada') : await send(`${ADMIN}/prompts/${p.id}`, 'PATCH', b, 'Pergunta salva'); if (r) { closeLayers(); this.render($('#view')); } };
  }
};

/* ── Configurações ── */
MODULES.settings = {
  tab: 'app',
  async render(v) {
    v.innerHTML = `${lede('Configurações', 'Regras do app que antes exigiam deploy. Cada mudança fica registrada na auditoria.')}<div class="tabs" id="se-tabs">${[['app', 'App'], ['team', 'Equipe e acessos'], ['legacy', 'Valores avulsos']].map(([k, l]) => `<button data-t="${k}" class="${this.tab === k ? 'on' : ''}">${l}</button>`).join('')}</div><div id="se-body">${skel(6)}</div>`;
    $('#se-tabs').onclick = e => { const b = e.target.closest('button'); if (!b) return; this.tab = b.dataset.t; $$('#se-tabs button').forEach(x => x.classList.toggle('on', x === b)); this.show(); };
    this.show();
  },
  /* Itens 8 e 9: equipe, papéis, remover acesso e a porta do painel */
  async team(b) {
    const d = await get(`${ADMIN}/team`); if (!d) { b.innerHTML = empty('Só o dono e os administradores veem a equipe.'); return; }
    const roles = d.roles || {}, team = d.team || [], owner = !!d.me_owner, me = S.me && S.me.id;
    const roleCell = t => t.role === 'owner' ? pill('Dono', 'gold') : owner && d.roles_supported && t.id !== me ? `<select class="input sm" data-role="${t.id}" aria-label="Papel de ${esc(t.name)}">${t.role === 'admin' ? '<option value="" selected>Administrador (acesso total)</option>' : ''}${Object.entries(roles).map(([k, l]) => `<option value="${k}" ${k === t.role ? 'selected' : ''}>${esc(l)}</option>`).join('')}</select>` : pill(t.role_label || 'Administrador');
    b.innerHTML = panel('Quem acessa a Central', table([
      { label: 'Pessoa', render: t => `<div class="cell-user">${avatar(t, 30)}<div><b>${esc(t.name)}</b><small>${esc(t.email)}</small></div></div>` },
      { label: 'Papel', render: roleCell },
      { label: 'Código no celular', render: t => !d.mfa_available ? pill('Desligado no servidor', 'amber') : t.mfa ? pill('Ativo', 'green') : pill('Ativa ao entrar', 'amber') },
      { label: 'Último acesso', render: t => t.last_seen_at ? 'há ' + ago(t.last_seen_at) : 'nunca entrou' },
      { label: '', render: t => owner && t.role !== 'owner' && t.id !== me ? `<button class="btn sm danger" data-rmv="${t.id}">Remover acesso</button>` : '' }
    ], team, { stack: true }), { flush: true, id: 'eq', act: owner ? `<button class="btn sm primary" id="tm-add">${ic('plus')} Convidar</button>` : '', sub: owner ? '' : 'Só o dono convida, remove e muda o papel das pessoas.' })
      + `<div class="grid g2 mt">${panel('O que cada papel pode fazer', `<div class="small">${[['Dono', 'Tudo. Só o dono convida, remove pessoas e muda papéis.'], ['Financeiro', 'Receita, mimos, carteira, saques, estornos e planos. Não vê documentos.'], ['Atendimento', 'Contas, verificação, denúncias, stories, segurança e fotos. Não vê dinheiro.'], ['Conteúdo do site', 'Só Visitas e Editar site (telas em construção). Não vê saques nem documentos.'], ['Administrador', 'Quem já era administrador antes dos papéis: vê todas as telas, mas não faz o que é só do dono.']].map(([x, z]) => `<div style="padding:8px 0;border-top:1px solid var(--line-2)"><b>${x}</b><div class="muted">${z}</div></div>`).join('')}</div>`, { id: 'papeis' })}
      ${panel('A porta do painel', `<div class="stack" style="gap:8px">${[['Trava depois de 5 senhas erradas', 'A entrada fecha por 15 minutos e avisa o dono.', true], ['Código no celular, além da senha', d.mfa_available ? 'Obrigatório para todos. Na primeira entrada aparece o QR Code.' : 'Falta rodar o SQL da migration 20261229120000.', d.mfa_available], ['O acesso vence em 12 horas', 'Depois disso, senha e código de novo.', true], ['Aviso de aparelho novo e de preço alterado', 'O dono recebe no celular e por e-mail.', true]].map(([x, z, ok]) => `<div class="check" style="cursor:default"><span>${x}<small>${z}</small></span><span style="margin-left:auto;color:var(${ok ? '--green' : '--amber'})">${ic(ok ? 'check' : 'alert')}</span></div>`).join('')}</div>`, { id: 'porta' })}</div>`;
    b.onchange = async e => { const sel = e.target.closest('[data-role]'); if (!sel || !sel.value) return; const t = team.find(x => x.id == sel.dataset.role); if (await send(`${ADMIN}/team/${t.id}`, 'PATCH', { member: { role: sel.value } }, `${t.name}: agora é ${roles[sel.value]}`)) this.team(b); else this.team(b); };
    b.onclick = async e => { const x = e.target.closest('[data-rmv]'); if (!x) return; const t = team.find(m => m.id == x.dataset.rmv); if (!await confirmBox({ title: `Remover o acesso de ${t.name}?`, text: 'A pessoa sai da Central na hora, em todos os aparelhos. A conta dela no app continua normal. Fica registrado na Auditoria.', okLabel: 'Remover acesso', danger: true })) return; if (await send(`${ADMIN}/team/${t.id}`, 'DELETE', null, `${t.name} não entra mais na Central`)) this.team(b); };
    const add = $('#tm-add'); if (add) add.onclick = () => { modal(`<div class="modal-b"><h3>Convidar para a Central</h3><label class="field" style="margin-top:14px"><span>E-mail</span><input id="tm-e" class="input" type="email"></label><label class="field"><span>Papel</span><select id="tm-r" class="input">${Object.entries(roles).map(([k, l]) => `<option value="${k}">${esc(l)}</option>`).join('')}</select><div class="hint">A pessoa precisa já ter conta no GeoMatch com esse e-mail. Na primeira entrada ela ativa o código no celular.</div></label></div><div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="tm-s">Dar acesso</button></div>`); $('#tm-s').onclick = async () => { const m = { email: $('#tm-e').value.trim(), role: $('#tm-r').value }; if (!m.email) return toast('Informe o e-mail.', 'warn'); if (await send(`${ADMIN}/team`, 'POST', { member: m }, 'Acesso dado')) { closeLayers(); this.team(b); } }; };
  },
  async show() {
    const b = $('#se-body');
    if (this.tab === 'legacy') { b.innerHTML = panel('Valores avulsos', `<p class="muted" style="margin-top:0">Os preços de compras avulsas continuam na tela antiga enquanto o backend não expõe um endpoint JSON para eles.</p><a class="btn primary" href="/admin/settings" target="_blank" rel="noopener">${ic('ext')} Abrir configurações de valores avulsos</a>`); return; }
    if (this.tab === 'team') return this.team(b);
    const d = await get(`${ADMIN}/app_settings`); const s = d && d.settings || {};
    const num = (k, l, h = '', step = 1, lim = '') => `<label class="field"><span>${l}</span><input class="input num" data-k="${k}" type="number" step="${step}" ${lim} value="${esc(s[k] ?? '')}">${h ? `<div class="hint">${h}</div>` : ''}</label>`;
    const tog = (k, l, h = '') => `<label class="check"><span>${l}${h ? `<small>${h}</small>` : ''}</span>${sw('st-' + k, !!s[k], `data-k="${k}"`)}</label>`;
    b.innerHTML = `<div class="grid g2">
      ${panel('Mapa e limites do plano Free', `<div class="form-grid">${num('map_radius_m', 'Raio do mapa (metros)', 'De 50 a 300 m. 300 m é o limite do sistema e o que a Política de Privacidade promete: para passar disso, a Política precisa mudar antes.', 1, 'min="50" max="300"')}${num('free_likes_per_day', 'Ois a cada 5 h (Free)', 'Hoje: 47. Regra de negócio: mude com cuidado.')}${num('free_messages_per_day', 'Mensagens a cada 24 h (Free)', 'Hoje: 3. Créditos avulsos liberam mais.')}${num('max_photos', 'Fotos no perfil (máx.)')}</div>`)}
      ${panel('Recursos ligados', `<div class="stack" style="gap:8px">${tog('mimos_enabled', 'Mimos')}${tog('wallet_enabled', 'Carteira (depósito e saque)')}${tog('stories_enabled', 'Stories')}${tog('voice_messages_enabled', 'Mensagens de voz')}${tog('city_search_enabled', 'Busca por outras cidades')}</div>`)}
      ${panel('Verificação de identidade', `<div class="form-grid">${num('kyc_ai_auto_approve_threshold', 'Aprovação automática pela IA acima de', 'De 0 a 1. Ex.: 0,9 = só aprova sozinho quando a IA tem 90%+ de certeza.', 0.01)}${num('stories_hours', 'Duração do story (horas)')}</div>`)}
      ${panel('Versão do app e manutenção', `<div class="small muted" style="margin-bottom:10px">Quem abre uma versão abaixo da <b>obrigatória</b> só continua depois de atualizar: use só para defeito grave ou segurança. Abaixo da <b>mais nova</b>, aparece um aviso que dá para fechar. Campo vazio, sem aviso.</div><div class="form-grid"><label class="field"><span>Android · obrigatória</span><input class="input" data-k="min_android_version" placeholder="ex.: 2.4.0" value="${esc(s.min_android_version || '')}"></label><label class="field"><span>Android · mais nova (aviso leve)</span><input class="input" data-k="latest_android_version" placeholder="ex.: 2.5.0" value="${esc(s.latest_android_version || '')}"></label><label class="field"><span>iPhone · obrigatória</span><input class="input" data-k="min_ios_version" value="${esc(s.min_ios_version || '')}"></label><label class="field"><span>iPhone · mais nova (aviso leve)</span><input class="input" data-k="latest_ios_version" value="${esc(s.latest_ios_version || '')}"></label></div>${tog('maintenance_mode', 'Modo manutenção', 'Mostra um aviso e bloqueia o uso. Só em emergência.')}`)}
    </div><div class="row mt" style="justify-content:flex-end"><button id="st-save" class="btn primary">Salvar configurações</button></div>`;
    $('#st-save').onclick = async () => { const out = {}; $$('[data-k]', b).forEach(el => { const k = el.dataset.k; out[k] = el.type === 'checkbox' ? el.checked : el.type === 'number' ? +el.value : el.value.trim(); }); if (out.map_radius_m < 50 || out.map_radius_m > 300) return toast('O raio do mapa vai de 50 a 300 metros.', 'warn'); if (out.maintenance_mode && !s.maintenance_mode && !await confirmBox({ title: 'Ligar o modo manutenção?', text: 'Ninguém consegue usar o app enquanto estiver ligado.', okLabel: 'Ligar', danger: true })) return; await send(`${ADMIN}/app_settings`, 'PATCH', { settings: out }, 'Configurações salvas'); };
  }
};

/* ── Auditoria ── */
const LOG_L = { visits_toggled: 'Contagem de visitas', site_draft_saved: 'Rascunho do site salvo', site_draft_discarded: 'Rascunho do site descartado', site_preview_opened: 'Prévia do site aberta', site_published: 'Site publicado', site_restored: 'Site voltou a uma versão anterior', site_asset_uploaded: 'Foto ou vídeo do site enviado', site_link_created: 'Link de divulgação criado', site_link_updated: 'Link de divulgação alterado', plan_change: 'Mudança de plano', ban_user: 'Banimento', unban_user: 'Reativação', verify_user: 'Verificação aprovada', reject_photo: 'Verificação recusada', resolve_report: 'Denúncia resolvida', payout_approved: 'Saque aprovado', payout_rejected: 'Saque recusado', mimo_item_updated: 'Mimo alterado', mimo_settings_updated: 'Regras de mimos', broadcast_sent: 'Push enviado', story_removed: 'Story removido', refund: 'Estorno de mimo', settings_updated: 'Configuração alterada', payout_paid: 'Saque marcado como pago', reopen_report: 'Denúncia reaberta', plan_created: 'Plano criado', plan_updated: 'Plano alterado', plan_deactivated: 'Plano desativado', mimo_item_created: 'Mimo criado', mimo_item_archived: 'Mimo excluído', mimo_category_created: 'Categoria de mimo criada', mimo_category_updated: 'Categoria de mimo alterada', mimo_categories_reordered: 'Ordem das categorias', mimo_bulk_price: 'Reajuste de preços', prompt_created: 'Pergunta criada', prompt_updated: 'Pergunta alterada', panic_followed_up: 'Pânico acompanhado', admin_granted: 'Acesso de admin dado', kyc_reanalyze: 'Verificação reenviada à IA', kyc_undo_rejection: 'Recusa de verificação desfeita', kyc_documents_listed: 'Documentos de verificação abertos na lista', live_map_exact: 'Posição exata no mapa ao vivo', admin_removed: 'Acesso à Central removido', admin_role: 'Papel na Central alterado', admin_login: 'Entrada na Central', login_locked: 'Entrada travada (senhas erradas)', photo_approved: 'Foto liberada', photo_blocked: 'Foto barrada', photo_filter_settings: 'Filtro de fotos alterado', users_exported: 'Lista de usuários baixada', plan_rules_updated: 'Regras de plano alteradas', coupon_created: 'Cupom criado', coupon_updated: 'Cupom alterado', coupon_batch_downloaded: 'Códigos de cupom baixados', ad_created: 'Anúncio criado', ad_updated: 'Anúncio alterado', ad_removed: 'Anúncio tirado do ar', ads_settings_updated: 'Regras dos anúncios alteradas', partner_created: 'Parceiro cadastrado', partner_updated: 'Parceiro alterado', partner_access_rotated: 'Acesso da loja gerado', partner_codes_imported: 'Códigos da loja importados', partner_paid: 'Parceiro marcado como pago', vouchers_toggled: 'Vouchers ligados/desligados' };
MODULES.logs = {
  f: {}, page: 1,
  async render(v) {
    v.innerHTML = `${lede('Auditoria', 'Quem fez o quê, quando. Ninguém apaga esta lista: é a proteção da empresa e de quem trabalha nela.')}<section class="panel"><div class="toolbar"><select id="lg-a" class="input sm"><option value="">Todas as ações</option>${Object.entries(LOG_L).map(([k, l]) => `<option value="${k}">${l}</option>`).join('')}</select><input id="lg-u" class="input sm" placeholder="ID do alvo" inputmode="numeric"></div><div id="lg-tbl">${skel(8)}</div></section>`;
    $('#lg-a').onchange = e => { this.f.log_action = e.target.value; this.load(1); };
    $('#lg-u').addEventListener('input', debounce(e => { this.f.user_id = $('#lg-u').value.trim(); this.load(1); }));
    bindPager($('#lg-tbl'), p => this.load(p)); await this.load(1);
  },
  async load(p) {
    const d = await get(`${ADMIN}/logs?page=${p}&${qs(this.f)}`); if (!d) { $('#lg-tbl').innerHTML = empty('Erro ao carregar.'); return; }
    const det = x => { if (!x || typeof x !== 'object') return '—'; if (x.from_plan && x.to_plan) return `${esc(x.from_plan)} → ${esc(x.to_plan)}`; return Object.entries(x).map(([k, z]) => `${esc(k)}: ${esc(z)}`).join(' · ') || '—'; };
    $('#lg-tbl').innerHTML = table([{ label: 'Quando', render: l => `<span class="small">${fdt(l.created_at)}</span>` }, { label: 'Quem', render: l => `<b>${esc(l.admin_name || '—')}</b><div class="small muted">${esc(l.admin_email || '')}</div>` }, { label: 'Ação', render: l => pill(LOG_L[l.action] || l.action, 'gold') }, { label: 'Alvo', render: l => `${esc(l.target_type)} <span class="muted">#${esc(l.target_id)}</span>` }, { label: 'Detalhes', render: l => `<span class="small">${det(l.details)}</span>` }], d.logs || [], { emptyText: 'Nenhuma ação registrada.', stack: true }) + pager(d.pagination);
  }
};

/* ── Sistema ── */
MODULES.system = {
  async render(v) {
    const d = await get(`${ADMIN}/performance`); if (!d) { v.innerHTML = empty('Indisponível.'); return; }
    const db = d.database || {}, ap = d.app || {}, jb = d.jobs || {};
    const okk = db.status === 'ok';
    v.innerHTML = `${lede(okk ? 'Tudo funcionando.' : 'Atenção: banco de dados com problema.', 'Saúde técnica do servidor. Se algo aqui ficar vermelho, o app inteiro sente.')}
      <div class="grid g4">${kpi({ label: 'Banco de dados', value: `<span style="color:${okk ? 'var(--green)' : 'var(--red)'}">${okk ? 'Online' : 'Offline'}</span>`, foot: `Latência ${db.latency_ms != null ? fmt1(db.latency_ms) + ' ms' : '—'}` })}${kpi({ label: 'Conexões em uso', value: `${fmt(db.pool && db.pool.busy)} / ${fmt(db.pool && db.pool.size)}`, foot: 'Pool do banco' })}${kpi({ label: 'Disponibilidade', value: ap.uptime_pct != null ? pct(ap.uptime_pct, 2) : '—', foot: '30 dias' })}${kpi({ label: 'Tempo de resposta p95', value: ap.p95_ms != null ? fmt(ap.p95_ms) + ' ms' : '—' })}</div>
      <div class="grid g4 mt">${kpi({ label: 'Erros · 24 h', value: fmt(ap.errors_24h) })}${kpi({ label: 'Fila de tarefas', value: fmt(jb.queued), foot: jb.latency_s != null ? 'atraso ' + fmt1(jb.latency_s) + ' s' : '' })}${kpi({ label: 'Tarefas com falha · 24 h', value: fmt(jb.failed_24h) })}${kpi({ label: 'Cache', value: esc(db.cache_adapter || '—'), foot: esc(ap.version || '') })}</div>
      <div class="callout mt">${ic('info')}<div>Hospedagem atual: Render. Em plano gratuito/básico o servidor "dorme" e a primeira abertura demora. Antes de qualquer campanha grande, suba para uma instância sempre ligada e ative alertas de erro (Sentry ou similar).</div></div>`;
  }
};
