/* ═══════════ CRESCIMENTO: Crescimento · Engajamento ═══════════ */
MODULES.growth = {
  days: 30,
  async render(v) {
    v.innerHTML = `${lede('Crescimento', 'Do cadastro à primeira conversa: onde as pessoas entram, onde travam e quem volta.', seg('g-days', [[7, '7 dias'], [30, '30 dias'], [90, '90 dias']], this.days))}<div id="g-body">${skel(8)}</div>`;
    bindSeg('g-days', d => { this.days = +d; this.load(); });
    await this.load();
  },
  async load() {
    const to = localYMD(), from = localYMD(new Date(Date.now() - (this.days - 1) * 864e5));
    const [an, fu] = await Promise.all([get(`${ADMIN}/analytics?from=${from}&to=${to}`), get(`${ADMIN}/funnel?days=${this.days}`)]);
    const b = $('#g-body'); if (!an) { b.innerHTML = empty('Não foi possível carregar.'); return; }
    const steps = fu && fu.steps || [];
    const worst = steps.slice(1).map((s, i) => ({ s, drop: 1 - s.count / steps[i].count })).sort((a, z) => z.drop - a.drop)[0];
    b.innerHTML = `
      <div class="grid g4">${kpi({ label: 'Novos no período', value: fmt(an.growth.total_period), icon: 'users' })}${kpi({ label: 'Retenção D1', value: pct(an.retention.d1.rate), foot: 'base ' + fmt(an.retention.d1.base) })}${kpi({ label: 'Retenção D7', value: pct(an.retention.d7.rate), foot: 'base ' + fmt(an.retention.d7.base) })}${kpi({ label: 'Retenção D30', value: pct(an.retention.d30.rate), foot: 'base ' + fmt(an.retention.d30.base) })}</div>
      <div class="grid g-2-1 mt">
        ${panel('Funil de ativação', steps.length ? `<div class="funnel">${steps.map((s, i) => { const p = s.count / steps[0].count * 100; const drop = i ? (1 - s.count / steps[i - 1].count) * 100 : 0; return `<div class="f-step"><span>${esc(s.label)}</span><span class="track"><span class="fill" style="width:${p.toFixed(1)}%"></span></span><span class="v">${fmt(s.count)} <span class="faint small">${pct(p, 0)}</span></span><span class="drop">${i ? '−' + pct(drop, 0) : ''}</span></div>`; }).join('')}</div>${worst ? `<div class="callout warn mt">${ic('alert')}<div><b>Maior perda: "${esc(worst.s.label)}"</b> (−${pct(worst.drop * 100, 0)} em relação à etapa anterior). É a etapa que mais vale atacar agora.</div></div>` : ''}` : empty('Funil indisponível', 'O backend ainda não envia /admin/funnel.'), { sub: 'Pessoas que se cadastraram no período e chegaram a cada etapa' })}
        ${panel('Assinantes por plano', '<div class="fig"><canvas id="g-plans"></canvas></div>')}
      </div>
      ${panel('Novos usuários por dia', '<div class="fig lg"><canvas id="g-line"></canvas></div>', { cls: 'mt' })}
      ${panel('Contas com comportamento de robô', `<div id="g-bots"></div>`, { cls: 'mt', flush: true, sub: 'Mais de 500 curtidas na última hora. Revise e bana se for automação.' })}`;
    const dl = an.growth.daily || [];
    lineChart('g-line', dl.map(d => shortDate(d.date)), [{ label: 'Cadastros', data: dl.map(d => d.count) }]);
    const bp = an.demographics && an.demographics.by_plan || {};
    donut('g-plans', Object.keys(bp), Object.values(bp), Object.keys(bp).map(k => k === 'Gold' ? cssv('--gold') : k === 'Plus' ? cssv('--blue') : cssv('--line')));
    const bots = an.bot_alerts || [];
    $('#g-bots').innerHTML = table([{ label: 'Conta', render: a => `<b>${esc(a.name || '—')}</b><div class="small muted">${esc(a.email || '')}</div>` }, { label: 'Curtidas/hora', num: true, render: a => `<b style="color:var(--red)">${fmt(a.like_count_1h)}</b>` }, { label: '', render: a => `<button class="btn sm danger" data-ban="${a.user_id}">Banir</button>` }], bots, { emptyText: 'Nenhum alerta agora.' });
    $('#g-bots').onclick = async e => { const id = e.target.closest('[data-ban]'); if (!id) return; if (await confirmBox({ title: 'Banir esta conta?', text: 'Ela perde o acesso na hora.', okLabel: 'Banir', danger: true })) send(`${ADMIN}/users/${id.dataset.ban}/ban`, 'PATCH', null, 'Conta banida'); };
  }
};

