/* ═══════════════════════════════════════════════════════════════
   GeoMatch Central — núcleo (estado, API, componentes, navegação)
═══════════════════════════════════════════════════════════════ */
'use strict';
const API = '/api/v1';
const ADMIN = '/api/v1/admin';
const REFRESH_SEC = 30;
const S = { token: null, demo: false, name: 'Admin', me: null, mfaOff: false, previews: new Set(), counts: {}, route: 'overview', charts: {}, maps: {}, tick: REFRESH_SEC, cache: {} };
const MODULES = {};

/* ───────── Ícones ───────── */
const IC = {
  home: 'M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z', map: 'M9 4 3 6v14l6-2 6 2 6-2V4l-6 2zM9 4v14M15 6v14',
  city: 'M3 21h18M5 21V8l6-4v17M11 21V9h8v12M8 10v.01M8 14v.01M14 13h2M14 17h2', users: 'M16 19v-1a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v1M9 10a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7M22 19v-1a4 4 0 0 0-3-3.9M16 3.1a3.5 3.5 0 0 1 0 6.8',
  trend: 'M3 17l6-6 4 4 8-8M15 7h6v6', heart: 'M12 20s-7-4.4-9.3-9A5 5 0 0 1 12 5.5 5 5 0 0 1 21.3 11C19 15.6 12 20 12 20z',
  money: 'M12 2v20M17 6H9.5a3.5 3.5 0 0 0 0 7h5a3.5 3.5 0 0 1 0 7H6', gift: 'M3.5 8h17v4h-17zM5 12v8h14v-8M12 8v12M12 8c-1.5-3-5-3.5-5-1.2C7 8 9.5 8 12 8zM12 8c1.5-3 5-3.5 5-1.2C17 8 14.5 8 12 8z',
  wallet: 'M3 7a2 2 0 0 1 2-2h13v4M3 7v11a2 2 0 0 0 2 2h15V9H5a2 2 0 0 1-2-2zM16 14h.01', tag: 'M20.6 13.4l-7.2 7.2a2 2 0 0 1-2.8 0L3 13V3h10l7.6 7.6a2 2 0 0 1 0 2.8zM7.5 7.5h.01',
  shield: 'M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10zM9 12l2 2 4-4', flag: 'M4 22V4M4 4h12l-2 4 2 4H4', story: 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM10 8.5v7l6-3.5z',
  life: 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM5.6 5.6l4.3 4.3M14.1 14.1l4.3 4.3M14.1 9.9l4.3-4.3M5.6 18.4l4.3-4.3',
  chart: 'M3 3v18h18M7 15v2M11 10v7M15 12v5M19 7v10', mega: 'M3 11v2a1 1 0 0 0 1 1h3l5 4V6L7 10H4a1 1 0 0 0-1 1zM16 8a5 5 0 0 1 0 8M19 5a9 9 0 0 1 0 14',
  msg: 'M21 12a8 8 0 0 1-11.8 7L3 21l2-6.2A8 8 0 1 1 21 12z', sliders: 'M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12M14 4v4M8 10v4M16 16v4',
  list: 'M9 6h12M9 12h12M9 18h12M4 6h.01M4 12h.01M4 18h.01', pulse: 'M22 12h-4l-3 9L9 3l-3 9H2', search: 'M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM21 21l-4.3-4.3',
  logout: 'M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4M16 17l5-5-5-5M21 12H9', sun: 'M12 17a5 5 0 1 0 0-10 5 5 0 0 0 0 10zM12 1v2M12 21v2M4.2 4.2l1.4 1.4M18.4 18.4l1.4 1.4M1 12h2M21 12h2M4.2 19.8l1.4-1.4M18.4 5.6l1.4-1.4',
  moon: 'M21 12.8A9 9 0 1 1 11.2 3 7 7 0 0 0 21 12.8z', menu: 'M3 6h18M3 12h18M3 18h18', x: 'M18 6 6 18M6 6l12 12', plus: 'M12 5v14M5 12h14', check: 'M20 6 9 17l-5-5',
  alert: 'M12 9v4M12 17h.01M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z', info: 'M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20zM12 16v-4M12 8h.01',
  download: 'M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M7 10l5 5 5-5M12 15V3', refresh: 'M21 12a9 9 0 1 1-2.6-6.4L21 8M21 3v5h-5', edit: 'M12 20h9M16.5 3.5a2.1 2.1 0 1 1 3 3L7 19l-4 1 1-4z',
  eye: 'M1 12s4-8 11-8 11 8 11 8-4 8-11 8S1 12 1 12zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z', trash: 'M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6', up: 'M18 15l-6-6-6 6', down: 'M6 9l6 6 6-6',
  lock: 'M5 11h14v10H5zM8 11V7a4 4 0 0 1 8 0v4', file: 'M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9zM14 3v6h6M8 13h8M8 17h5', bolt: 'M13 2 3 14h9l-1 8 10-12h-9z',
  copy: 'M9 9h11v11H9zM5 15H4V4h11v1', ext: 'M14 3h7v7M21 3l-9 9M19 14v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h5', pix: 'M12 2l4 4-4 4-4-4zM6 8l4 4-4 4-4-4zM18 8l4 4-4 4-4-4zM12 14l4 4-4 4-4-4z'
};
const ic = (n, cls = '') => `<svg class="i ${cls}" viewBox="0 0 24 24" aria-hidden="true"><path d="${IC[n] || IC.info}"/></svg>`;

