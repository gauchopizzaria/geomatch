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
      ? '<b>Contagem ligada.</b> Sem cookies, sem guardar o IP e sem contar robôs, o vigia de queda ou a equipe. Os números de visitantes são aproximados.<br><b>Suas visitas não contam:</b> o aparelho que abre esta Central (ou entra com conta da equipe) fica marcado como equipe por 1 ano, mesmo depois de sair. Quem está com a conta aberta no app também não conta. Para testar, abra o site numa aba anônima ou no celular de outra pessoa, sem entrar na conta.'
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

/* ── Editar site (etapa 5): textos, fotos, vídeo, perguntas, depoimentos, seções e faixa ──
   Tudo vira rascunho (PUT /site/draft); a prévia abre o rascunho na página de verdade; publicar
   põe no ar; o Histórico volta a qualquer versão. Campos e limites vêm de GET /site. */
const SE_LABEL = { kicker: 'Etiqueta acima do título', title: 'Título', text: 'Texto', text2: 'Texto de baixo', sub: 'Frase principal', support: 'Frase de apoio', badge: 'Selo', icon: 'Emoji', tag: 'Etiqueta', closing: 'Frase de fechamento', how: 'Como usar', fine: 'Letra miúda', lead: 'Texto', lead2: 'Texto de baixo', button: 'Botão', inclusion: 'Texto de inclusão', card_title: 'Título do cartão', card_text: 'Texto do cartão', quote: 'Citação', paragraphs: 'Parágrafo', image: 'Foto da tela', image2: 'Segunda foto da tela', question: 'Pergunta', answer: 'Resposta', name: 'Nome e idade', place: 'Cidade', link_label: 'Texto do link', link_url: 'Link', ends_at: 'Sai do ar depois de', enabled: 'Ligada', asset_id: 'Vídeo', after: 'Depois da seção', open: 'Já aberta', visible: 'Mostrar', wide: 'Cartão largo' };
const SE_GROUP = { steps: 'Passo', cards: 'Cartão', rows: 'Tela', features: 'Recurso', stats: 'Número', values: 'Valor', items: 'Item' };
const SE_LISTS = { 'hero.proof': 'Selos abaixo dos botões (um por linha)', 'hero.marquee': 'Faixa que corre embaixo do topo (uma por linha)', 'onde_usar.marquee': 'Faixa escura que corre (uma por linha)', 'empresas.kinds': 'Tipos de evento (um por linha)' };
const SE_FIXED = { hero: 'Topo (hero)', baixar: 'Chamada final (baixar)' };
const SE_PHOTO_NOTE = 'Fotos de tela de celular: a Central recorta no formato da tela (780 × 1688) e comprime antes de enviar.';
const SE_NOTE = {
  hero: 'O título principal com a faixa dourada, os botões de baixar e o mapa com as pessoas não mudam aqui.',
  gold: 'Preços e recursos dos cartões Plus e Gold vêm da tela Planos. Um preço mudado lá vale no site, na tela de planos do app e nas cobranças novas. O preço na Apple (App Store) é ajustado à parte, no App Store Connect.',
  seguranca: 'Os quatro botões da Central de Segurança não mudam aqui.',
  conheca_app: SE_PHOTO_NOTE, mimos: SE_PHOTO_NOTE + ' Os números entre chaves vêm das regras dos Mimos.',
  perguntas: 'As perguntas ficam na aba Perguntas.', depoimentos: 'Os depoimentos ficam na aba Depoimentos.',
  baixar: 'Os botões de baixar não mudam aqui. Esta seção fica sempre no fim da página.'
};
const seGet = (o, p) => p.split('.').reduce((n, k) => n == null ? undefined : n[k], o);
const seSet = (o, p, v) => { const ks = p.split('.'); let n = o; ks.slice(0, -1).forEach(k => { if (n[k] == null) n[k] = /^\d+$/.test(k) ? [] : {}; n = n[k]; }); n[ks[ks.length - 1]] = v; };
const seClone = o => JSON.parse(JSON.stringify(o));
const seWhen = s => s ? new Date(s).toLocaleString('pt-BR', { day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' }) : '—';

MODULES.siteedit = {
  tab: 'texts', sec: 'hero', device: 'mobile',

  async render(v) {
    v.innerHTML = `${lede('Editar site', 'Textos, fotos, vídeo, perguntas, depoimentos, seções e faixa do topo da página inicial. Nada muda no site até você publicar, e dá para voltar à versão anterior com um clique.')}<div id="se-root">${skel(8)}</div>`;
    const r = await api(`${ADMIN}/site`);
    const root = $('#se-root'); if (!root) return;
    if (!r.ok || !r.data || !r.data.content) { root.innerHTML = `<div class="callout warn">${ic('alert')}<div>${esc((r.data && r.data.error) || 'Não foi possível abrir o editor do site.')}</div></div>`; return; }
    this.d = r.data; this.c = seClone(r.data.content); this.dirty = false;
    this.assets = Object.fromEntries((r.data.assets || []).map(a => [a.id, a]));
    this.labels = Object.assign({}, SE_FIXED, Object.fromEntries(r.data.sections.map(s => [s.key, s.label])));
    this.layout();
  },

  layout() {
    $('#se-root').innerHTML = `<section class="panel" id="se-status"></section>
      <div class="mt">${seg('se-tab', [['texts', 'Textos e fotos'], ['faq', 'Perguntas'], ['testi', 'Depoimentos'], ['sections', 'Seções e vídeo'], ['banner', 'Faixa do topo'], ['history', 'Histórico']], this.tab)}</div>
      <div class="se-wrap mt${this.device === 'desktop' ? ' desk' : ''}"><div id="se-ed"></div>
        <div class="se-side">${panel('Prévia', `<div class="row between" style="gap:8px;margin-bottom:10px">${seg('se-dev', [['mobile', 'Celular'], ['desktop', 'Computador']], this.device)}<a class="btn sm ghost hidden" id="se-open" target="_blank" rel="noopener">${ic('ext')} Abrir em nova aba</a></div>
          <div class="se-frame ${this.device}" id="se-frame">${empty('Veja como fica antes de publicar.', ' Toque em “Ver prévia”: o rascunho é salvo e abre aqui, no celular e no computador.')}</div>`, { act: `<button class="btn sm" id="se-prev">${ic('eye')} Ver prévia</button>` })}</div></div>`;
    bindSeg('se-tab', t => { this.tab = t; this.editor(); });
    // Computador: a prévia ocupa a largura toda, acima do editor
    bindSeg('se-dev', d => { this.device = d; $('#se-frame').className = 'se-frame ' + d; $('.se-wrap').classList.toggle('desk', d === 'desktop'); this.fit(); });
    $('#se-prev').onclick = () => this.preview();
    const ed = $('#se-ed');
    ed.addEventListener('input', e => this.onInput(e));
    ed.addEventListener('change', e => this.onChange(e));
    ed.addEventListener('click', e => this.onClick(e));
    if (!this._resize) { this._resize = debounce(() => this.fit(), 150); window.addEventListener('resize', this._resize); }
    this.status(); this.editor();
  },

  status() {
    const box = $('#se-status'); if (!box) return;
    const { published: p, draft: dr } = this.d; const who = x => x ? esc(x.name) : 'alguém da equipe';
    box.innerHTML = `<div class="panel-b row between" style="flex-wrap:wrap;gap:10px">
      <div class="stack" style="gap:4px;font-size:13px">
        <div>${p ? `${pill('No ar', 'green')} publicado em ${seWhen(p.published_at)} por ${who(p.published_by)}${p.note ? ` <span class="muted">· ${esc(p.note)}</span>` : ''}` : `${pill('Textos de sempre')} <span class="muted">nada publicado pela Central ainda</span>`}</div>
        <div>${dr ? `${pill('Rascunho', 'amber')} salvo em ${seWhen(dr.updated_at)} por ${who(dr.updated_by)}` : '<span class="muted">Sem rascunho: o que você mudar aqui vira um.</span>'}${this.dirty ? ` ${pill('Mudanças não salvas', 'red')}` : ''}</div>
      </div>
      <div class="row" style="gap:8px;flex-wrap:wrap">${dr ? `<button class="btn sm ghost" id="se-discard">${ic('trash')} Descartar rascunho</button>` : ''}<button class="btn sm" id="se-save" ${this.dirty ? '' : 'disabled'}>Salvar rascunho</button><button class="btn sm primary" id="se-pub" ${dr || this.dirty ? '' : 'disabled'}>${ic('check')} Publicar</button></div></div>`;
    const b = id => $('#' + id);
    if (b('se-discard')) b('se-discard').onclick = () => this.discard();
    b('se-save').onclick = () => this.save();
    b('se-pub').onclick = () => this.publish();
  },

  leave() { if (this.dirty) { this.save(true).then(ok => ok && toast('Suas mudanças no site foram salvas no rascunho.')); } },
  touch() { if (!this.dirty) { this.dirty = true; this.status(); } window.onbeforeunload = () => 'Há mudanças não salvas no site.'; },
  clean() { this.dirty = false; window.onbeforeunload = null; },

  editor() {
    const ed = $('#se-ed'); if (!ed) return;
    const t = this.tab;
    if (t === 'texts') ed.innerHTML = this.textsTab();
    else if (t === 'faq') ed.innerHTML = this.itemsTab('perguntas.items', 'faq');
    else if (t === 'testi') ed.innerHTML = this.itemsTab('depoimentos.items', 'testi');
    else if (t === 'sections') ed.innerHTML = this.sectionsTab();
    else if (t === 'banner') ed.innerHTML = this.bannerTab();
    else { ed.innerHTML = panel('Histórico', `<div id="se-hist">${skel(5)}</div>`, { sub: 'Cada publicação: quem, quando e o que mudou', flush: true }); this.history(); }
    const sel = $('#se-sec'); if (sel) sel.onchange = e => { this.sec = e.target.value; this.editor(); };
  },

  /* ── campos ── */
  limit(path) { const L = this.d.limits || {}; return L[path] || L[path.replace(/\.items\.\d+\./, '.items.')] || 300; },
  phHint(dv) {
    const ph = String(dv || '').match(/\{\w+\}/g); if (!ph) return '';
    const info = Object.fromEntries((this.d.placeholders || []).map(p => [`{${p.key}}`, p]));
    return `Mantenha ${ph.map(p => `<code>${esc(p)}</code>${info[p] && info[p].value ? ` (hoje: ${esc(info[p].value)})` : ''}`).join(', ')}: o número vem das regras do sistema.`;
  },
  textField(path, dv, { label = null, noReset = false, long = null } = {}) {
    const lim = this.limit(path); const val = String(seGet(this.c, path) ?? '');
    const ks = path.split('.'); const key = ks[ks.length - 1];
    const lab = label || (/^\d+$/.test(key) ? `${SE_LABEL[ks[ks.length - 2]] || 'Texto'} ${+key + 1}` : SE_LABEL[key] || key);
    const isLong = long ?? lim > 120; const changed = !noReset && dv != null && val !== String(dv);
    const hint = this.phHint(dv);
    return `<label class="field se-f"><span>${esc(lab)}${changed ? ' <em class="se-mod">alterado</em>' : ''}<b class="se-cnt" data-cnt="${path}">${val.length}/${lim}</b></span>${isLong ? `<textarea class="input" rows="${lim > 500 ? 6 : 3}" data-path="${path}" maxlength="${lim}">${esc(val)}</textarea>` : `<input class="input" data-path="${path}" maxlength="${lim}" value="${esc(val)}">`}${hint ? `<div class="hint">${hint}</div>` : ''}${changed ? `<button type="button" class="se-link" data-reset="${path}">Voltar ao texto original</button>` : ''}</label>`;
  },
  listField(path) {
    const lim = this.limit(path); const val = (seGet(this.c, path) || []).join('\n');
    return `<label class="field se-f"><span>${esc(SE_LISTS[path])}<b class="muted" style="margin-left:auto;font-weight:500">até 12 · ${lim} letras cada</b></span><textarea class="input" rows="4" data-list="${path}">${esc(val)}</textarea></label>`;
  },
  imageField(path) {
    const id = seGet(this.c, path); const a = id && this.assets[id];
    const key = path.split('.').pop(); const src = a ? a.url : (this.d.default_images || {})[path];
    return `<div class="se-img"><div class="se-thumb">${src ? `<img src="${esc(src)}" alt="">` : ''}</div><div style="flex:1;min-width:0"><b>${esc(SE_LABEL[key] || 'Foto')}</b>
      <div class="small muted">${a ? `Enviada pela Central${a.name ? ` · ${esc(a.name)}` : ''}` : 'Foto original do site'}</div>
      ${a && a.small ? `<div class="small se-warn">${ic('alert')} Foto pequena: pode aparecer borrada no site.</div>` : ''}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px"><button type="button" class="btn sm" data-img="${path}">${ic('edit')} Trocar foto</button>${a ? `<button type="button" class="btn sm ghost" data-img-reset="${path}">Voltar à original</button>` : ''}</div>
      <div class="mt">${this.textField(path + '_alt', seGet(this.d.defaults, path + '_alt'), { label: 'Descrição da foto (para quem usa leitor de tela)', long: false })}</div></div></div>`;
  },
  fields(sec) {
    const out = [];
    const walk = (dv, path) => {
      const key = path.split('.').pop();
      if (SE_LISTS[path]) return out.push(this.listField(path));
      if (key === 'items') return;
      if (Array.isArray(dv)) return dv.forEach((x, i) => { if (x && typeof x === 'object') out.push(`<div class="se-group">${esc(SE_GROUP[key] || 'Item')} ${i + 1}</div>`); walk(x, `${path}.${i}`); });
      if (dv && typeof dv === 'object') return Object.keys(dv).forEach(k => walk(dv[k], `${path}.${k}`));
      if (/^image\d*$/.test(key)) return out.push(this.imageField(path));
      if (/_alt$/.test(key)) return;
      out.push(this.textField(path, dv));
    };
    walk(this.d.defaults[sec], sec);
    return out.join('');
  },
  textsTab() {
    const keys = ['hero', ...this.d.sections.map(s => s.key), 'baixar'];
    if (!keys.includes(this.sec)) this.sec = 'hero';
    const note = SE_NOTE[this.sec];
    return panel('Textos e fotos', `<label class="field"><span>Seção</span><select class="input" id="se-sec">${keys.map(k => `<option value="${k}" ${k === this.sec ? 'selected' : ''}>${esc(this.labels[k])}</option>`).join('')}</select></label>
      <div class="callout">${ic('info')}<div>Escreva <code>*assim*</code> para a faixa dourada e <code>**assim**</code> para negrito. Enter quebra a linha. Campo vazio volta ao texto original.${note ? `<br><b>${esc(note)}</b>${this.sec === 'gold' ? ' <a href="#plans">Abrir Planos</a>' : ''}` : ''}</div></div>
      <div class="mt">${this.fields(this.sec)}</div>`);
  },

  /* ── perguntas e depoimentos ── */
  itemsTab(path, kind) {
    const items = seGet(this.c, path) || []; const faq = kind === 'faq';
    const noun = faq ? 'Pergunta' : 'Depoimento';
    const cards = items.map((it, i) => {
      const p = `${path}.${i}`;
      const body = faq
        ? this.textField(`${p}.question`, null, { noReset: true }) + this.textField(`${p}.answer`, null, { noReset: true, long: true })
        : `<div class="form-grid">${this.textField(`${p}.badge`, null, { noReset: true, label: 'Selo (ex.: 🤝 Amizade)' })}${this.textField(`${p}.name`, null, { noReset: true })}</div>${this.textField(`${p}.place`, null, { noReset: true })}${this.textField(`${p}.quote`, null, { noReset: true, long: true, label: 'Depoimento' })}`;
      const switches = faq
        ? `<label class="check">${esc('Já aberta')}<small>Aparece aberta ao carregar</small>${sw(`se-o-${i}`, it.open, `data-bool="${p}.open"`)}</label>`
        : `<label class="check"><span>Cartão largo<small>Vai para a fileira de baixo</small></span>${sw(`se-w-${i}`, it.wide, `data-bool="${p}.wide"`)}</label>`;
      return `<div class="se-item${it.visible === false ? ' off' : ''}"><div class="row between"><b>${noun} ${i + 1}${it.visible === false ? ` ${pill('Escondido')}` : ''}</b><div class="row" style="gap:4px">
        <button type="button" class="btn sm icon ghost" data-move="${path}|${i}|-1" aria-label="Subir" ${i ? '' : 'disabled'}>${ic('up')}</button><button type="button" class="btn sm icon ghost" data-move="${path}|${i}|1" aria-label="Descer" ${i < items.length - 1 ? '' : 'disabled'}>${ic('down')}</button><button type="button" class="btn sm icon ghost" data-del="${path}|${i}" aria-label="Apagar">${ic('trash')}</button></div></div>
        <div class="mt">${body}</div><div class="grid g2" style="gap:8px">${switches}<label class="check"><span>Mostrar no site<small>Desligado, fica guardado</small></span>${sw(`se-v-${kind}-${i}`, it.visible !== false, `data-bool="${p}.visible"`)}</label></div></div>`;
    }).join('');
    const tip = faq ? 'Use <code>{mensagens_gratis}</code> para o número de mensagens grátis do plano (vem das regras do sistema).' : 'A letra no círculo sai da primeira letra do nome. Seis cartões cabem na grade de cima; os largos vão embaixo.';
    return panel(faq ? 'Perguntas frequentes' : 'Depoimentos', `<div class="callout">${ic('info')}<div>${tip} Pergunta ou depoimento sem texto é apagado ao salvar.</div></div>
      <div class="stack mt" style="gap:12px">${cards || empty(`Nenhum ${noun.toLowerCase()}.`)}</div>`, { sub: `${items.filter(x => x.visible !== false).length} de ${items.length} aparecendo`, act: `<button type="button" class="btn sm primary" data-add="${path}|${kind}">${ic('plus')} ${faq ? 'Nova pergunta' : 'Novo depoimento'}</button>` });
  },

  /* ── seções e vídeo ── */
  sectionsTab() {
    const list = this.c.sections || [];
    const fixed = k => `<div class="se-row locked">${ic('lock')}<b>${esc(this.labels[k])}</b><span class="small muted" style="margin-left:auto">${k === 'hero' ? 'sempre no começo' : 'sempre no fim'}</span></div>`;
    const rows = list.map((s, i) => `<div class="se-row${s.visible === false ? ' off' : ''}"><span class="se-num">${i + 1}</span><b>${esc(this.labels[s.key] || s.key)}</b>
      <div class="row" style="gap:4px;margin-left:auto"><button type="button" class="btn sm icon ghost" data-move="sections|${i}|-1" aria-label="Subir" ${i ? '' : 'disabled'}>${ic('up')}</button><button type="button" class="btn sm icon ghost" data-move="sections|${i}|1" aria-label="Descer" ${i < list.length - 1 ? '' : 'disabled'}>${ic('down')}</button>${sw(`se-s-${i}`, s.visible !== false, `data-bool="sections.${i}.visible" aria-label="Mostrar ${esc(this.labels[s.key])}"`)}</div></div>`).join('');
    const v = this.c.video || {}; const a = v.asset_id && this.assets[v.asset_id];
    const after = list.map(s => `<option value="${s.key}" ${s.key === v.after ? 'selected' : ''}>${esc(this.labels[s.key])}${s.visible === false ? ' (escondida)' : ''}</option>`).join('');
    const rules = this.d.rules || {};
    const video = `<div class="se-video">${a ? `<video src="${esc(a.url)}" ${a.poster_url ? `poster="${esc(a.poster_url)}"` : ''} controls preload="none" playsinline></video>` : `<div class="empty"><b>Sem vídeo no site.</b> Envie um MP4 de até ${rules.video_max_mb || 50} MB.</div>`}</div>
      <div class="row" style="gap:6px;flex-wrap:wrap;margin:10px 0 14px"><button type="button" class="btn sm primary" data-video="1">${ic('plus')} ${a ? 'Trocar vídeo' : 'Enviar vídeo (MP4)'}</button>${a ? `<button type="button" class="btn sm ghost" data-video-off="1">Tirar do site</button>` : ''}</div>
      <label class="field"><span>Aparece depois de</span><select class="input" data-sel="video.after">${after}</select></label>
      ${this.textField('video.kicker', null, { noReset: true, label: 'Etiqueta (opcional)' })}${this.textField('video.title', null, { noReset: true, label: 'Título (opcional)' })}${this.textField('video.text', null, { noReset: true, label: 'Texto (opcional)', long: true })}
      <div class="hint">O vídeo só baixa quando a pessoa aperta o play; até lá aparece a capa que você escolher. O Cloudinary entrega em qualidade automática (mais leve no celular).</div>`;
    return `<div class="stack" style="gap:16px">${panel('Seções da página', `${fixed('hero')}${rows}${fixed('baixar')}<div class="hint mt">Setas mudam a ordem; a chave mostra ou esconde a seção.</div>`, { sub: 'Ordem e o que aparece' })}${panel('Vídeo', video)}</div>`;
  },

  bannerTab() {
    const b = this.c.banner || {};
    const sample = b.text ? `<div class="se-banner">${esc(b.text).replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>').replace(/\*(.+?)\*/g, '<span class="hl">$1</span>')}${b.link_url ? ` <u>${esc(b.link_label || 'Saiba mais')} →</u>` : ''}</div>` : '';
    return panel('Faixa no topo do site', `<label class="check"><span>Faixa ligada<small>Aparece acima do topo da página inicial</small></span>${sw('se-bn-on', b.enabled, 'data-bool="banner.enabled"')}</label>
      <div class="mt">${this.textField('banner.text', null, { noReset: true, label: 'Texto da faixa', long: false })}</div>
      <div class="form-grid">${this.textField('banner.link_label', null, { noReset: true })}${this.textField('banner.link_url', null, { noReset: true })}</div>
      <div class="hint" style="margin:-6px 0 12px">Link: uma página do site (<code>/plans</code>, <code>#baixar</code>) ou um endereço que começa com https://</div>
      <label class="field"><span>Sai do ar depois de (opcional)</span><input type="date" class="input" data-path="banner.ends_at" value="${esc(b.ends_at || '')}"><div class="hint">Some sozinha depois desse dia (horário de Brasília). Vazio: fica até você desligar.</div></label>
      ${sample ? `<div class="small muted" style="margin-bottom:6px">Como fica</div>${sample}` : ''}`);
  },

  /* ── eventos ── */
  onInput(e) {
    const el = e.target;
    if (el.dataset.path) { seSet(this.c, el.dataset.path, el.value); const c = $(`[data-cnt="${el.dataset.path}"]`); if (c) c.textContent = `${el.value.length}/${this.limit(el.dataset.path)}`; this.touch(); }
    else if (el.dataset.list) { seSet(this.c, el.dataset.list, el.value.split('\n').map(s => s.trim()).filter(Boolean).slice(0, 12)); this.touch(); }
  },
  onChange(e) {
    const el = e.target;
    if (el.dataset.bool) { seSet(this.c, el.dataset.bool, el.checked); this.touch(); if (/^sections|items|banner/.test(el.dataset.bool)) this.editor(); }
    else if (el.dataset.sel) { seSet(this.c, el.dataset.sel, el.value); this.touch(); }
  },
  onClick(e) {
    const b = e.target.closest('button'); if (!b) return;
    const d = b.dataset;
    if (d.reset) { seSet(this.c, d.reset, seGet(this.d.defaults, d.reset)); this.touch(); this.editor(); }
    else if (d.move) { const [p, i, dir] = d.move.split('|'); const arr = seGet(this.c, p); const j = +i + +dir; if (!arr || j < 0 || j >= arr.length) return; [arr[i], arr[j]] = [arr[j], arr[i]]; this.touch(); this.editor(); }
    else if (d.del) { const [p, i] = d.del.split('|'); seGet(this.c, p).splice(+i, 1); this.touch(); this.editor(); }
    else if (d.add) { const [p, kind] = d.add.split('|'); const arr = seGet(this.c, p); const id = 'n' + Date.now().toString(36); arr.push(kind === 'faq' ? { id, question: '', answer: '', open: false, visible: true } : { id, badge: '', quote: '', name: '', place: '', wide: false, visible: true }); this.touch(); this.editor(); const last = $$('.se-item', $('#se-ed')).pop(); if (last) { last.scrollIntoView({ behavior: 'smooth', block: 'center' }); const f = $('input,textarea', last); if (f) f.focus({ preventScroll: true }); } }
    else if (d.img) this.pickImage(d.img);
    else if (d.imgReset) { seSet(this.c, d.imgReset, null); this.touch(); this.editor(); }
    else if (d.video) this.pickVideo();
    else if (d.videoOff) { seSet(this.c, 'video.asset_id', null); this.touch(); this.editor(); }
    else if (d.restore) this.restore(+d.restore, d.when);
    else if (d.see) this.preview(+d.see);
  },

  /* ── foto: recorte no formato da tela + compressão ── */
  pickImage(path) {
    const inp = Object.assign(document.createElement('input'), { type: 'file', accept: 'image/jpeg,image/png,image/webp' });
    inp.onchange = () => { const f = inp.files && inp.files[0]; if (f) this.crop(f, path); };
    inp.click();
  },
  crop(file, path) {
    const R = this.d.rules || {}; const W = (R.screen || {}).width || 780, H = (R.screen || {}).height || 1688, MIN = R.min_width || 600;
    if (file.size > (R.image_max_mb || 10) * 1048576 * 3) return toast('Foto grande demais. Escolha uma de até 30 MB.', 'warn');
    const url = URL.createObjectURL(file); const img = new Image();
    img.onerror = () => { URL.revokeObjectURL(url); toast('Não deu para abrir essa foto.', 'err'); };
    img.onload = () => {
      const VW = 240, VH = Math.round(VW * H / W);
      const cover = Math.max(VW / img.naturalWidth, VH / img.naturalHeight);
      let z = 1, x = 0, y = 0; // x,y: deslocamento em pixels da janela
      modal(`<div class="modal-b"><h3>Recortar a foto</h3><p class="muted" style="margin:0 0 12px">Arraste para posicionar e use o zoom. A foto sai no formato da tela do celular (${W} × ${H}).</p>
        <div class="se-crop"><canvas id="cr-c" width="${VW * 2}" height="${VH * 2}" style="width:${VW}px;height:${VH}px"></canvas></div>
        <label class="field mt"><span>Zoom</span><input type="range" id="cr-z" min="1" max="4" step="0.01" value="1" style="width:100%"></label>
        <div id="cr-w" class="small"></div></div>
        <div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="cr-ok">${ic('check')} Usar esta foto</button></div>`);
      const cv = $('#cr-c'), ctx = cv.getContext('2d');
      const clamp = () => { const s = cover * z; const iw = img.naturalWidth * s, ih = img.naturalHeight * s; x = Math.min(0, Math.max(VW - iw, x)); y = Math.min(0, Math.max(VH - ih, y)); };
      const srcW = () => VW / (cover * z);
      const draw = () => {
        clamp(); const s = cover * z; ctx.setTransform(2, 0, 0, 2, 0, 0); ctx.fillStyle = '#111'; ctx.fillRect(0, 0, VW, VH); ctx.drawImage(img, x, y, img.naturalWidth * s, img.naturalHeight * s);
        const sw_ = Math.round(srcW());
        $('#cr-w').innerHTML = sw_ < MIN ? `<span class="se-warn">${ic('alert')} Neste recorte a foto tem só ${sw_} px de largura; o ideal é ${W} ou mais. No site ela pode ficar borrada.</span>` : `<span class="muted">Resolução boa: ${sw_} px de largura no recorte.</span>`;
      };
      x = (VW - img.naturalWidth * cover) / 2; y = (VH - img.naturalHeight * cover) / 2; draw();
      $('#cr-z').oninput = e => { const old = cover * z; const cx = VW / 2, cy = VH / 2; z = +e.target.value; const s = cover * z; x = cx - (cx - x) * s / old; y = cy - (cy - y) * s / old; draw(); };
      let drag = null;
      cv.onpointerdown = e => { drag = { px: e.clientX, py: e.clientY, x, y }; cv.setPointerCapture(e.pointerId); };
      cv.onpointermove = e => { if (!drag) return; x = drag.x + e.clientX - drag.px; y = drag.y + e.clientY - drag.py; draw(); };
      cv.onpointerup = cv.onpointercancel = () => { drag = null; };
      $('#cr-ok').onclick = async () => {
        const out = Object.assign(document.createElement('canvas'), { width: W, height: H }); const o = out.getContext('2d'); const k = W / VW; const s = cover * z * k;
        o.imageSmoothingQuality = 'high'; o.drawImage(img, x * k, y * k, img.naturalWidth * s, img.naturalHeight * s);
        let blob = await new Promise(r => out.toBlob(r, 'image/webp', 0.82));
        if (!blob || blob.type !== 'image/webp') blob = await new Promise(r => out.toBlob(r, 'image/jpeg', 0.85));
        URL.revokeObjectURL(url);
        const useful = Math.min(W, Math.round(srcW()));
        const fd = new FormData(); fd.append('kind', 'image'); fd.append('file', blob, (file.name || 'foto').replace(/\.[^.]+$/, '') + (blob.type === 'image/webp' ? '.webp' : '.jpg')); fd.append('width', useful); fd.append('height', Math.round(useful * H / W));
        $('#cr-ok').disabled = true; $('#cr-ok').textContent = 'Enviando…';
        const r = await api(`${ADMIN}/site/assets`, { method: 'POST', form: fd });
        if (!r.ok) { $('#cr-ok').disabled = false; $('#cr-ok').textContent = 'Usar esta foto'; return toast((r.data && r.data.error) || 'Não deu para enviar a foto.', 'err'); }
        const a = r.data.asset; this.assets[a.id] = a; seSet(this.c, path, a.id); closeLayers(); this.touch(); this.editor();
        toast(`Foto enviada (${Math.round(blob.size / 1024)} KB). Salve o rascunho e veja a prévia.`);
      };
    };
    img.src = url;
  },

  /* ── vídeo: MP4 + capa escolhida num quadro do vídeo (ou foto) ── */
  pickVideo() {
    const max = ((this.d.rules || {}).video_max_mb || 50);
    const inp = Object.assign(document.createElement('input'), { type: 'file', accept: 'video/mp4' });
    inp.onchange = () => {
      const f = inp.files && inp.files[0]; if (!f) return;
      if (f.type && f.type !== 'video/mp4') return toast('Envie o vídeo em MP4.', 'warn');
      if (f.size > max * 1048576) return toast(`O vídeo tem ${(f.size / 1048576).toFixed(0)} MB. O limite é ${max} MB: comprima antes (ex.: 720p).`, 'warn');
      const url = URL.createObjectURL(f); let poster = null;
      modal(`<div class="modal-b"><h3>Escolher a capa do vídeo</h3><p class="muted" style="margin:0 0 12px">A capa aparece no site até a pessoa apertar o play. Escolha um momento do vídeo ou envie uma foto.</p>
        <video id="vd-v" src="${url}" muted playsinline preload="auto" style="width:100%;max-height:46vh;border-radius:12px;background:#000"></video>
        <label class="field mt"><span>Momento da capa</span><input type="range" id="vd-t" min="0" max="1" step="0.01" value="0" style="width:100%"></label>
        <div class="row" style="gap:8px;flex-wrap:wrap"><button type="button" class="btn sm" id="vd-photo">${ic('edit')} Usar uma foto como capa</button><span class="small muted" id="vd-info">${esc(f.name)} · ${(f.size / 1048576).toFixed(1)} MB</span></div></div>
        <div class="modal-f"><button class="btn" data-close>Cancelar</button><button class="btn primary" id="vd-ok" disabled>${ic('check')} Enviar vídeo</button></div>`, true);
      const v = $('#vd-v');
      v.onloadedmetadata = () => { $('#vd-t').max = Math.max(0.1, v.duration - 0.1); v.currentTime = Math.min(1, v.duration / 3); };
      v.onseeked = () => { $('#vd-ok').disabled = false; };
      v.onerror = () => toast('O navegador não abriu esse vídeo. Confira se é MP4 (H.264).', 'err');
      $('#vd-t').oninput = e => { poster = null; v.currentTime = +e.target.value; };
      $('#vd-photo').onclick = () => { const pi = Object.assign(document.createElement('input'), { type: 'file', accept: 'image/jpeg,image/png,image/webp' }); pi.onchange = () => { poster = pi.files && pi.files[0]; if (poster) { $('#vd-info').textContent = `Capa: ${poster.name}`; $('#vd-ok').disabled = false; } }; pi.click(); };
      $('#vd-ok').onclick = async () => {
        let cover = poster;
        if (!cover) { const s = Math.min(1, 1280 / (v.videoWidth || 1280)); const c = Object.assign(document.createElement('canvas'), { width: Math.round((v.videoWidth || 1280) * s), height: Math.round((v.videoHeight || 720) * s) }); c.getContext('2d').drawImage(v, 0, 0, c.width, c.height); cover = await new Promise(r => c.toBlob(r, 'image/jpeg', 0.82)); }
        const fd = new FormData(); fd.append('kind', 'video'); fd.append('file', f, f.name); if (cover) fd.append('poster', cover, 'capa.jpg'); fd.append('width', v.videoWidth || ''); fd.append('height', v.videoHeight || '');
        $('#vd-ok').disabled = true; $('#vd-ok').textContent = 'Enviando… pode levar um minuto';
        const r = await api(`${ADMIN}/site/assets`, { method: 'POST', form: fd });
        URL.revokeObjectURL(url);
        if (!r.ok) { $('#vd-ok').disabled = false; $('#vd-ok').textContent = 'Enviar vídeo'; return toast((r.data && r.data.error) || 'Não deu para enviar o vídeo.', 'err'); }
        const a = r.data.asset; this.assets[a.id] = a; seSet(this.c, 'video.asset_id', a.id); closeLayers(); this.touch(); this.editor();
        toast('Vídeo enviado. Escolha a seção, salve o rascunho e veja a prévia.');
      };
    };
    inp.click();
  },

  /* ── rascunho, prévia, publicar ── */
  async save(quiet = false) {
    const r = await api(`${ADMIN}/site/draft`, { method: 'PUT', body: { content: this.c } });
    if (!r.ok) { toast((r.data && r.data.error) || 'Não deu para salvar o rascunho.', 'err'); return false; }
    this.d.draft = r.data.draft || this.d.draft || { updated_at: new Date().toISOString(), updated_by: { name: S.name } };
    if (r.data.content) this.c = seClone(r.data.content);
    this.clean(); this.status(); this.editor();
    if (!quiet) toast('Rascunho salvo. O site só muda quando você publicar.');
    return true;
  },
  async preview(versionId) {
    if (!versionId && (this.dirty || !this.d.draft)) { if (!(await this.save(true))) return; }
    const r = await api(`${ADMIN}/site/preview`, { method: 'POST', body: versionId ? { version_id: versionId } : {} });
    const fr = $('#se-frame'); if (!fr) return;
    if (!r.ok) return toast((r.data && r.data.error) || 'Não deu para abrir a prévia.', 'err');
    if (!r.data.url) { fr.innerHTML = empty('Na demonstração não há prévia.', ' Com o servidor, o rascunho abre aqui como a página de verdade.'); return; }
    fr.innerHTML = `<iframe src="${esc(r.data.url)}" title="Prévia do site"></iframe>`;
    const o = $('#se-open'); o.href = r.data.url; o.classList.remove('hidden');
    this.fit();
    if (versionId) toast('Mostrando a versão escolhida do histórico.');
  },
  fit() {
    const fr = $('#se-frame'); const f = fr && $('iframe', fr); if (!f) return;
    const W = this.device === 'mobile' ? 390 : 1280, H = this.device === 'mobile' ? 800 : 820;
    const s = Math.min(1, fr.clientWidth / W);
    Object.assign(f.style, { width: W + 'px', height: H + 'px', transform: `scale(${s})` });
    fr.style.height = Math.round(H * s) + 'px';
  },
  async publish() {
    if (this.dirty && !(await this.save(true))) return;
    const note = await confirmBox({ title: 'Publicar no site agora?', text: 'O rascunho vai para o ar para todo mundo. Se precisar, o Histórico volta à versão anterior com um clique.', okLabel: 'Publicar', input: { label: 'O que mudou (opcional, aparece no histórico)', placeholder: 'Ex.: foto nova do mapa e pergunta sobre o Gold' } });
    if (note == null) return;
    const r = await send(`${ADMIN}/site/publish`, 'POST', { note: note.trim() }, 'Publicado. A página inicial já mostra a versão nova.');
    if (r) { this.clean(); await this.render($('#view')); }
  },
  async discard() {
    const ok = await confirmBox({ title: 'Descartar o rascunho?', text: 'As mudanças que ainda não foram publicadas se perdem. O site continua como está.', okLabel: 'Descartar', danger: true });
    if (!ok) return;
    const r = await send(`${ADMIN}/site/draft`, 'DELETE', null, 'Rascunho descartado');
    if (r) { this.clean(); await this.render($('#view')); }
  },

  /* ── histórico ── */
  human(path) {
    const ks = path.split('.'); const out = [this.labels[ks[0]] || ({ sections: 'Seções', banner: 'Faixa do topo', video: 'Vídeo' })[ks[0]] || ks[0]];
    for (let i = 1; i < ks.length; i++) { const k = ks[i]; if (/^\d+$/.test(k)) { out[out.length - 1] = `${SE_GROUP[ks[i - 1]] || out[out.length - 1]} ${+k + 1}`; continue; } if (k === 'items') { out.push(ks[0] === 'perguntas' ? 'Perguntas' : 'Depoimentos'); continue; } out.push(SE_LABEL[k] || (k.endsWith('_alt') ? 'Descrição da foto' : SE_GROUP[k] || k)); }
    return out.join(' › ');
  },
  async history() {
    const box = $('#se-hist'); const d = await get(`${ADMIN}/site/history`);
    if (!box) return; if (!d) { box.innerHTML = empty('Não foi possível carregar o histórico.'); return; }
    const vs = d.versions || [];
    if (!vs.length) { box.innerHTML = `<div style="padding:16px">${empty('Nada publicado pela Central ainda.', ' O site está com os textos de sempre.')}</div>`; return; }
    const prev = vs.find(v => v.status !== 'published');
    box.innerHTML = `${prev ? `<div class="row between" style="padding:14px 16px;gap:10px;flex-wrap:wrap;border-bottom:1px solid var(--line)"><span class="small">Algo saiu errado? Volte o site para a versão de ${seWhen(prev.published_at)}.</span><button type="button" class="btn sm primary" data-restore="${prev.id}" data-when="${seWhen(prev.published_at)}">${ic('refresh')} Voltar à versão anterior</button></div>` : ''}
      ${table([
        { label: 'Quando', render: v => `${seWhen(v.published_at)}${v.status === 'published' ? `<div>${pill('No ar', 'green')}</div>` : ''}` },
        { label: 'Quem publicou', render: v => esc(v.published_by ? v.published_by.name : '—') },
        { label: 'O que mudou', render: v => `${v.note ? `<b>${esc(v.note)}</b><br>` : ''}<span class="small muted">${v.changes_total ? `${v.changes_total} ${v.changes_total === 1 ? 'campo' : 'campos'}: ${esc(v.changes.slice(0, 4).map(p => this.human(p)).join('; '))}${v.changes_total > 4 ? '…' : ''}` : 'Sem mudança de texto'}${v.restored_from_id ? ' · volta de uma versão antiga' : ''}</span>` },
        { label: '', render: v => `<div class="row" style="gap:4px;justify-content:flex-end"><button type="button" class="btn sm ghost" data-see="${v.id}">${ic('eye')} Ver</button>${v.status === 'published' ? '' : `<button type="button" class="btn sm" data-restore="${v.id}" data-when="${seWhen(v.published_at)}">Voltar a esta</button>`}</div>` }
      ], vs)}`;
  },
  async restore(id, when) {
    if (this.dirty) return toast('Salve ou descarte as mudanças antes de voltar uma versão.', 'warn');
    const ok = await confirmBox({ title: `Voltar à versão de ${when}?`, text: 'Ela vai para o ar agora, no lugar da atual. A atual fica guardada no histórico. O rascunho, se houver, não muda.', okLabel: 'Voltar a esta versão' });
    if (!ok) return;
    const r = await send(`${ADMIN}/site/restore/${id}`, 'POST', {}, 'Pronto: o site voltou para a versão escolhida.');
    if (r) { this.tab = 'history'; await this.render($('#view')); }
  }
};