MODULES.engagement = {
  days: 30,
  async render(v) {
    v.innerHTML = `${lede('Engajamento e comportamento', 'Quem conversa, quem responde, em que horário e quais recursos do app as pessoas realmente usam.', seg('e-days', [[7, '7 dias'], [30, '30 dias'], [90, '90 dias']], this.days) + `<input id="e-city" class="input sm" placeholder="Cidade" style="width:140px"><button id="e-csv" class="btn sm">${ic('download')} CSV</button>`)}<div id="e-body">${skel(8)}</div>`;
    bindSeg('e-days', d => { this.days = +d; this.load(); });
    $('#e-city').addEventListener('input', debounce(() => this.load(), 500));
    $('#e-csv').onclick = () => this.csv();
    await this.load();
  },
  async load() {
    const city = $('#e-city') ? $('#e-city').value.trim() : '';
    const [d, fa] = await Promise.all([get(`${ADMIN}/engagement?days=${this.days}&${qs({ city })}`), get(`${ADMIN}/feature_adoption?days=${this.days}`)]);
    const b = $('#e-body'); if (!d) { b.innerHTML = empty('Não foi possível carregar.'); return; } this.data = d;
    const G = [...(d.by_gender || [])]; const gc = g => g === 'male' ? cssv('--blue') : g === 'female' ? '#C25B7A' : cssv('--gold');
    const rank = (arr, fn) => (arr || []).length ? `<div>${arr.map((u, i) => `<div class="row" style="padding:7px 0;border-top:1px solid var(--line-2);gap:10px;flex-wrap:nowrap"><span class="num faint" style="width:20px">${i + 1}</span>${avatar({ name: u.username }, 26)}<span style="flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(u.username)} <span class="small muted">${esc(u.plan || '')}</span></span><b class="num">${fn(u)}</b></div>`).join('')}</div>` : empty('Sem dados');
    b.innerHTML = `
      <div class="grid g4">${kpi({ label: 'Usuários ativos', value: fmt(d.kpis.active_users) })}${kpi({ label: 'Taxa de match', value: pct(d.kpis.match_rate) })}${kpi({ label: 'Mensagens', value: kfmt(d.kpis.total_messages) })}${kpi({ label: 'Curtidas', value: kfmt(d.kpis.total_likes) })}</div>
      <div class="grid g2 mt">
        ${panel('Uso de recursos do app', fa ? bars(fa.features.map(f => ({ t: f.label, v: f.pct, label: pct(f.pct, 0) })), { max: 100 }) : empty('Indisponível', 'O backend ainda não envia /admin/feature_adoption.'), { sub: '% dos usuários ativos que usaram cada recurso no período' })}
        ${panel('Uso por turno (horário de Brasília)', '<div class="fig"><canvas id="e-shift"></canvas></div>')}
      </div>
      <div class="grid g3 mt">
        ${panel('Mensagens por gênero', '<div class="fig sm"><canvas id="e-msgs"></canvas></div>')}
        ${panel('Taxa de match por gênero', bars((d.swipe_stats || []).map(s => ({ t: GENDER[s.gender] || s.gender, v: s.match_rate, label: pct(s.match_rate), c: gc(s.gender) })), { max: 50 }))}
        ${panel('Tempo médio de resposta', bars((d.response_time || []).map(r => ({ t: GENDER[r.gender] || r.gender, v: r.avg_minutes, label: r.avg_formatted || fmt1(r.avg_minutes) + ' min', c: gc(r.gender) }))))}
      </div>
      <div class="grid g4 mt">
        ${panel('Mais engajados', rank(d.top_rankings.top_engaged, u => fmt(u.score) + ' pts'))}
        ${panel('Mais curtidos', rank(d.top_rankings.top_liked, u => fmt(u.score)))}
        ${panel('Mais curtem', rank(d.top_rankings.top_liking, u => fmt(u.score)))}
        ${panel('Respondem mais rápido', rank(d.top_rankings.top_responders, u => fmt1(u.avg_minutes) + ' min'))}
      </div>`;
    const order = ['Manhã', 'Tarde', 'Noite', 'Madrugada']; const sh = order.map(s => (d.by_shift || []).find(x => x.shift === s) || { shift: s, messages: 0, active_users: 0 });
    barChart('e-shift', order, [{ label: 'Mensagens', data: sh.map(x => x.messages) }, { label: 'Usuários', data: sh.map(x => x.active_users), color: cssv('--line') }]);
    barChart('e-msgs', G.map(g => GENDER[g.gender] || g.gender), [{ label: 'Mensagens', data: G.map(g => g.messages_sent), colors: G.map(g => gc(g.gender)) }]);
  },
  csv() { const d = this.data; if (!d) return; const L = ['Métrica,Valor', `Usuários ativos,${d.kpis.active_users}`, `Taxa de match,${d.kpis.match_rate}`, `Mensagens,${d.kpis.total_messages}`, `Curtidas,${d.kpis.total_likes}`, '', 'Gênero,Ativos,Mensagens,Curtidas'].concat((d.by_gender || []).map(g => `${g.gender},${g.active_users},${g.messages_sent},${g.likes_given}`), ['', 'Turno,Mensagens,Usuários'], (d.by_shift || []).map(s => `${s.shift},${s.messages},${s.active_users}`)); downloadText(L.join('\n'), `geomatch_engajamento_${localYMD()}.csv`); }
};