/* ───────── Utilidades ───────── */
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
const esc = s => s == null ? '' : String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmt = n => n == null || isNaN(n) ? '—' : Number(n).toLocaleString('pt-BR');
const fmt1 = n => n == null || isNaN(n) ? '—' : Number(n).toLocaleString('pt-BR', { maximumFractionDigits: 1 });
const pct = (n, d = 1) => n == null || isNaN(n) ? '—' : Number(n).toLocaleString('pt-BR', { minimumFractionDigits: d, maximumFractionDigits: d }) + '%';
const brl = c => c == null || isNaN(c) ? '—' : 'R$ ' + (c / 100).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const brlK = c => { if (c == null || isNaN(c)) return '—'; const v = c / 100; if (Math.abs(v) >= 1e6) return 'R$ ' + (v / 1e6).toLocaleString('pt-BR', { maximumFractionDigits: 2 }) + ' mi'; if (Math.abs(v) >= 1e4) return 'R$ ' + (v / 1e3).toLocaleString('pt-BR', { maximumFractionDigits: 1 }) + ' mil'; return brl(c); };
const kfmt = n => n == null ? '—' : n >= 1e6 ? fmt1(n / 1e6) + ' mi' : n >= 1e4 ? fmt1(n / 1e3) + ' mil' : fmt(n);
const fdate = s => s ? new Date(s).toLocaleDateString('pt-BR', { day: '2-digit', month: 'short', year: 'numeric' }).replace('.', '') : '—';
const fdt = s => s ? new Date(s).toLocaleString('pt-BR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }) : '—';
const ago = s => { if (!s) return '—'; const d = (Date.now() - new Date(s)) / 1000; if (d < 60) return 'agora'; if (d < 3600) return Math.floor(d / 60) + ' min'; if (d < 86400) return Math.floor(d / 3600) + ' h'; if (d < 86400 * 30) return Math.floor(d / 86400) + ' d'; return fdate(s); };
const localYMD = (d = new Date()) => d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
const delta = (cur, prev) => { if (!prev || cur == null) return ''; const p = (cur - prev) / prev * 100; const cls = p > 0.5 ? 'up' : p < -0.5 ? 'down' : 'flat'; return `<span class="delta ${cls}">${p > 0 ? '+' : ''}${fmt1(p)}%</span>`; };
const initials = n => (n || '?').split(' ').filter(Boolean).slice(0, 2).map(w => w[0]).join('').toUpperCase();
const avatar = (u, size = 32) => `<span class="avatar" style="width:${size}px;height:${size}px;font-size:${Math.round(size * .38)}px;background:${hueFor(u && u.name)}">${u && u.avatar_url ? `<img src="${esc(u.avatar_url)}" alt="">` : esc(initials(u && u.name))}</span>`;
const hueFor = s => { let h = 0; for (const c of String(s || '')) h = (h * 31 + c.charCodeAt(0)) % 360; return `hsl(${h} 38% 78%)`; };
const GENDER = { male: 'Masculino', female: 'Feminino', non_binary: 'Não-binário', 'Não informado': 'Não informado' };
const debounce = (fn, ms = 350) => { let t; return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); }; };
const qs = o => Object.entries(o).filter(([, v]) => v !== '' && v != null && v !== false).map(([k, v]) => encodeURIComponent(k) + '=' + encodeURIComponent(v)).join('&');
const store = { get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }, set(k, v) { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, v); } catch (e) { } } };

/* ───────── API ───────── */
async function api(path, opts = {}) {
  const method = (opts.method || 'GET').toUpperCase();
  const body = opts.body ? (typeof opts.body === 'string' ? JSON.parse(opts.body) : opts.body) : null;
  const form = opts.form instanceof FormData ? opts.form : null; // arquivo (ex.: imagem/vídeo do anúncio)
  if (S.demo) { await new Promise(r => setTimeout(r, 120 + Math.random() * 180)); return GMDemo.handle(method, path, body || {}); }
  try {
    const headers = form ? { Accept: 'application/json', Authorization: `Bearer ${S.token}` } : { 'Content-Type': 'application/json', Accept: 'application/json', Authorization: `Bearer ${S.token}` };
    const res = await fetch(path, { method, headers, body: form || (body ? JSON.stringify(body) : undefined) });
    if (res.status === 401) { logout(); return { ok: false, status: 401, data: {} }; }
    if (res.status === 403) { const d = await res.json().catch(() => ({})); if (d.forbidden_area) return { ok: false, status: 403, data: { error: 'Seu papel na equipe não abre esta área.' } }; return { ok: false, status: 403, data: d }; }
    if ((res.status === 404 || res.status === 501) && method === 'GET') {
      const mock = GMDemo.handle(method, path, null);
      if (mock.ok) { S.previews.add(S.route); markPreview(); return Object.assign(mock, { preview: true }); }
    }
    if ([404, 405, 501].includes(res.status) && method !== 'GET') return { ok: false, status: 404, pending: true, data: { error: `O backend ainda não tem ${method} ${path.split('?')[0]}. Veja API_BACKEND.md.` } };
    const ct = res.headers.get('content-type') || '';
    const data = ct.includes('json') ? await res.json().catch(() => ({})) : await res.blob();
    return { ok: res.ok, status: res.status, data };
  } catch (e) { return { ok: false, status: 0, data: { error: 'Sem conexão com o servidor.' } }; }
}
async function get(path) { const r = await api(path); return r.ok ? r.data : null; }
async function send(path, method, body, okMsg) {
  const r = await api(path, { method, body });
  if (r.ok) { if (okMsg) toast(okMsg + (S.demo ? ' (demonstração: nada foi gravado no servidor)' : '')); return r.data || {}; }
  toast((r.data && (r.data.error || (r.data.details || []).join(', '))) || 'Não foi possível concluir. Tente de novo.', r.pending ? 'warn' : 'err');
  return null;
}
function markPreview() { const t = $('#preview-tag'); if (t) t.classList.remove('hidden'); }

