/* ═══════════ SITE: Visitas (etapa 4 do painel ADM 2) · Editar site (etapa 5) ═══════════ */

const SRC_COLOR = { instagram: '#C13584', google: '#4285F4', whatsapp: '#25D366', facebook: '#1877F2', tiktok: '#111111', ad: 'var(--amber)', link: 'var(--gold)', share: '#7C4DFF', direct: 'var(--ink-2)', other: 'var(--muted)' };
const fmtSec = s => { s = Math.round(s || 0); if (s < 60) return `${s} s`; const m = Math.floor(s / 60), r = s % 60; return r ? `${m} min ${r} s` : `${m} min`; };
const pctOf = (n, d) => d ? n / d * 100 : 0;

MODULES.visits = {
  preset: '7d', from: '', to: '',
  qs() { return this.preset === 'custom' ? `preset=custom&from=${this.from}&to=${this.to}` : `preset=${this.preset}`; },

  async render(v) {
    v.innerHTML = `${lede('Visitas do site', 'Quantas pessoas entraram no site, de onde vieram, o que clicaram e quantas criaram conta. Só números somados: o nome só aparece quando a pessoa cria conta, e nem assim aparece aqui.')}<div id="vs-toggle"></div>
      <div class="row between mt" style="flex-wrap:wrap;gap:10px">${seg('vs-p', [['today', 'Hoje'], ['7d', '7 dias'], ['30d', '30 dias'], ['custom', 'Datas']], this.preset)}
        <div class="row" style="gap:8px;flex-wrap:wrap"><span id="vs-dates" class="row" style="gap:6px${this.preset === 'custom' ? '' : ';display:none'}"><input type="date" id="vs-from" class="input sm" value="${esc(this.from)}" aria-label="De"><input type="date" id="vs-to" class="input sm" value="${esc(this.to)}" aria-label="Até"><button class="btn sm" id="vs-apply">Ver</button></span><button class="btn sm" id="vs-csv">${ic('download')} Baixar planilha</button></div></div>
      <div id="vs-body" class="mt">${skel(8)}</div>`;
    bindSeg('vs-p', p => { this.preset = p; $('#vs-dates').style.display = p === 'custom' ? '' : 'none'; if (p !== 'custom') this.load(); });
    $('#vs-apply').onclick = () => { this.from = $('#vs-from').value; this.to = $('#vs-to').value; if (!this.from || !this.to || this.from > this.to) return toast('Escolha a data de início e a de fim.', 'warn'); this.load(); };
    $('#vs-csv').onclick = async () => { const r = await api(`${ADMIN}/visits/export?${this.qs()}`); if (r && r.data instanceof Blob) { const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(r.data), download: `geomatch_visitas_${localYMD()}.csv` }); document.body.appendChild(a); a.click(); a.remove(); } };
    await this.load();
  },

  toggle(st) {
    const box = $('#vs-toggle'); if (!box) return;
    if (!st || !st.available) { box.innerHTML = `<div class="callout warn">${ic('alert')}<div><b>Falta criar as tabelas.</b> Rode no banco o SQL da migration 20261229180000 (visitas do site). Até lá nada é contado e o site segue igual.</div></div>`; return; }
    box.innerHTML = `<div class="callout ${st.enabled ? '' : 'warn'}">${ic(st.enabled ? 'check' : 'alert')}<div>${st.enabled
      ? '<b>Contagem ligada.</b> Sem cookies, sem guardar o IP e sem contar robôs, o vigia de queda ou a equipe. Os números de visitantes são aproximados.'
      : '<b>Contagem desligada.</b> Antes de ligar, a Política de Privacidade precisa dizer que o site conta as visitas (de onde a pessoa veio, aparelho, cidade aproximada e o que tocou), sem cookies, sem guardar o IP e sem passar a ninguém.'}${st.geo_ready ? '' : '<br><span class="small muted">Cidade e estado: falta instalar a base gratuita de cidades (GeoLite2 City) no servidor. Sem ela, essa parte fica vazia.</span>'}</div>${st.can_toggle ? `<button class="btn sm ${st.enabled ? '' : 'primary'}" id="vs-onoff" style="margin-left:auto;flex-shrink:0">${st.enabled ? 'Desligar' : 'Ligar contagem'}</button>` : ''}</div>`;
    const b = $('#vs-onoff'); if (!b) return;
    b.onclick = async () => {
      if (st.enabled) { const ok = await confirmBox({ title: 'Desligar a contagem?', text: 'O site para de contar visitas agora. Os números já contados continuam aqui.', okLabel: 'Desligar' }); if (!ok) return; const r = await send(`${ADMIN}/visits/settings`, 'PATCH', { enabled: false }, 'Contagem desligada'); if (r) this.load(); return; }
      const ok = await confirmBox({ title: 'Ligar a contagem de visitas?', text: 'Confirme que a Política de Privacidade publicada no site já fala da contagem de visitas. Sem isso, não ligue.', okLabel: 'A Política já foi atualizada, ligar' });
      if (!ok) return; const r = await send(`${ADMIN}/visits/settings`, 'PATCH', { enabled: true, policy_updated: true }, 'Contagem ligada'); if (r) this.load();
    };
  },

  async load() {
    const box = $('#vs-body'); if (!box) return; box.innerHTML = skel(8);
    const r = await api(`${ADMIN}/visits?${this.qs()}`);
    const d = r && r.data;
    if (!r || !r.ok) { this.toggle(d && d.settings); box.innerHTML = empty(d && d.error ? d.error : 'Não foi possível carregar as visitas.'); return; }
    this.toggle(d.settings);
    const k = d.kpis; const downloads = (d.clicks || []).filter(c => c.key === 'ios' || c.key === 'android').reduce((a, c) => a + c.clicks, 0);
    const per = d.from === d.to ? fdate(d.from) : `${fdate(d.from)} a ${fdate(d.to)}`;
    box.innerHTML = `
      <div class="small muted" style="margin-bottom:10px">${esc(per)} · comparado com o período anterior de mesmo tamanho</div>
      <div class="grid g4">
        ${kpi({ label: 'Visitas', value: fmt(k.visits), foot: delta(k.visits, k.visits_prev) + ' vs. anterior', hero: true, icon: 'eye' })}
        ${kpi({ label: 'Visitantes (aprox.)', value: fmt(k.visitors), foot: delta(k.visitors, k.visitors_prev) + ' · aparelhos diferentes' })}
        ${kpi({ label: 'No site agora', value: fmt(k.online_now), foot: 'Últimos 5 minutos' })}
        ${kpi({ label: 'Tempo médio no site', value: fmtSec(k.avg_seconds), foot: delta(k.avg_seconds, k.avg_seconds_prev) })}
      </div>
      <div class="grid g4 mt">
        ${kpi({ label: 'Criaram conta', value: fmt(k.signups), foot: delta(k.signups, k.signups_prev) + ` · ${pct(pctOf(k.signups, k.visits))} das visitas` })}
        ${kpi({ label: 'Assinaram Plus ou Gold', value: fmt(k.subscribed), foot: delta(k.subscribed, k.subscribed_prev) })}
        ${kpi({ label: 'Toques em baixar', value: fmt(downloads), foot: 'iPhone + Android' })}
        ${kpi({ label: 'Compartilharam', value: fmt((d.shares || []).reduce((a, s) => a + s.clicks, 0)), foot: `${fmt((d.shares || []).reduce((a, s) => a + s.visits, 0))} visitas chegaram por esses links` })}
      </div>
      <div class="grid g-2-1 mt">
        ${panel('Visitas por dia', '<div class="fig"><canvas id="vs-line"></canvas></div>', { sub: 'Visitas e visitantes' })}
        ${panel('Resultado', this.funnel(d.funnel), { sub: 'Da visita à assinatura' })}
      </div>
      <div class="grid g2 mt">
        ${panel('De onde vieram', bars((d.sources || []).map(s => ({ t: s.label, v: s.visits, c: SRC_COLOR[s.key], label: `${fmt(s.visits)}${s.signups ? ` · ${fmt(s.signups)} contas` : ''}` }))), { sub: 'Link direto inclui quem digitou o endereço e quem veio do WhatsApp sem marca' })}
        ${panel('Links de divulgação', `<div id="vs-links">${skel(3)}</div>`, { act: `<button class="btn sm primary" id="vs-newlink">${ic('plus')} Novo link</button>`, flush: true })}
      </div>
      <div class="grid g3 mt">
        ${panel('Cidade e estado', d.cities && d.cities.length ? bars(d.cities.map(c => ({ t: c.state ? `${c.city}/${c.state}` : c.city, v: c.visits }))) : empty(d.settings && d.settings.geo_ready ? 'Sem visitas com cidade no período' : 'Falta a base de cidades no servidor', d.settings && d.settings.geo_ready ? '' : ' (GeoLite2 City, gratuita). Sem ela, o resto da tela funciona.'), { sub: 'Aproximada, pela base local' })}
        ${panel('Aparelho', bars((d.devices || []).map(x => ({ t: x.label, v: x.visits, label: `${fmt(x.visits)} · ${pct(pctOf(x.visits, k.visits), 0)}` }))))}
        ${panel('Cliques', bars((d.clicks || []).map(c => ({ t: c.label, v: c.clicks }))), { sub: 'Toques nos botões do site' })}
      </div>
      <div class="grid g2 mt">
        ${panel('Páginas mais vistas', table([{ label: 'Página', render: p => `<code>${esc(p.page)}</code>` }, { label: 'Vezes', num: true, render: p => fmt(p.views) }], d.pages || [], { emptyText: 'Nenhuma página vista no período.' }), { flush: true })}
        ${panel('Onde param na página inicial', this.reach(d.sections, d.scroll), { sub: 'De quem abriu a página inicial' })}
      </div>
      <div class="grid g-2-1 mt">
        ${panel('Dias e horários', this.heat(d.hours), { sub: 'Visitas por dia da semana e hora (Brasília)' })}
        ${panel('Vídeo e compartilhamentos', `<div class="grid g2" style="gap:10px">${kpi({ label: 'Deram play', value: fmt(d.video.plays) })}${kpi({ label: 'Viram até o fim', value: fmt(d.video.completes), foot: d.video.plays ? pct(pctOf(d.video.completes, d.video.plays), 0) + ' de quem deu play' : '' })}</div><div class="mt">${table([{ label: 'Compartilhar por', k: 'label' }, { label: 'Toques', num: true, render: s => fmt(s.clicks) }, { label: 'Visitas que vieram', num: true, render: s => fmt(s.visits) }], d.shares || [])}</div>`)}
      </div>
      <div class="callout mt">${ic('info')}<div><b>O que não dá para saber.</b> A tela mostra números, não quem visitou. Sem cookies, duas pessoas com o mesmo modelo de celular na mesma rede podem contar como um visitante só. Quem copia o endereço da barra em vez de usar o botão Compartilhar não entra em Compartilhamentos. A conta só é ligada à visita quando é criada no mesmo aparelho, em até 30 minutos.</div></div>`;
    const dl = d.daily || [];
    lineChart('vs-line', dl.map(x => shortDate(x.date)), [{ label: 'Visitas', data: dl.map(x => x.visits) }, { label: 'Visitantes', data: dl.map(x => x.visitors), dash: [4, 4] }]);
    $('#vs-newlink').onclick = () => this.editLink();
    this.loadLinks(d.links || []);
  },

  funnel(steps = []) {
    const top = steps.length ? steps[0].count : 0;
    return `<div class="stack" style="gap:10px">${steps.map((s, i) => `<div><div class="row between small"><span>${esc(s.label)}</span><b>${fmt(s.count)}${i ? ` <span class="muted" style="font-weight:500">· ${pct(pctOf(s.count, top), 1)}</span>` : ''}</b></div><div class="track" style="height:8px;border-radius:6px;background:var(--surface-2);margin-top:5px;overflow:hidden"><span style="display:block;height:100%;width:${top ? Math.max(2, s.count / top * 100).toFixed(1) : 0}%;background:var(--gold);border-radius:6px"></span></div></div>`).join('')}</div>`;
  },

  reach(sections, scroll) {
    const base = (scroll && scroll.home_visits) || (sections && sections.home_visits) || 0;
    if (!base) return empty('Ninguém abriu a página inicial no período.');
    const depth = (scroll.depths || []).map(x => ({ t: `Rolou ${x.depth}%`, v: x.visits, label: pct(pctOf(x.visits, base), 0) }));
    const secs = ((sections && sections.items) || []).slice(0, 10).map(x => ({ t: x.section, v: x.visits, label: pct(pctOf(x.visits, base), 0) }));
    return `${bars(depth, { max: base })}<div class="small muted" style="margin:14px 0 6px">Seções que apareceram na tela</div>${secs.length ? bars(secs, { max: base }) : empty('Sem seções contadas.')}`;
  },

  heat(h) {
    if (!h || !h.grid) return empty('Sem dados.');
    const mx = Math.max(1, ...h.grid.flat());
    const hours = Array.from({ length: 24 }, (_, i) => i);
    return `<div class="heatgrid" role="table" aria-label="Visitas por dia e hora"><span></span>${hours.map(x => `<span class="hh">${x % 3 === 0 ? x : ''}</span>`).join('')}${h.grid.map((row, di) => `<span class="hd">${esc(h.weekdays[di])}</span>${row.map((n, hi) => `<span class="hc" title="${esc(h.weekdays[di])} ${hi}h: ${fmt(n)} visitas" style="background:color-mix(in srgb,var(--gold) ${n ? Math.round(12 + n / mx * 88) : 0}%,var(--surface-2))"></span>`).join('')}`).join('')}</div>`;
  },

  loadLinks(stats) {
    const box = $('#vs-links'); if (!box) return;
    get(`${ADMIN}/visits/links`).then(r => {
      if (!r) { box.innerHTML = empty('Não foi possível carregar os links.'); return; }
      this.kinds = r.kinds || {};
      const per = Object.fromEntries(stats.map(s => [s.id, s]));
      const rows = r.links || [];
      box.innerHTML = table([
        { label: 'Link', render: l => `<b>${esc(l.name)}</b><div class="small muted">${esc(l.kind_label)} · ${esc(l.url.replace(/^https?:\/\//, ''))}</div>` },
        { label: 'No período', num: true, render: l => `${fmt((per[l.id] || {}).visits || 0)}${(per[l.id] || {}).signups ? `<div class="small muted">${fmt(per[l.id].signups)} contas</div>` : ''}` },
        { label: '', render: l => l.active ? pill('Ativo', 'green') : pill('Desligado') }
      ], rows, { onRow: true, emptyText: 'Nenhum link ainda. Crie um para cada outdoor, post ou parceiro.' });
      bindRows(box, rows, l => this.showLink(l));
    });
  },

  showLink(l) {
    modal(`<div class="modal-b"><h3>${esc(l.name)}</h3><p class="muted" style="margin:0 0 12px">${esc(l.kind_label)} · leva para <code>${esc(l.destination)}</code> · ${fmt(l.visits)} visitas e ${fmt(l.signups)} contas desde que foi criado</p>
      <div style="width:220px;margin:0 auto 12px;background:#fff;padding:10px;border-radius:12px">${l.qr_svg}</div>
      <div class="row" style="gap:8px"><input class="input" id="lk-url" value="${esc(l.url)}" readonly><button class="btn" id="lk-copy">${ic('copy')} Copiar</button></div>
      <p class="small muted mt">Use este endereço ou o QR Code no material. A visita só conta para o link quando a pessoa chega por ele.</p></div>
      <div class="modal-f"><button class="btn" id="lk-edit">${ic('edit')} Editar</button><button class="btn" id="lk-qr">${ic('download')} Baixar QR Code</button><button class="btn primary" data-close>Fechar</button></div>`);
    $('#lk-copy').onclick = async () => { try { await navigator.clipboard.writeText(l.url); toast('Link copiado'); } catch (_) { $('#lk-url').select(); } };
    $('#lk-qr').onclick = () => { const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(new Blob([l.qr_svg], { type: 'image/svg+xml' })), download: `qr_${l.slug}.svg` }); document.body.appendChild(a); a.click(); a.remove(); };
    $('#lk-edit').onclick = () => { closeLayers(); this.editLink(l); };
  },

  editLink(l) {
    const kinds = this.kinds && Object.keys(this.kinds).length ? this.kinds : { outdoor: 'Outdoor ou cartaz', instagram: 'Instagram', anuncio: 'Anúncio pago', evento: 'Evento ou parceiro', whatsapp: 'WhatsApp', outro: 'Outro' };
    modal(`<div class="modal-b"><h3>${l ? 'Editar link' : 'Novo link de divulgação'}</h3><p class="muted" style="margin:0 0 14px">Um link para cada lugar onde o GeoMatch aparece, para saber qual trouxe mais gente.</p>
      <div class="form-grid"><label class="field full"><span>Nome</span><input id="lk-name" class="input" maxlength="80" placeholder="Ex.: Outdoor Salvador, Bio do Instagram" value="${esc(l ? l.name : '')}"></label>
      <label class="field"><span>Tipo</span><select id="lk-kind" class="input">${Object.entries(kinds).map(([k, t]) => `<option value="${k}" ${l && l.kind === k ? 'selected' : ''}>${esc(t)}</option>`).join('')}</select></label>
      <label class="field"><span>Leva para</span><input id="lk-dest" class="input" value="${esc(l ? l.destination : '/')}" placeholder="/"><div class="hint">Página do site: / (inicial), /instalar, /plans…</div></label>
      ${l ? `<label class="check full"><span>Link ativo<small>Desligado, o endereço leva para a página inicial e não conta para o link.</small></span>${sw('lk-active', l.active)}</label>` : ''}</div></div>
      <div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="lk-save">${l ? 'Salvar' : 'Criar link'}</button></div>`);
    $('#lk-save').onclick = async () => {
      const body = { link: { name: $('#lk-name').value.trim(), kind: $('#lk-kind').value, destination: $('#lk-dest').value.trim() || '/' } };
      if (!body.link.name) return toast('Dê um nome ao link.', 'warn');
      if (l) body.link.active = $('#lk-active').checked;
      const r = await send(l ? `${ADMIN}/visits/links/${l.id}` : `${ADMIN}/visits/links`, l ? 'PATCH' : 'POST', body, l ? 'Link salvo' : 'Link criado');
      if (r) { closeLayers(); await this.load(); if (!l && r.link) this.showLink(r.link); }
    };
  }
};