/* ───────── Componentes ───────── */
const kpi = ({ label, value, foot = '', icon, hero = false, spark, id = '' }) => `<div class="panel kpi${hero ? ' hero' : ''}" ${id ? `id="${id}"` : ''}><div class="lbl">${icon ? ic(icon) : ''}${esc(label)}</div><div class="val">${value}</div>${foot ? `<div class="foot">${foot}</div>` : ''}${spark ? `<canvas class="spark" id="${spark}"></canvas>` : ''}</div>`;
const panel = (title, body, { sub = '', act = '', id = '', flush = false, cls = '' } = {}) => `<section class="panel ${cls}" ${id ? `id="${id}"` : ''}>${title ? `<div class="panel-h"><h3>${title}</h3>${act ? `<div class="act">${act}</div>` : ''}${sub ? `<div class="sub">${sub}</div>` : ''}</div>` : ''}<div class="panel-b${flush ? ' flush' : ''}">${body}</div></section>`;
const lede = (title, text = '', act = '') => `<div class="lede"><div><h2>${title}</h2>${text ? `<p>${text}</p>` : ''}</div>${act ? `<div class="row">${act}</div>` : ''}</div>`;
const empty = (t, s = '') => `<div class="empty"><b>${esc(t)}</b>${esc(s)}</div>`;
const skel = (n = 4) => `<div class="stack" style="gap:10px;padding:6px 0">${Array.from({ length: n }, (_, i) => `<div class="skel" style="width:${90 - i * 12}%"></div>`).join('')}</div>`;
const bars = (rows, { money = false, color, max } = {}) => { if (!rows.length) return empty('Sem dados no período'); const mx = max || Math.max(...rows.map(r => r.v), 1); return `<div class="bars">${rows.map(r => `<div class="bar-row"><span class="t" title="${esc(r.t)}">${esc(r.t)}</span><span class="track"><span class="fill" style="width:${(r.v / mx * 100).toFixed(1)}%;${color || r.c ? `background:${r.c || color}` : ''}"></span></span><span class="v">${r.label != null ? esc(r.label) : money ? brlK(r.v) : fmt(r.v)}</span></div>`).join('')}</div>`; };
const pill = (t, tone = '') => `<span class="pill ${tone}">${esc(t)}</span>`;
const sw = (id, on, attrs = '') => `<label class="switch"><input type="checkbox" id="${id}" ${on ? 'checked' : ''} ${attrs}><span></span></label>`;
const seg = (id, opts, cur) => `<div class="seg" id="${id}">${opts.map(([v, l]) => `<button type="button" data-v="${esc(v)}" class="${String(v) === String(cur) ? 'on' : ''}">${esc(l)}</button>`).join('')}</div>`;
function bindSeg(id, fn) { const el = $('#' + id); if (!el) return; el._segFn = fn; if (el._segOn) return; el._segOn = 1; el.addEventListener('click', e => { const b = e.target.closest('button'); if (!b || !el.contains(b)) return; $$('button', el).forEach(x => x.classList.toggle('on', x === b)); el._segFn(b.dataset.v); }); }
function table(cols, rows, { onRow, emptyText = 'Nada por aqui.', stack = false } = {}) {
  if (!rows.length) return empty(emptyText);
  return `<div class="tbl-wrap"><table class="tbl${stack ? ' tstack' : ''}"><thead><tr>${cols.map(c => `<th class="${c.num ? 'num' : ''}">${esc(c.label)}</th>`).join('')}</tr></thead><tbody>${rows.map((r, i) => `<tr class="${onRow ? 'click' : ''}" data-i="${i}">${cols.map(c => `<td class="${c.num ? 'num' : ''}" data-l="${esc(c.label)}">${c.render ? c.render(r) : esc(r[c.k])}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`;
}
/* Um único ouvinte por elemento: recarregar a lista só troca as linhas, nunca empilha cliques antigos */
function bindRows(container, rows, fn) { if (!container) return; container._rowFn = i => fn(rows[i]); if (container._rowOn) return; container._rowOn = 1; container.addEventListener('click', e => { if (e.target.closest('button,a,input,label,select')) return; const tr = e.target.closest('tbody tr[data-i]'); if (tr && container.contains(tr)) container._rowFn(+tr.dataset.i); }); }
const pager = (p, fnName) => { if (!p) return ''; const { current_page: cp, total_pages: tp, total_count: tc } = p; return `<div class="pager"><span>${fmt(tc)} no total · página ${cp} de ${tp}</span><span class="row"><button class="btn sm" data-page="${cp - 1}" ${cp <= 1 ? 'disabled' : ''}>Anterior</button><button class="btn sm" data-page="${cp + 1}" ${cp >= tp ? 'disabled' : ''}>Próxima</button></span></div>`; };
function bindPager(root, fn) { if (!root) return; root._pageFn = fn; if (root._pageOn) return; root._pageOn = 1; root.addEventListener('click', e => { const b = e.target.closest('[data-page]'); if (b && !b.disabled) root._pageFn(+b.dataset.page); }); }

/* Toast */
function toast(msg, type = '') { const t = document.createElement('div'); t.className = 'toast ' + type; t.innerHTML = (type === 'err' || type === 'warn' ? ic('alert') : ic('check')) + `<span>${esc(msg)}</span>`; $('#toasts').appendChild(t); setTimeout(() => { t.style.opacity = '0'; t.style.transition = 'opacity .3s'; setTimeout(() => t.remove(), 300); }, type ? 6000 : 3800); }

/* Drawer & modal */
let lastFocus = null;
function openLayer(el) { lastFocus = document.activeElement; const sc = $('#scrim'); sc.classList.remove('hidden'); el.classList.remove('hidden'); requestAnimationFrame(() => { sc.classList.add('on'); el.classList.add('on'); }); }
function hideLater(el) { el.classList.remove('on'); setTimeout(() => { if (!el.classList.contains('on')) el.classList.add('hidden'); }, 220); }
function cancelPending() { const m = $('#modal'); if (m._cancel) { const c = m._cancel; m._cancel = null; c(); } }
function closeLayers() { cancelPending(); ['#drawer', '#modal', '#scrim'].forEach(s => hideLater($(s))); if (lastFocus && document.contains(lastFocus)) lastFocus.focus({ preventScroll: true }); }
function drawer(title, body, foot = '', sub = '') { const d = $('#drawer'); d.innerHTML = `<div class="drawer-h"><div style="flex:1"><h3>${title}</h3>${sub ? `<div class="small muted">${sub}</div>` : ''}</div><button class="btn icon ghost" data-close aria-label="Fechar">${ic('x')}</button></div><div class="drawer-b">${body}</div>${foot ? `<div class="drawer-f">${foot}</div>` : ''}`; openLayer(d); setTimeout(() => { const f = $('input,select,textarea,button:not([data-close])', d); if (f) f.focus({ preventScroll: true }); }, 60); return d; }
function closeModal() { cancelPending(); hideLater($('#modal')); if ($('#drawer').classList.contains('hidden')) hideLater($('#scrim')); }
function modal(html, wide = false) { const m = $('#modal'); cancelPending(); m.classList.toggle('wide', wide); m.innerHTML = html; openLayer(m); return m; }
function confirmBox({ title, text = '', okLabel = 'Confirmar', danger = false, input = null }) {
  return new Promise(resolve => {
    const m = modal(`<div class="modal-b"><h3>${esc(title)}</h3><p class="muted" style="margin:0 0 14px">${esc(text)}</p>${input ? `<label class="field"><span>${esc(input.label)}</span>${input.options ? `<select id="cb-in" class="input">${input.options.map(o => `<option>${esc(o)}</option>`).join('')}</select>` : `<textarea id="cb-in" class="input" placeholder="${esc(input.placeholder || '')}"></textarea>`}</label>` : ''}</div><div class="modal-f"><button class="btn" data-x>Cancelar</button><button class="btn ${danger ? 'danger' : 'primary'}" data-ok>${esc(okLabel)}</button></div>`);
    m._cancel = () => resolve(null);
    m.querySelector('[data-x]').onclick = () => { closeModal(); };
    m.querySelector('[data-ok]').onclick = () => { const v = input ? $('#cb-in').value : true; m._cancel = null; closeModal(); resolve(v === '' && input ? ' ' : v); };
  });
}
/* Item 10: banir pede o motivo, que a pessoa lê no aviso (app e e-mail) */
const BAN_REASONS = ['Assédio ou ofensa', 'Perfil falso', 'Golpe', 'Conteúdo impróprio', 'Menor de idade'];
async function banPrompt() {
  const r = await confirmBox({ title: 'Banir esta conta?', text: 'A pessoa recebe um aviso no app e por e-mail, com o motivo. Se tiver saldo na carteira, por 48 horas ela entra só para sacar. O mapa, o chat e o resto ficam bloqueados na hora.', okLabel: 'Banir e avisar', danger: true, input: { label: 'Motivo que a pessoa vai ler', options: BAN_REASONS } });
  return r && String(r).trim() ? String(r).trim() : null;
}
async function banUser(id, okMsg = 'Conta banida. A pessoa foi avisada.') { const reason = await banPrompt(); if (!reason) return null; return send(`${ADMIN}/users/${id}/ban`, 'PATCH', { reason }, okMsg); }
function banCallout(b) {
  if (!b) return '';
  const money = b.balance_cents > 0;
  return `<div class="ban-48" id="ud-48">${ic('lock')}<div><b>Conta banida${b.reason ? ': ' + esc(b.reason) : ''}.</b> ${money ? (b.can_withdraw ? `Faltam ${b.hours_left} h para sacar ${brl(b.balance_cents)}. A pessoa entra só na tela de saque.` : `O prazo de 48 horas acabou. ${brl(b.balance_cents)} continuam guardados na carteira e saem pelo suporte.`) : 'Sem saldo na carteira.'}</div></div>`;
}
function closeTop() { const m = $('#modal'), d = $('#drawer'); if (!m.classList.contains('hidden') && !d.classList.contains('hidden')) closeModal(); else closeLayers(); }
document.addEventListener('click', e => { if (e.target.closest('[data-close]') || e.target.id === 'scrim') closeTop(); });
document.addEventListener('keydown', e => { if (e.key === 'Escape') { if (!$('#cmd').classList.contains('hidden')) closeCmd(); else closeTop(); } if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); openCmd(); } });

/* ───────── Gráficos ───────── */
const cssv = n => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
const PALETTE = () => [cssv('--gold'), cssv('--ink-2'), cssv('--green'), '#C8643B', cssv('--blue'), '#C25B7A', '#2A8C8C', '#A07ACB', cssv('--sand'), cssv('--faint')];
function chart(id, cfg) {
  const el = document.getElementById(id); if (!el || !window.Chart) return null;
  if (S.charts[id]) S.charts[id].destroy();
  Chart.defaults.color = cssv('--muted'); Chart.defaults.borderColor = cssv('--line-2'); Chart.defaults.font.family = 'Inter, system-ui, sans-serif'; Chart.defaults.font.size = 11.5;
  const base = { responsive: true, maintainAspectRatio: false, interaction: { mode: 'index', intersect: false }, plugins: { legend: { display: false }, tooltip: { backgroundColor: cssv('--ink'), titleColor: cssv('--surface'), bodyColor: cssv('--surface'), padding: 10, cornerRadius: 10, boxPadding: 4 } } };
  cfg.options = deepMerge(base, cfg.options || {});
  S.charts[id] = new Chart(el, cfg); return S.charts[id];
}
function deepMerge(a, b) { const o = Array.isArray(a) ? a.slice() : Object.assign({}, a); for (const k in b) { o[k] = b[k] && typeof b[k] === 'object' && !Array.isArray(b[k]) && a[k] ? deepMerge(a[k], b[k]) : b[k]; } return o; }
const axes = (money = false) => ({ x: { grid: { display: false }, ticks: { maxTicksLimit: 8, maxRotation: 0 } }, y: { beginAtZero: true, grid: { color: cssv('--line-2') }, border: { display: false }, ticks: { maxTicksLimit: 5, callback: v => money ? brlK(v) : kfmt(v) } } });
function lineChart(id, labels, sets, money = false) {
  return chart(id, { type: 'line', data: { labels, datasets: sets.map((s, i) => ({ label: s.label, data: s.data, borderColor: s.color || PALETTE()[i], backgroundColor: (s.color || PALETTE()[i]) + (i === 0 ? '22' : '00'), fill: i === 0, borderWidth: 2, pointRadius: 0, pointHoverRadius: 4, tension: .35, borderDash: s.dash || [] })) }, options: { scales: axes(money), plugins: { legend: { display: sets.length > 1, position: 'top', align: 'end', labels: { boxWidth: 10, boxHeight: 10, usePointStyle: true } }, tooltip: { callbacks: { label: c => ' ' + c.dataset.label + ': ' + (money ? brl(c.raw) : fmt(c.raw)) } } } } });
}
function barChart(id, labels, sets, { money = false, stacked = false, horizontal = false } = {}) {
  return chart(id, { type: 'bar', data: { labels, datasets: sets.map((s, i) => ({ label: s.label, data: s.data, backgroundColor: s.colors || s.color || PALETTE()[i], borderRadius: 6, maxBarThickness: 38 })) }, options: { indexAxis: horizontal ? 'y' : 'x', scales: { x: Object.assign(axes(money).x, { stacked }), y: Object.assign(axes(money).y, { stacked }) }, plugins: { legend: { display: sets.length > 1, position: 'top', align: 'end', labels: { boxWidth: 10, boxHeight: 10, usePointStyle: true } }, tooltip: { callbacks: { label: c => ' ' + c.dataset.label + ': ' + (money ? brl(c.raw) : fmt(c.raw)) } } } } });
}
function donut(id, labels, data, colors) { return chart(id, { type: 'doughnut', data: { labels, datasets: [{ data, backgroundColor: colors || PALETTE(), borderWidth: 0, hoverOffset: 4 }] }, options: { cutout: '70%', interaction: { mode: 'nearest' }, plugins: { legend: { display: true, position: 'right', labels: { boxWidth: 10, boxHeight: 10, usePointStyle: true, padding: 12 } } } } }); }
function spark(id, data, color) { return chart(id, { type: 'line', data: { labels: data.map((_, i) => i), datasets: [{ data, borderColor: color || cssv('--gold'), borderWidth: 1.8, pointRadius: 0, tension: .4, fill: false }] }, options: { plugins: { tooltip: { enabled: false } }, scales: { x: { display: false }, y: { display: false } }, animation: false } }); }
const shortDate = s => { const [y, m, d] = s.split('-'); return d + '/' + m; };

/* ───────── Mapas ───────── */
// Mapa base sem chave de API. A CARTO (basemaps.cartocdn.com) passou a exigir chave e
// devolvia tiles com "API KEY REQUIRED" (dez/2026). Agora: Esri Gray Canvas (claro/escuro,
// fundo + camada de nomes; nível nativo até 16, acima disso o Leaflet amplia). Se a Esri
// falhar, troca sozinho para o OpenStreetMap padrão.
const ESRI = 'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/';
const ESRI_ATTR = 'Tiles &copy; Esri &mdash; Esri, HERE, Garmin, &copy; OpenStreetMap';
function tileLayer() {
  const shade = document.documentElement.dataset.theme === 'dark' ? 'Dark' : 'Light';
  const opts = { attribution: ESRI_ATTR, maxZoom: 19, maxNativeZoom: 16 };
  const base = L.tileLayer(`${ESRI}World_${shade}_Gray_Base/MapServer/tile/{z}/{y}/{x}`, opts);
  const labels = L.tileLayer(`${ESRI}World_${shade}_Gray_Reference/MapServer/tile/{z}/{y}/{x}`, { maxZoom: 19, maxNativeZoom: 16 });
  const group = L.layerGroup([base, labels]);
  let errors = 0;
  base.on('tileerror', () => {
    if (++errors !== 4 || !group._map) return;
    const m = group._map; m.removeLayer(group);
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', { attribution: '&copy; OpenStreetMap', maxZoom: 19 }).addTo(m);
  });
  return group;
}
function makeMap(id, view = [-14.5, -42], zoom = 4, opts = {}) { if (!window.L || !document.getElementById(id)) return null; if (S.maps[id]) { S.maps[id].remove(); } const m = L.map(id, Object.assign({ zoomControl: true, attributionControl: true }, opts)).setView(view, zoom); tileLayer().addTo(m); S.maps[id] = m; return m; }
function dotIcon(color, size = 10, pulse = false) { return L.divIcon({ className: '', html: `<span style="display:block;width:${size}px;height:${size}px;border-radius:50%;background:${color};border:2px solid #fff;box-shadow:0 0 0 ${pulse ? 3 : 0}px ${color}44,0 1px 3px rgba(0,0,0,.3)"></span>`, iconSize: [size, size], iconAnchor: [size / 2, size / 2] }); }

/* ───────── Navegação ───────── */
const NAV = [
  ['Comando', [['overview', 'Visão geral', 'home'], ['map', 'Mapa ao vivo', 'map'], ['users', 'Usuários', 'users'], ['cities', 'Cidades', 'city', 'novo']]],
  ['Crescimento', [['growth', 'Crescimento', 'trend'], ['engagement', 'Engajamento', 'heart']]],
  ['Receita', [['revenue', 'Receita', 'money', 'novo'], ['mimos', 'Mimos', 'gift', 'novo'], ['wallet', 'Carteira e saques', 'wallet', 'novo'], ['tiers', 'Free, Plus e Gold', 'sliders', 'novo'], ['coupons', 'Cupons e parcerias', 'tag', 'novo'], ['ads', 'Anúncios', 'mega', 'novo'], ['vouchers', 'Parceiros e vouchers', 'gift', 'novo'], ['plans', 'Planos', 'tag']]],
  ['Confiança', [['kyc', 'Verificação', 'shield'], ['reports', 'Denúncias', 'flag'], ['photos', 'Fotos', 'eye', 'novo'], ['stories', 'Stories', 'story', 'novo'], ['safety', 'Segurança', 'life', 'novo']]],
  ['Inteligência', [['market', 'Mercado e parceiros', 'chart', 'novo']]],
  ['Site', [['visits', 'Visitas', 'eye', 'novo'], ['siteedit', 'Editar site', 'edit', 'novo']]],
  ['Operação', [['broadcast', 'Comunicação', 'mega', 'novo'], ['prompts', 'Perfil e prompts', 'msg', 'novo'], ['settings', 'Configurações', 'sliders'], ['logs', 'Auditoria', 'list'], ['system', 'Sistema', 'pulse']]]
];
/* Telas do admin em Rails que continuam valendo (abrem fora da Central) */
const RAILS_LINKS = [['/admin/avisos', 'Avisos de atualização', 'mega', 'broadcast'], ['/admin/saques', 'Saques (detalhado)', 'pix', 'wallet'], ['/admin/settings', 'Valores avulsos', 'sliders', 'plans']];
/* Item 9: cada papel da equipe vê só as suas telas (lista vem de /api/v1/admin/me) */
const canSee = id => S.demo || !S.me || !Array.isArray(S.me.areas) || S.me.areas.includes(id);
const navItems = () => NAV.map(([g, items]) => [g, items.filter(it => canSee(it[0]))]).filter(([, items]) => items.length);
const firstRoute = () => { const n = navItems(); return n.length ? n[0][1][0][0] : null; };
const BADGE_OF = { kyc: 'pending_kyc', reports: 'pending_reports', wallet: 'pending_payouts', stories: 'reported_stories', photos: 'pending_photos' };
const routeInfo = r => { for (const [g, items] of NAV) for (const it of items) if (it[0] === r) return { group: g, id: it[0], label: it[1], icon: it[2] }; return { group: 'Central', id: r, label: 'Sem telas', icon: 'lock' }; };
function renderNav() {
  $('#nav').innerHTML = navItems().map(([g, items]) => `<div class="nav-group"><span>${g}</span>${items.map(([id, label, icon, tag]) => { const c = S.counts[BADGE_OF[id]]; return `<a class="nav-item${S.route === id ? ' on' : ''}" href="#${id}" data-r="${id}">${ic(icon)}<span>${label}</span>${c ? `<span class="badge${id === 'wallet' ? ' gold' : ''}">${c > 99 ? '99+' : c}</span>` : tag ? `<span class="new">${tag}</span>` : ''}</a>`; }).join('')}</div>`).join('')
    + (RAILS_LINKS.some(l => canSee(l[3])) ? `<div class="nav-group"><span>Outras telas do admin</span>${RAILS_LINKS.filter(l => canSee(l[3])).map(([href, label, icon]) => `<a class="nav-item" href="${href}">${ic(icon)}<span>${label}</span>${ic('ext', 'ext')}</a>`).join('')}</div>` : '');
}
async function go(route) {
  if (!MODULES[route]) route = 'overview';
  if (!canSee(route)) { const f = firstRoute(); if (!f) { renderNav(); $('#view').innerHTML = empty('Seu papel ainda não tem telas abertas.', ' Fale com o dono da Central.'); return; } route = f; }
  if (!$('#drawer').classList.contains('hidden') || !$('#modal').classList.contains('hidden')) closeLayers();
  const leaving = MODULES[S.route]; if (leaving && leaving.leave && S.route !== route) leaving.leave(); // ex.: Editar site salva o rascunho
  S.route = route; Object.values(S.charts).forEach(c => c.destroy()); S.charts = {}; Object.values(S.maps).forEach(m => m.remove()); S.maps = {};
  const info = routeInfo(route); $('#title').textContent = info.label; $('#crumb').textContent = info.group; document.title = info.label + ' · GeoMatch Central';
  renderNav(); $('#side').classList.remove('open');
  const old = $('#view'), v = old.cloneNode(false); old.replaceWith(v); v.innerHTML = skel(6); $('#preview-tag').classList.add('hidden');
  window.scrollTo(0, 0);
  S.busy = true; try { await MODULES[route].render(v); } catch (e) { console.error(e); v.innerHTML = empty('Algo deu errado ao abrir esta tela.', String(e.message || e)); }
  S.busy = false;
  if (S.previews.has(route) && !S.demo) markPreview();
}
window.addEventListener('hashchange', () => { if (!$('#app').classList.contains('hidden')) go(location.hash.slice(1)); });

/* ───────── Contadores globais (badges) ───────── */
// "1.284 online agora" da lateral: o mesmo número do card "Online agora" (últimos 5 min)
function paintOnline(n) { const el = $('#side-online-n'); if (el) el.textContent = n == null ? '—' : fmt(n); }
async function refreshCounts() {
  const d = await get(`${ADMIN}/stats`); if (!d) return;
  S.cache.stats = d;
  S.counts.pending_reports = d.moderation && d.moderation.pending_reports || 0;
  S.counts.pending_kyc = d.moderation && d.moderation.pending_kyc;
  S.counts.reported_stories = d.moderation && d.moderation.reported_stories;
  S.counts.pending_photos = d.moderation && d.moderation.pending_photos;
  S.counts.pending_payouts = d.wallet && d.wallet.pending_payouts;
  paintOnline(d.users && d.users.active_now);
  if (S.counts.pending_kyc == null) { const m = await get(`${ADMIN}/moderation`); if (m) S.counts.pending_kyc = (m.pagination && m.pagination.total_count) != null ? m.pagination.total_count : (m.pending || []).length; }
  renderNav();
}

/* ───────── Busca rápida (⌘K) ───────── */
let cmdItems = [], cmdIdx = 0;
function openCmd() {
  const c = $('#cmd'); c.innerHTML = `<input id="cmd-in" placeholder="Ir para uma tela ou buscar usuário por nome/e-mail…" autocomplete="off"><div class="cmd-list" id="cmd-list"></div>`; c.classList.remove('hidden');
  const sc = $('#scrim'); sc.classList.remove('hidden'); requestAnimationFrame(() => sc.classList.add('on'));
  const inp = $('#cmd-in'); inp.focus(); renderCmd('');
  inp.addEventListener('input', debounce(() => renderCmd(inp.value), 120));
  inp.addEventListener('keydown', e => { if (e.key === 'ArrowDown') { cmdIdx = Math.min(cmdIdx + 1, cmdItems.length - 1); paintCmd(); e.preventDefault(); } if (e.key === 'ArrowUp') { cmdIdx = Math.max(cmdIdx - 1, 0); paintCmd(); e.preventDefault(); } if (e.key === 'Enter' && cmdItems[cmdIdx]) cmdItems[cmdIdx].run(); });
}
function closeCmd() { $('#cmd').classList.add('hidden'); const sc = $('#scrim'); sc.classList.remove('on'); setTimeout(() => sc.classList.add('hidden'), 200); }
$('#scrim') && $('#scrim').addEventListener('click', closeCmd);
async function renderCmd(q) {
  const t = q.trim().toLowerCase();
  const nav = navItems().flatMap(([g, items]) => items.map(([id, label, icon]) => ({ label, icon, hint: g, run: () => { closeCmd(); location.hash = id; } }))).filter(x => !t || x.label.toLowerCase().includes(t));
  cmdItems = nav; cmdIdx = 0; paintCmd();
  if (t.length >= 2 && canSee('users')) {
    const d = await get(`${ADMIN}/users?page=1&q=${encodeURIComponent(t)}`);
    const us = (d && d.users || []).slice(0, 6).map(u => ({ label: u.name + ' · ' + (u.email || ''), icon: 'users', hint: (u.city || '') + ' · ' + (u.plan || 'Free'), run: () => { closeCmd(); openUser(u); } }));
    cmdItems = nav.concat(us); paintCmd();
  }
}
function paintCmd() { $('#cmd-list').innerHTML = cmdItems.length ? cmdItems.map((x, i) => `<div class="cmd-item${i === cmdIdx ? ' on' : ''}" data-i="${i}">${ic(x.icon)}<span>${esc(x.label)}</span><small>${esc(x.hint)}</small></div>`).join('') : empty('Nada encontrado'); $$('#cmd-list .cmd-item').forEach(el => el.onclick = () => cmdItems[+el.dataset.i].run()); }

/* ───────── Sessão ───────── */
function showApp() {
  if (!S.demo) document.cookie = 'gm_staff=1; path=/; max-age=31536000; samesite=lax' + (location.protocol === 'https:' ? '; secure' : '');
  $('#login').classList.add('hidden'); $('#app').classList.remove('hidden');
  $('#me-name').textContent = (S.name || 'Admin').split(' ')[0]; $('#me-name').title = S.name; $('#me-avatar').textContent = initials(S.name).charAt(0);
  $('#me-role').textContent = S.demo ? 'Demonstração' : (S.me && S.me.role_label) || 'Administrador';
  const db = $('#demo-bar'); db.classList.toggle('hidden', !S.demo && !S.mfaOff);
  db.innerHTML = S.demo ? `${ic('info')}<span><b>Modo demonstração.</b> Números e pessoas são exemplos gerados; nenhuma alteração vai para o servidor.</span><button id="demo-exit">Sair da demonstração</button>`
    : `${ic('lock')}<span><b>Código no celular desligado.</b> Rode o SQL da migration 20261229120000 no banco para a Central pedir o código ao entrar.</span>`;
  const ex = $('#demo-exit'); if (ex) ex.onclick = logout;
  refreshCounts(); go(location.hash.slice(1) || 'overview'); startTick();
}
function logout() { S.token = null; S.demo = false; S.me = null; store.set('gm_admin_token', null); store.set('gm_admin_name', null); store.set('gm_admin_me', null); resetLogin(); try { sessionStorage.removeItem('gm_demo'); } catch (e) { } clearInterval(S.timer); $('#app').classList.add('hidden'); $('#login').classList.remove('hidden'); }
function startTick() { clearInterval(S.timer); S.tick = REFRESH_SEC; S.timer = setInterval(() => { S.tick--; if (S.tick <= 0) { S.tick = REFRESH_SEC; refreshCounts(); const m = MODULES[S.route]; if (m && m.live) m.live(); } const t = $('#tick'); if (t) t.textContent = S.tick; }, 1000); }

function boot() {
  $('#theme-btn').innerHTML = ic(document.documentElement.dataset.theme === 'dark' ? 'sun' : 'moon');
  $('#logout-btn').innerHTML = ic('logout'); $('#menu-btn').innerHTML = ic('menu');
  $('#search-btn').innerHTML = ic('search') + '<span>Buscar ou ir para…</span><kbd>⌘K</kbd>';
  $('#side-search').innerHTML = ic('search') + '<span>Buscar</span><kbd>⌘K</kbd>';
  $('#search-btn').onclick = openCmd; $('#side-search').onclick = openCmd; $('#logout-btn').onclick = logout;
  $('#menu-btn').onclick = () => $('#side').classList.toggle('open');
  $('#refresh-btn').onclick = () => { if (S.busy) return; S.tick = REFRESH_SEC; refreshCounts(); go(S.route); };
  $('#theme-btn').onclick = () => { const r = document.documentElement; const nx = r.dataset.theme === 'dark' ? 'light' : 'dark'; r.dataset.theme = nx; store.set('gm_admin_theme', nx); $('#theme-btn').innerHTML = ic(nx === 'dark' ? 'sun' : 'moon'); go(S.route); };
  $('#demo-btn').onclick = () => { S.demo = true; S.name = 'Samuel Santiago'; try { sessionStorage.setItem('gm_demo', '1'); } catch (e) { } showApp(); };
  $('#login-form').addEventListener('submit', async e => {
    e.preventDefault(); const btn = $('#login-btn'); loginErr(''); btn.disabled = true; btn.textContent = 'Verificando…';
    try {
      const data = await postAuth(`${ADMIN}/session`, { email: $('#login-email').value, password: $('#login-pass').value, device_id: deviceId() });
      $('#login-pass').value = '';
      if (data.token) return finishLogin(data);
      S.challenge = data.challenge; showOtp(data);
    } catch (ex) { loginErr(ex.message); }
    finally { btn.disabled = false; btn.textContent = 'Entrar'; }
  });
  $('#otp-form').addEventListener('submit', async e => {
    e.preventDefault(); const btn = $('#otp-btn'); loginErr(''); btn.disabled = true; btn.textContent = 'Confirmando…';
    try {
      const data = await postAuth(`${ADMIN}/session/otp`, { challenge: S.challenge, code: $('#otp-code').value, device_id: deviceId() });
      if (data.backup_codes && data.backup_codes.length) return showBackupCodes(data);
      if (data.used_backup_code) toast(`Código de reserva usado. Restam ${data.backup_codes_left}.`, 'warn');
      finishLogin(data);
    } catch (ex) { if (ex.restart) resetLogin(); loginErr(ex.message); }
    finally { btn.disabled = false; btn.textContent = 'Confirmar código'; }
  });
  $('#otp-back').onclick = () => { resetLogin(); loginErr(''); };
  let demo = false; try { demo = sessionStorage.getItem('gm_demo') === '1'; } catch (e) { }
  const tok = store.get('gm_admin_token');
  if (demo || window.GM_SHOWCASE) { S.demo = true; S.name = 'Samuel Santiago'; showApp(); }
  else if (tok) {
    S.token = tok; S.name = store.get('gm_admin_name') || 'Admin'; try { S.me = JSON.parse(store.get('gm_admin_me') || 'null'); } catch (e) { S.me = null; }
    showApp();
    get(`${ADMIN}/me`).then(d => { if (!d || !d.user) return; S.me = d.user; S.mfaOff = !!d.mfa_unavailable; store.set('gm_admin_me', JSON.stringify(d.user)); showApp(); });
  }
  else $('#login').classList.remove('hidden');
}

/* ───────── Entrada (item 8): senha → código do celular → acesso de 12 horas ───────── */
function loginErr(msg) { const err = $('#login-err'); err.textContent = msg || ''; err.classList.toggle('hidden', !msg); }
function deviceId() { let id = store.get('gm_admin_device'); if (!id) { id = (crypto.randomUUID ? crypto.randomUUID() : String(Date.now()) + Math.random().toString(16).slice(2)); store.set('gm_admin_device', id); } return id; }
async function postAuth(url, body) {
  let res; try { res = await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' }, body: JSON.stringify(body) }); } catch (e) { throw new Error('Sem conexão com o servidor.'); }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) { const er = new Error(data.error || 'Não foi possível entrar. Tente de novo.'); er.restart = !!data.restart; throw er; }
  return data;
}
function showOtp(data) {
  $('#login-form').classList.add('hidden'); $('#demo-wrap').classList.add('hidden'); $('#otp-form').classList.remove('hidden');
  const setup = data.step === 'otp_setup', box = $('#otp-setup');
  box.classList.toggle('hidden', !setup);
  $('.login-card h2').textContent = setup ? 'Ative o código no celular' : 'Código do celular';
  $('.login-card .sub').textContent = setup ? 'É obrigatório para entrar na Central. Leva um minuto, e só na primeira vez.' : 'A senha está certa. Falta o código que aparece no aplicativo autenticador.';
  if (setup) box.innerHTML = `<ol><li>Instale um aplicativo autenticador (Google Authenticator, Microsoft Authenticator ou Authy).</li><li>No aplicativo, toque em adicionar e aponte a câmera para o QR Code.</li><li>Digite abaixo os 6 números que aparecem.</li></ol>${data.qr_svg ? `<div class="otp-qr">${data.qr_svg}</div>` : ''}<span class="otp-secret" title="Sem câmera? Digite esta chave no aplicativo">${esc(data.secret || '')}</span>`;
  $('#otp-hint').classList.toggle('hidden', setup);
  $('#otp-code').value = ''; setTimeout(() => $('#otp-code').focus(), 30);
}
function showBackupCodes(data) {
  $('#otp-form').classList.add('hidden'); const b = $('#otp-backup'); b.classList.remove('hidden');
  $('.login-card h2').textContent = 'Guarde os códigos de reserva'; $('.login-card .sub').textContent = 'Se perder o celular, cada código abre a Central uma vez. Eles não aparecem de novo.';
  b.innerHTML = `<div class="backup-codes">${data.backup_codes.map(c => `<code>${esc(c)}</code>`).join('')}</div><button class="btn lg" id="bk-copy" type="button">${ic('copy')} Copiar os códigos</button><button class="btn primary lg" id="bk-ok" type="button" style="margin-top:10px">Já guardei, entrar</button>`;
  $('#bk-copy').onclick = async () => { try { await navigator.clipboard.writeText(data.backup_codes.join('\n')); toast('Códigos copiados'); } catch (e) { toast('Não deu para copiar. Anote os códigos.', 'warn'); } };
  $('#bk-ok').onclick = () => finishLogin(data);
}
function finishLogin(data) {
  S.token = data.token; S.me = data.user || null; S.name = (data.user && data.user.name) || 'Admin'; S.demo = false; S.mfaOff = !!data.mfa_unavailable;
  store.set('gm_admin_token', S.token); store.set('gm_admin_name', S.name); store.set('gm_admin_me', JSON.stringify(S.me));
  resetLogin(); showApp();
}
function resetLogin() {
  S.challenge = null; const q = s => document.querySelector(s); if (!q('#login-form')) return;
  q('#login-form').classList.remove('hidden'); q('#demo-wrap').classList.remove('hidden'); q('#otp-form').classList.add('hidden'); q('#otp-backup').classList.add('hidden');
  q('.login-card h2').textContent = 'Entrar na Central'; q('.login-card .sub').textContent = 'Use sua conta de administrador do GeoMatch.';
}
