/* ═══════════════════════════════════════════════════════════════
   GeoMatch Central — dados de demonstração + roteador de mock.
   Usado (1) no modo demonstração e (2) como PRÉVIA quando um endpoint
   novo ainda não existe no backend (GET que responde 404).
   Os formatos espelham os endpoints reais já existentes e o contrato
   dos novos, descrito em API_BACKEND.md.
═══════════════════════════════════════════════════════════════ */
var GMDemo = (function () {
  'use strict';
  let seed = 20261204;
  const rnd = () => { seed |= 0; seed = seed + 0x6D2B79F5 | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
  const ri = (a, b) => Math.floor(rnd() * (b - a + 1)) + a;
  const pick = a => a[Math.floor(rnd() * a.length)];
  const day = 864e5;
  const now = Date.now();
  const iso = t => new Date(t).toISOString();
  const ymd = t => { const d = new Date(t); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); };

  const PHONE_SVG = 'data:image/svg+xml;utf8,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 78 169"><defs><linearGradient id="g" x2="0" y2="1"><stop offset="0" stop-color="#2a2218"/><stop offset="1" stop-color="#7a5b2e"/></linearGradient></defs><rect width="78" height="169" fill="url(#g)"/><circle cx="39" cy="80" r="16" fill="none" stroke="#EBCF9E" stroke-width="2"/><circle cx="39" cy="80" r="4" fill="#EBCF9E"/></svg>');
  const SITE_SECTIONS = { como_funciona: 'Como funciona', onde_usar: 'Onde usar', conheca_app: 'Conheça o app', seguranca: 'Segurança', filtro: 'Explorar cidades', gold: 'GeoMatch Gold', mimos: 'Mimos', depoimentos: 'Depoimentos', historia: 'Nossa história', perguntas: 'Perguntas', empresas: 'Empresas e imprensa' };
  const siteDemo = () => ({
    hero: { badge: 'Pessoas reais perto de você', sub: 'GeoMatch mostra pessoas reais a até **300 metros** de você — em tempo real.', support: 'Conecte-se, converse e marque algo. Quem está mais perto aparece primeiro. Só conexões reais.', proof: ['🇧🇷 Feito no Brasil', 'Disponível agora', '100% gratuito para começar'], marquee: ['300 metros', 'Tempo real', 'Quem está perto primeiro', 'Perfis verificados'] },
    como_funciona: { kicker: 'Como funciona', title: 'Simples *assim.*', text: 'Em menos de 1 minuto você já está no mapa.', steps: [{ title: 'Abra o mapa', text: 'Permita a localização e você já aparece no mapa.' }, { title: 'Dê um oi', text: 'Gostou de alguém? Dê um oi, que vale por 24 horas.' }] },
    conheca_app: { kicker: 'Conheça o app', title: 'Um app pensado em *cada detalhe.*', text: 'Conheça as telas que fazem o GeoMatch diferente.', rows: [{ image_alt: 'Mapa em tempo real do GeoMatch', image: null, tag: 'O mapa em tempo real', icon: '🗺️', title: 'O mapa que conecta de verdade', text: 'Veja em tempo real quem está a até **300 metros** de você.', text2: 'Toque em um pin para ver a pessoa.' }] },
    gold: { badge: '★ Gold ★', title: 'GeoMatch *Gold.*', text: 'Para quem quer uma experiência completa — e uma camada extra de privacidade.' },
    perguntas: { kicker: 'Perguntas frequentes', title: 'Ficou com *dúvida?*', items: [{ id: 'p1', question: 'Preciso pagar para usar?', answer: 'Não. Dá para usar de graça, com limites diários.', open: true, visible: true }, { id: 'p2', question: 'Quem pode me ver?', answer: 'No mapa, só quem está a até 300 metros.', open: false, visible: true }, { id: 'p5', question: 'Como começo uma conversa?', answer: 'Dê um oi ou mande uma mensagem. No plano grátis, são {mensagens_gratis} por dia.', open: false, visible: true }] },
    depoimentos: { kicker: 'Conexões reais', title: 'O que dizem quem *já se conectou.*', items: [{ id: 'd1', badge: '🤝 Amizade', quote: 'Tava num show sozinha e encontrei duas meninas a 80 metros de mim.', name: 'Camila R., 24 anos', place: 'Salvador, BA', wide: false, visible: true }, { id: 'd2', badge: '❤️ Relacionamento', quote: 'Conheci meu namorado num domingo no parque.', name: 'Luana M., 27 anos', place: 'São Paulo, SP', wide: false, visible: true }] },
    baixar: { kicker: 'Para todo mundo', title: 'Feito para *todo brasileiro.*' },
    sections: Object.keys(SITE_SECTIONS).map(key => ({ key, visible: true })),
    banner: { enabled: false, text: '', link_label: '', link_url: '', ends_at: null },
    video: { asset_id: null, after: 'conheca_app', kicker: '', title: '', text: '' }
  });

  const CITIES = [
    { city: 'Salvador', state: 'BA', lat: -12.9714, lng: -38.5014, w: 34 },
    { city: 'Lauro de Freitas', state: 'BA', lat: -12.8978, lng: -38.3274, w: 8 },
    { city: 'São Paulo', state: 'SP', lat: -23.5505, lng: -46.6333, w: 14 },
    { city: 'Rio de Janeiro', state: 'RJ', lat: -22.9068, lng: -43.1729, w: 10 },
    { city: 'Recife', state: 'PE', lat: -8.0476, lng: -34.877, w: 8 },
    { city: 'Fortaleza', state: 'CE', lat: -3.7319, lng: -38.5267, w: 6 },
    { city: 'Feira de Santana', state: 'BA', lat: -12.2664, lng: -38.9663, w: 5 },
    { city: 'Aracaju', state: 'SE', lat: -10.9472, lng: -37.0731, w: 4 },
    { city: 'Porto Seguro', state: 'BA', lat: -16.4435, lng: -39.0643, w: 4 },
    { city: 'Belo Horizonte', state: 'MG', lat: -19.9167, lng: -43.9345, w: 4 },
    { city: 'Brasília', state: 'DF', lat: -15.7939, lng: -47.8828, w: 3 }
  ];
  const wCity = () => { const tot = CITIES.reduce((a, c) => a + c.w, 0); let r = rnd() * tot; for (const c of CITIES) { if ((r -= c.w) < 0) return c; } return CITIES[0]; };
  const F = ['Ana', 'Beatriz', 'Carol', 'Daniela', 'Júlia', 'Larissa', 'Mariana', 'Luana', 'Camila', 'Isabela', 'Taís', 'Rafaela', 'Bruna', 'Letícia', 'Yasmin', 'Gabriela'];
  const M = ['Lucas', 'Pedro', 'Rafael', 'Gabriel', 'Thiago', 'Bruno', 'Caio', 'Matheus', 'Diego', 'Igor', 'Vinícius', 'Felipe', 'Henrique', 'Leandro', 'Danilo', 'Rodrigo'];
  const S = ['Santos', 'Oliveira', 'Souza', 'Lima', 'Costa', 'Pereira', 'Almeida', 'Ribeiro', 'Carvalho', 'Barbosa', 'Rocha', 'Nascimento', 'Moura', 'Teixeira'];
  const EDU = ['medio_completo', 'superior_incompleto', 'superior_completo', 'pos_graduacao', 'mestrado'];
  const EDU_L = { medio_completo: 'Médio completo', superior_incompleto: 'Superior incompleto', superior_completo: 'Superior completo', pos_graduacao: 'Pós-graduação', mestrado: 'Mestrado' };
  const PLANS = [
    { id: 1, code: 'free', name: 'Free', description: 'Para começar: apareça no mapa e converse com quem está perto.', price_cents: 0, price_currency: 'BRL', duration_days: 0, max_likes_per_day: 30, has_boost: false, has_incognito: false, active: true, is_recommended: false, active_subscriptions: 0,
      features: { unlimited_map: false, see_who_liked: false, see_my_likes: false, unlimited_messages: false, hide_age: false, explore_cities: false, rewind: false } },
    { id: 2, code: 'plus', name: 'Plus', description: 'Descubra quem te deu oi e aproveite o mapa sem limites.', price_cents: 1999, price_currency: 'BRL', duration_days: 30, max_likes_per_day: 0, has_boost: false, has_incognito: false, active: true, is_recommended: true, active_subscriptions: 642,
      features: { unlimited_map: true, see_who_liked: true, see_my_likes: true, unlimited_messages: true, hide_age: false, explore_cities: false, rewind: false } },
    { id: 3, code: 'gold', name: 'Gold', description: 'Tudo liberado. Veja sem ser visto e fale com quem quiser.', price_cents: 4799, price_currency: 'BRL', duration_days: 30, max_likes_per_day: 0, has_boost: true, has_incognito: true, active: true, is_recommended: false, active_subscriptions: 233,
      features: { unlimited_map: true, see_who_liked: true, see_my_likes: true, unlimited_messages: true, hide_age: true, explore_cities: true, rewind: true } }
  ];

  const users = [];
  for (let i = 0; i < 180; i++) {
    const g = rnd() < 0.53 ? 'male' : (rnd() < 0.95 ? 'female' : 'non_binary');
    const first = g === 'female' ? pick(F) : g === 'male' ? pick(M) : pick(F.concat(M));
    const c = wCity();
    const created = now - ri(0, 210) * day - ri(0, 86400) * 1000;
    const seen = Math.min(now, created + ri(0, 200) * day);
    const online = rnd() < 0.18;
    const planR = rnd();
    const plan = planR < 0.86 ? 'Free' : planR < 0.96 ? 'Plus' : 'Gold';
    users.push({
      id: 4100 + i, name: first + ' ' + pick(S), email: (first + '.' + pick(S)).toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '') + ri(1, 99) + '@email.com',
      gender: g, age: ri(19, 44), city: c.city, state: c.state, plan, plan_is_admin_grant: plan !== 'Free' && rnd() < 0.05,
      education_level: pick(EDU), created_at: iso(created), last_seen_at: iso(online ? now - ri(0, 280) * 1000 : seen),
      banned: rnd() < 0.03, admin: i === 0, verified: rnd() < 0.62, is_online: online,
      lat: c.lat + (rnd() - 0.5) * 0.12, lng: c.lng + (rnd() - 0.5) * 0.12,
      wallet_cents: rnd() < 0.3 ? ri(0, 48000) : 0, mimos_sent: ri(0, 14), mimos_received: ri(0, 22), reports_against: rnd() < 0.08 ? ri(1, 4) : 0
    });
  }
  users[0].name = 'Samuel Santiago'; users[0].plan = 'Gold'; users[0].city = 'Salvador'; users[0].state = 'BA';
  users.forEach(u => { u.education_label = EDU_L[u.education_level]; });
  const uById = id => users.find(u => u.id === Number(id));
  const lite = u => ({ id: u.id, name: u.name, email: u.email, avatar_url: null, verified: u.verified, created_at: u.created_at, city: u.city });

  /* ───── Catálogo de mimos (tabela oficial: 48 mimos · 8 categorias · 3 níveis) ───── */
  const RAW = [
    ['rapidos', 'Mimos rápidos', '🌹', [['Rosa', '🌹', 'rosa|rosa vermelha|buquê de rosas', [290, 490, 990]], ['Coração', '❤️', 'coração|coração brilhante|chuva de corações', [290, 490, 990]], ['Piscadinha', '😉', 'piscadinha|beijinho|abraço apertado', [190, 390, 690]]]],
    ['bebidas', 'Bebidas', '🍹', [['Água de coco', '🥥', 'coco gelado|coco grande|garrafa 1L', [790, 1290, 1990]], ['Café', '☕', 'espresso|cappuccino|café especial + doce', [790, 1490, 2490]], ['Energético', '⚡', 'lata|lata grande|drink com energético', [1290, 1990, 2990]], ['Cerveja / chopp', '🍺', 'long neck|chopp 500ml|chopp artesanal', [990, 1690, 2990]], ['Drink', '🍹', 'caipirinha|caipiroska / gin|drink autoral', [1990, 3490, 5490]], ['Balde de cerveja', '🪣', '5 long necks|10 long necks|balde premium', [4990, 7990, 11990]], ['Vinho', '🍷', 'nacional|importado|reserva', [6990, 12990, 29990]], ['Espumante', '🥂', 'nacional|prosecco|espumante premium', [7990, 15990, 34990]], ['Champanhe', '🍾', 'champanhe|champanhe premium|edição especial', [39990, 79990, 149990]]]],
    ['comidas', 'Comidas', '🍔', [['Picolé / sorvete', '🍦', 'picolé|paleta gourmet|pote premium', [990, 1990, 2990]], ['Acarajé', '🧆', 'simples|completo|acarajé + bebida', [1290, 1990, 2990]], ['Crepe', '🥞', 'salgado|recheado|doce + salgado', [1990, 2990, 3990]], ['Pizza', '🍕', 'fatia|pizza média|pizza grande premium', [1490, 5990, 9990]], ['Açaí', '🫐', '300ml|500ml|700ml completo', [2490, 3990, 5990]], ['Hambúrguer', '🍔', 'smash|artesanal|combo artesanal', [2990, 4990, 7990]], ['Sushi', '🍣', 'combinado 20 peças|40 peças|rodízio', [5990, 9990, 17990]], ['Jantar a dois', '🍽️', 'casual|restaurante|alta gastronomia', [19990, 34990, 69990]]]],
    ['beleza', 'Saúde & beleza', '💅', [['Esmaltação', '💅', 'mão|pé e mão|em gel', [2990, 4990, 8990]], ['Barbearia', '💈', 'corte|corte + barba|dia do barbeiro', [3990, 6990, 11990]], ['Cabelo', '💇', 'escova|hidratação + escova|tratamento completo', [4990, 8990, 14990]], ['Kit skincare', '🧴', 'básico|completo|premium', [7990, 14990, 29990]], ['Massagem', '💆', '30 min|60 min|pedras quentes', [9990, 15990, 24990]], ['Kit salão de beleza', '💄', 'cabelo + unha|+ maquiagem|dia da noiva', [14990, 24990, 44990]], ['Day spa', '🧖', 'meio período|dia inteiro|spa a dois', [24990, 44990, 79990]]]],
    ['presentes', 'Presentes & estilo', '🎁', [['Chocolate', '🍫', 'barra|caixa de bombons|chocolate premium', [1490, 3990, 8990]], ['Flores', '💐', 'rosa única|buquê|arranjo especial', [2990, 7990, 15990]], ['Camisa', '👕', 'básica|de marca|grife', [6990, 12990, 24990]], ['Camisa de time', '⚽', 'torcedor|oficial|versão jogador', [19990, 34990, 49990]], ['Óculos de sol', '🕶️', 'casual|de marca|grife', [9990, 24990, 69990]], ['Perfume', '🌸', 'nacional|nacional premium|lançamento', [15990, 24990, 37990]], ['Perfume importado', '✨', 'importado|importado de marca|grife', [39990, 69990, 129990]]]],
    ['fitness', 'Fitness', '🏋️', [['Isotônico', '🥤', 'isotônico|bebida proteica|kit hidratação', [790, 1290, 1990]], ['Diária de academia', '🏋️', 'diária|diária premium|aula especial', [2990, 4990, 7990]], ['1 mês de academia', '💪', 'plano básico|plano rede|academia premium', [9990, 13990, 29990]], ['Inscrição de corrida', '🏃', '5 km|10 km|meia maratona', [8990, 14990, 24990]], ['Suplemento', '🧪', 'creatina|whey|kit completo', [9990, 16990, 24990]]]],
    ['role', 'Rolê & experiências', '🎉', [['Uber', '🚗', 'corrida curta|média|longa / carro premium', [1990, 3990, 6990]], ['Cinema', '🎬', 'ingresso|ingresso + pipoca|sala VIP', [2990, 5990, 9990]], ['Balada', '🪩', 'pista|área VIP|open bar', [4990, 9990, 19990]], ['Show', '🎤', 'pista|pista premium|camarote', [14990, 29990, 59990]], ['Passeio de barco', '⛵', 'escuna|lancha compartilhada|passeio privativo', [14990, 29990, 119990]], ['Camarote', '🎟️', 'camarote|camarote open bar|camarote VIP', [49990, 99990, 199990]]]],
    ['vip', 'VIP', '👑', [['Coroa (Rei/Rainha do rolê)', '👑', 'coroa|coroa de ouro|coroa de diamante', [99990, 199990, 499990]], ['Fim de semana na praia', '🏖️', '1 noite|2 noites|resort', [149990, 299990, 599990]], ['Diamante', '💎', 'diamante|diamante raro|diamante lendário', [299990, 499990, 999990]]]]
  ];
  const TIER_KEYS = [['simples', 'Simples'], ['especial', 'Especial'], ['premium', 'Premium']];
  let itemId = 1;
  const mimoCatalog = {
    categories: RAW.map(([key, name, icon, items], ci) => ({
      id: ci + 1, key, name, icon, position: ci + 1, active: true,
      items: items.map(([nm, ic, labels, prices], ii) => {
        const lb = labels.split('|');
        const popular = ci < 3 ? 1 : ci < 6 ? 0.45 : 0.08;
        const sent = Math.round((ri(20, 340) * popular) / (1 + Math.log10(prices[1] / 300)));
        return {
          id: itemId++, name: nm, icon: ic, description: '', position: ii + 1, active: !(ci === 7 && ii === 2 && false), featured: ['Água de coco', 'Drink', 'Acarajé', 'Rosa', 'Açaí'].includes(nm),
          tiers: TIER_KEYS.map(([k, n], ti) => ({ key: k, name: n, label: lb[ti], price_cents: prices[ti] })),
          stats: { sent_30d: sent, gmv_30d_cents: Math.round(sent * (prices[0] * 0.35 + prices[1] * 0.45 + prices[2] * 0.2)) }
        };
      })
    })),
    settings: { total_pct: 12, platform_fee_pct: 7.01, gateway_fee_pct: 4.99, custom_enabled: true, custom_min_cents: 500, custom_max_cents: 100000, phone_gift_enabled: false, gift_claim_days: 30, daily_send_limit_cents: 300000, min_withdrawal_cents: 2000, min_deposit_cents: 1000, kyc_required_to_withdraw: true, thanks_enabled: true }
  };
  const allItems = () => mimoCatalog.categories.flatMap(c => c.items.map(i => Object.assign({ category_key: c.key, category_name: c.name }, i)));

  /* ───── Série diária (90 dias) ───── */
  const series = [];
  for (let d = 89; d >= 0; d--) {
    const t = now - d * day; const dow = new Date(t).getDay(); const wk = (dow === 5 || dow === 6) ? 1.45 : dow === 0 ? 1.2 : 1;
    const growth = 1 + (89 - d) / 120;
    const signups = Math.round((ri(70, 120) * growth) * wk);
    const mimos = Math.round(ri(55, 95) * growth * wk);
    const gmv = Math.round(mimos * ri(2600, 4200));
    series.push({ date: ymd(t), signups, dau: Math.round(ri(2600, 3200) * growth * wk), matches: Math.round(ri(480, 720) * growth * wk), messages: Math.round(ri(16000, 24000) * growth * wk), mimos, gmv_cents: gmv, subs_cents: Math.round(ri(180000, 260000) * growth), deposits_cents: Math.round(gmv * 0.55), withdrawals_cents: Math.round(gmv * 0.38) });
  }
  const last = n => series.slice(-n);
  const sum = (arr, k) => arr.reduce((a, r) => a + (r[k] || 0), 0);

  /* ───── Denúncias ───── */
  const CATS = ['harassment', 'fake_profile', 'spam', 'inappropriate_content', 'underage', 'scam', 'other'];
  const DESCS = {
    harassment: 'Mandou várias mensagens insistentes depois que eu disse que não tinha interesse.', fake_profile: 'As fotos são de uma influenciadora conhecida, achei no Instagram.', spam: 'Fica mandando link de grupo de apostas para todo mundo.',
    inappropriate_content: 'Enviou foto íntima sem eu pedir.', underage: 'Na conversa disse que tem 16 anos.', scam: 'Pediu Pix dizendo que estava sem dinheiro para voltar para casa.', other: 'Comportamento estranho, pediu meu endereço logo no início.'
  };
  const reports = [];
  for (let i = 0; i < 64; i++) {
    const cat = pick(CATS.concat(['harassment', 'fake_profile', 'spam', 'scam']));
    const rep = pick(users), tgt = pick(users);
    reports.push({ id: 900 + i, category: cat, description: DESCS[cat], created_at: iso(now - ri(0, 40) * day - ri(0, 80000) * 1000), resolved: i > 16 && rnd() < 0.8, reporter: { id: rep.id, name: rep.name, email: rep.email }, reported: { id: tgt.id, name: tgt.name, email: tgt.email, banned: tgt.banned, reports_count: ri(1, 5) }, photos: rnd() < 0.4 ? ri(1, 3) : 0 });
  }
  reports.sort((a, b) => b.created_at.localeCompare(a.created_at));

  /* ───── KYC ───── */
  const kyc = { pending: [], verified: [], rejected: [] };
  users.slice(1, 40).forEach((u, i) => {
    const bucket = i < 11 ? 'pending' : i < 30 ? 'verified' : 'rejected';
    const sc = bucket === 'pending' ? rnd() * 0.5 + 0.35 : bucket === 'verified' ? 0.86 + rnd() * 0.13 : rnd() * 0.4;
    kyc[bucket].push(Object.assign(lite(u), { ai_moderation_status: bucket === 'pending' ? pick(['manual_review', 'manual_review', 'pending', 'error']) : bucket === 'verified' ? 'approved' : 'rejected', ai_moderation_score: sc, ai_moderation_details: bucket === 'rejected' ? { reason: pick(['face_mismatch', 'no_face_in_selfie', 'name_not_found_in_document']) } : {}, document_front_url: null, document_back_url: null, selfie_with_document_url: null }));
  });

  /* ───── Saques ───── */
  const FLAGS = { new_account: 'Conta com menos de 7 dias', no_kyc: 'Sem verificação de identidade', few_senders: 'Recebeu de 1–2 contas só', pix_mismatch: 'Chave Pix de outro titular', velocity: 'Muitos mimos em poucas horas', high_amount: 'Valor acima do normal' };
  const payouts = [];
  for (let i = 0; i < 26; i++) {
    const u = pick(users); const fl = [];
    if (rnd() < 0.18) fl.push('new_account'); if (!u.verified && rnd() < 0.6) fl.push('no_kyc'); if (rnd() < 0.15) fl.push('few_senders'); if (rnd() < 0.08) fl.push('pix_mismatch'); if (rnd() < 0.1) fl.push('velocity');
    const amt = rnd() < 0.1 ? ri(80000, 250000) : ri(2000, 42000); if (amt > 80000) fl.push('high_amount');
    const st = i < 9 ? 'pending' : rnd() < 0.85 ? 'paid' : 'rejected';
    const kt = pick(['cpf', 'email', 'phone', 'random']);
    payouts.push({ id: 7000 + i, status: st, amount_cents: amt, pix_key_type: kt, pix_key_masked: kt === 'cpf' ? '***.' + ri(100, 999) + '.' + ri(100, 999) + '-**' : kt === 'email' ? u.email.replace(/^(.{2}).*(@.*)$/, '$1•••$2') : kt === 'phone' ? '(71) 9••••-' + ri(1000, 9999) : '••••-' + ri(1000, 9999), created_at: iso(now - (i < 9 ? ri(0, 50) * 3600e3 : ri(1, 40) * day)), processed_at: st === 'pending' ? null : iso(now - ri(0, 30) * day), user: Object.assign(lite(u), { wallet_cents: u.wallet_cents + amt, account_age_days: Math.round((now - Date.parse(u.created_at)) / day), mimos_received_30d: ri(1, 40), distinct_senders_30d: fl.includes('few_senders') ? ri(1, 2) : ri(3, 25) }), risk: { score: Math.min(99, fl.length * 28 + ri(2, 18)), flags: fl.map(f => ({ key: f, label: FLAGS[f] })) } });
  }

  /* ───── Transações de mimos ───── */
  const items = allItems();
  const mimoTx = [];
  for (let i = 0; i < 120; i++) {
    const it = pick(items.filter(x => x.category_key !== 'vip' || rnd() < 0.05)); const tier = pick(it.tiers.concat(it.tiers[1]));
    const s = pick(users), r = rnd() < 0.08 ? null : pick(users);
    const st = pick(['delivered', 'delivered', 'thanked', 'thanked', 'thanked', 'pending_payment', 'refunded']);
    const custom = rnd() < 0.09;
    mimoTx.push({ id: 52000 + i, created_at: iso(now - ri(0, 30) * day - ri(0, 86000) * 1000), item: custom ? { name: 'Mimo personalizado', icon: '✍️' } : { name: it.name, icon: it.icon }, tier: custom ? null : tier.key, label: custom ? pick(['Pizza de sexta', 'Ingresso do show', 'Café da manhã', 'Corrida até a praia']) : tier.label, amount_cents: custom ? ri(10, 200) * 100 : tier.price_cents, method: pick(['wallet', 'pix', 'pix', 'card']), status: st, sender: lite(s), receiver: r ? lite(r) : null, receiver_phone: r ? null : '(71) 9••••-' + ri(1000, 9999), city: s.city });
  }
  mimoTx.sort((a, b) => b.created_at.localeCompare(a.created_at));

  /* ───── Stories ───── */
  const stories = users.slice(5, 29).map((u, i) => ({ id: 3300 + i, user: lite(u), created_at: iso(now - ri(0, 23) * 3600e3), expires_at: iso(now + ri(1, 23) * 3600e3), views: ri(12, 940), reports_count: i < 5 ? ri(1, 6) : (rnd() < 0.1 ? 1 : 0), media_url: null, kind: pick(['photo', 'photo', 'video']), hue: ri(0, 360), caption: pick(['Pôr do sol no Porto da Barra 🌅', 'Quem vem pro Rio Vermelho hoje?', 'Treino feito', 'Café novo na Pituba', '', 'Show hoje!', 'Domingo de praia']) }));

  /* ───── Prompts ───── */
  const prompts = [
    ['Meu lugar favorito na cidade é…', 'Cidade', false], ['O rolê perfeito pra mim é…', 'Rolê', false], ['Pode me chamar se…', 'Conexão', false], ['Meu restaurante preferido aqui perto…', 'Cidade', false],
    ['Uma coisa que eu nunca recuso…', 'Personalidade', false], ['Meu segredo mais inofensivo…', 'Personalidade', true], ['Domingo ideal…', 'Rolê', false], ['Estou procurando alguém que…', 'Conexão', false],
    ['Minha playlist agora tem…', 'Gostos', false], ['Uma coisa que me conquista na hora…', 'Conexão', true], ['O que me faz rir sempre…', 'Personalidade', false], ['Se eu te chamar pra sair, vai ser pra…', 'Rolê', true]
  ].map(([text, category, gold], i) => ({ id: 60 + i, key: 'p' + (60 + i), text, category, gold_only: gold, active: i !== 11 || true, answers_count: ri(120, 4800), reply_rate: ri(8, 31) }));

  const broadcasts = [
    { id: 11, title: 'Sextou no Rio Vermelho 🍻', body: 'Tem gente perto de você agora. Abre o mapa.', segment: { city: 'Salvador' }, status: 'sent', sent_at: iso(now - 2 * day), reach: 4210, opens: 1398 },
    { id: 10, title: 'Mimo de boas-vindas', body: 'Mande uma água de coco para a conexão de hoje.', segment: { plan: 'Free' }, status: 'sent', sent_at: iso(now - 6 * day), reach: 9120, opens: 2350 },
    { id: 12, title: 'Carnaval chegando 🎉', body: 'Ative o modo oculto do Gold e curta sem ser visto.', segment: { state: 'BA' }, status: 'scheduled', scheduled_at: iso(now + 3 * day), reach: 7100, opens: 0 }
  ];
  const team = [
    { id: 1, name: 'Samuel Santiago', email: 'samuel@geomatch.app', role: 'owner', role_label: 'Dono', last_seen_at: iso(now - 120e3), mfa: true },
    { id: 2, name: 'Equipe de atendimento', email: 'atendimento@geomatch.app', role: 'support', role_label: 'Atendimento', last_seen_at: iso(now - 3 * 3600e3), mfa: true },
    { id: 3, name: 'Financeiro', email: 'financeiro@geomatch.app', role: 'finance', role_label: 'Financeiro', last_seen_at: iso(now - 2 * day), mfa: false }
  ];
  const appSettings = { map_radius_m: 300, free_likes_per_day: 30, free_messages_per_day: 20, max_photos: 6, stories_enabled: true, stories_hours: 24, mimos_enabled: true, wallet_enabled: true, city_search_enabled: true, voice_messages_enabled: true, maintenance_mode: false, min_ios_version: '2.4.0', min_android_version: '2.4.0', support_whatsapp: '', kyc_ai_auto_approve_threshold: 0.9 };
  const logs = [];
  const ACTS = ['plan_change', 'ban_user', 'unban_user', 'verify_user', 'reject_photo', 'resolve_report', 'payout_approved', 'payout_rejected', 'mimo_item_updated', 'mimo_settings_updated', 'broadcast_sent', 'story_removed'];
  for (let i = 0; i < 40; i++) { const a = pick(ACTS); const u = pick(users); logs.push({ id: 1500 + i, created_at: iso(now - i * ri(2, 9) * 3600e3), admin_name: pick(team).name, admin_email: 'samuel@geomatch.app', action: a, target_type: a.startsWith('payout') ? 'Payout' : a.startsWith('mimo') ? 'MimoItem' : a === 'broadcast_sent' ? 'Broadcast' : a === 'resolve_report' ? 'Report' : a === 'story_removed' ? 'Story' : 'User', target_id: a.startsWith('mimo') ? ri(1, 48) : u.id, details: a === 'plan_change' ? { from_plan: 'Free', to_plan: pick(['Plus', 'Gold']) } : a === 'mimo_item_updated' ? { campo: 'preço Especial', de: 'R$ 12,90', para: 'R$ 13,90' } : a.startsWith('payout') ? { valor: 'R$ ' + ri(20, 400) + ',00' } : {} }); }

  /* ───── Agregados ───── */
  const groupCount = (arr, k) => arr.reduce((o, x) => (o[x[k]] = (o[x[k]] || 0) + 1, o), {});
  const scale = 71.4; // amostra → base total
  const totalUsers = 12846;

  function cityRows() {
    return CITIES.map(c => {
      const base = Math.round(totalUsers * c.w / 100);
      const act = Math.round(base * (0.28 + rnd() * 0.2));
      const area = { Salvador: 693, 'Lauro de Freitas': 58, 'São Paulo': 1521, 'Rio de Janeiro': 1200, Recife: 218, Fortaleza: 313, 'Feira de Santana': 1337, Aracaju: 182, 'Porto Seguro': 2408, 'Belo Horizonte': 331, 'Brasília': 5802 }[c.city] || 500;
      const density = act / area;
      return { city: c.city, state: c.state, lat: c.lat, lng: c.lng, users: base, active_7d: act, online_now: Math.round(act * (0.08 + rnd() * 0.06)), new_7d: Math.round(base * 0.06), density_per_km2: +density.toFixed(2), match_rate: +(14 + rnd() * 18).toFixed(1), verified_pct: +(48 + rnd() * 30).toFixed(1), female_pct: +(38 + rnd() * 14).toFixed(1), paying_pct: +(4 + rnd() * 8).toFixed(1), mimo_gmv_30d_cents: Math.round(base * ri(80, 260) * 10), avg_people_within_radius: +(density * 0.283 * (c.city === "Salvador" || c.city === "Lauro de Freitas" ? 24 : 14)).toFixed(1) };
    }).sort((a, b) => b.users - a.users);
  }
  const CITY_ROWS = cityRows();

  function mimoAnalytics(days) {
    const s = last(days); const cnt = sum(s, 'mimos'), gmv = sum(s, 'gmv_cents'); const prev = series.slice(-days * 2, -days);
    const byCat = mimoCatalog.categories.map(c => ({ key: c.key, name: c.name, icon: c.icon, count: c.items.reduce((a, i) => a + i.stats.sent_30d, 0), gmv_cents: c.items.reduce((a, i) => a + i.stats.gmv_30d_cents, 0) }));
    const totCat = byCat.reduce((a, c) => a + c.count, 0);
    byCat.forEach(c => { c.count = Math.round(c.count / totCat * cnt); });
    const top = allItems().sort((a, b) => b.stats.sent_30d - a.stats.sent_30d).slice(0, 10).map(i => ({ id: i.id, name: i.name, icon: i.icon, category: i.category_name, count: Math.round(i.stats.sent_30d * days / 30), gmv_cents: Math.round(i.stats.gmv_30d_cents * days / 30) }));
    const hours = Array.from({ length: 24 }, (_, h) => Math.round((h < 7 ? 0.15 : h < 11 ? 0.35 : h < 17 ? 0.6 : h < 23 ? 1 : 0.55) * ri(60, 110)));
    return {
      period_days: days,
      kpis: { gmv_cents: gmv, gmv_prev_cents: sum(prev, 'gmv_cents'), count: cnt, count_prev: sum(prev, 'mimos'), avg_ticket_cents: Math.round(gmv / cnt), platform_revenue_cents: Math.round(gmv * 0.0701), senders: Math.round(cnt * 0.42), receivers: Math.round(cnt * 0.51), thanks_rate: 63.4, custom_share: 8.7, phone_gifts: Math.round(cnt * 0.07), phone_gift_signup_rate: 41.2, repeat_senders_pct: 37.5, refund_rate: 1.3 },
      daily: s.map(r => ({ date: r.date, count: r.mimos, gmv_cents: r.gmv_cents })),
      by_category: byCat.sort((a, b) => b.gmv_cents - a.gmv_cents), top_items: top,
      by_tier: { simples: 41, especial: 44, premium: 15 },
      by_method: { wallet: 38, pix: 47, card: 15 },
      by_hour: hours,
      flows: [{ from: 'male', to: 'female', pct: 61 }, { from: 'female', to: 'male', pct: 22 }, { from: 'female', to: 'female', pct: 9 }, { from: 'male', to: 'male', pct: 8 }],
      by_city: CITY_ROWS.slice(0, 6).map(c => ({ city: c.city, state: c.state, gmv_cents: c.mimo_gmv_30d_cents, top_category: pick(['Bebidas', 'Comidas', 'Mimos rápidos']) }))
    };
  }

  /* ───── Rotas ───── */
  const ok = data => ({ ok: true, status: 200, data });
  const page = (arr, p, per = 20) => { p = Math.max(1, +p || 1); const tp = Math.max(1, Math.ceil(arr.length / per)); return { slice: arr.slice((p - 1) * per, p * per), pagination: { current_page: p, total_pages: tp, total_count: arr.length } }; };
  const routes = [
    ['GET', /\/admin\/stats$/, () => { const t = last(1)[0]; return ok({ users: { total: totalUsers, active_now: 1132, new_today: t.signups, banned: 312, dau: Math.round(t.dau * 0.6), mau: 7480, verified: 7911 }, engagement: { total_matches: 48920, messages_today: t.messages, matches_7d: sum(last(7), 'matches'), real_connections_7d: 1846, real_connections_prev_7d: 1611 }, moderation: { pending_reports: reports.filter(r => !r.resolved).length, pending_kyc: kyc.pending.length, reported_stories: stories.filter(s => s.reports_count > 0).length }, revenue: { subscriptions_count: 875, mrr_brl: (642 * 1999 + 233 * 4799) / 100 }, wallet: { pending_payouts: payouts.filter(p => p.status === 'pending').length } }); }],
    ['GET', /\/admin\/activity/, () => ok({ events: Array.from({ length: 24 }, (_, i) => { const u = pick(users), v = pick(users); const k = pick(['signup', 'match', 'mimo', 'mimo', 'subscription', 'verified', 'report', 'payout']); const it = pick(items); return { kind: k, at: iso(now - i * ri(20, 200) * 1000), text: k === 'signup' ? `${u.name.split(' ')[0]} entrou em ${u.city}` : k === 'match' ? `${u.name.split(' ')[0]} e ${v.name.split(' ')[0]} se conectaram em ${u.city}` : k === 'mimo' ? `${u.name.split(' ')[0]} mandou ${it.icon} ${it.name} (${it.tiers[1].label}) para ${v.name.split(' ')[0]}` : k === 'subscription' ? `${u.name.split(' ')[0]} assinou o ${pick(['Plus', 'Gold'])}` : k === 'verified' ? `${u.name.split(' ')[0]} foi verificado(a)` : k === 'report' ? `Nova denúncia: ${pick(['assédio', 'perfil falso', 'golpe'])}` : `Saque solicitado: R$ ${ri(20, 300)},00` }; }) })],
    ['GET', /\/admin\/live_map/, () => ok({ users: users.filter(u => !u.banned).map(u => ({ id: u.id, lat: u.lat, lng: u.lng, is_online: u.is_online, last_seen_at: u.last_seen_at, gender: u.gender, city: u.city })) })],
    ['GET', /\/admin\/heatmap/, () => ok({ clusters: users.map(u => ({ lat: +u.lat.toFixed(2), lng: +u.lng.toFixed(2), intensity: rnd() })) })],
    ['GET', /\/admin\/analytics/, (m, b, q) => { const from = q.get('from'), to = q.get('to'); const s = series.filter(r => (!from || r.date >= from) && (!to || r.date <= to)); return ok({ retention: { d1: { rate: 46.2, base: 1840 }, d7: { rate: 28.9, base: 6120 }, d30: { rate: 17.4, base: 9800 } }, engagement: { matches: sum(s, 'matches'), messages: sum(s, 'messages'), avg_messages_per_match: 14.6 }, growth: { total_period: sum(s, 'signups'), daily: s.map(r => ({ date: r.date, count: r.signups })) }, demographics: { by_plan: { Free: totalUsers - 875, Plus: 642, Gold: 233 } }, bot_alerts: users.slice(60, 62).map(u => ({ user_id: u.id, name: u.name, email: u.email, like_count_1h: ri(520, 1400) })) }); }],
    ['GET', /\/admin\/funnel/, () => ok({ steps: [{ key: 'signup', label: 'Criou conta', count: 4120 }, { key: 'photo', label: 'Subiu foto', count: 3580 }, { key: 'location', label: 'Liberou localização', count: 3290 }, { key: 'kyc', label: 'Verificou identidade', count: 2140 }, { key: 'like', label: 'Deu o 1º like', count: 2890 }, { key: 'match', label: 'Teve a 1ª conexão', count: 1960 }, { key: 'message', label: 'Trocou mensagem', count: 1610 }, { key: 'monetized', label: 'Assinou ou mandou mimo', count: 402 }] })],
    ['GET', /\/admin\/users\/(\d+)$/, m => { const u = uById(m[1]); if (!u) return { ok: false, status: 404, data: {} }; return ok(Object.assign({}, u, { matches_count: ri(3, 120), messages_count: ri(20, 4000), likes_given: ri(30, 2000), likes_received: ri(30, 2600), reports_made: ri(0, 2), blocks_received: ri(0, 3), mimos: { sent_cents: u.mimos_sent * 2900, received_cents: u.mimos_received * 3400 }, devices: [{ platform: pick(['iOS', 'Android']), app_version: '2.' + ri(2, 4) + '.' + ri(0, 3), last_ip_city: u.city }], timeline: [{ at: u.created_at, text: 'Criou a conta' }, { at: iso(Date.parse(u.created_at) + 3600e3), text: 'Enviou documentos de verificação' }, { at: u.last_seen_at, text: 'Último acesso' }] })); }],
    ['GET', /\/admin\/users/, (m, b, q) => { let arr = users.slice(); const s = (q.get('q') || '').toLowerCase(); if (s) arr = arr.filter(u => (u.name + u.email).toLowerCase().includes(s)); if (q.get('banned')) arr = arr.filter(u => u.banned); ['state', 'gender', 'education_level'].forEach(k => { if (q.get(k)) arr = arr.filter(u => u[k] === q.get(k)); }); if (q.get('city')) arr = arr.filter(u => u.city.toLowerCase().includes(q.get('city').toLowerCase())); if (q.get('plan_id')) { const p = PLANS.find(x => x.id == q.get('plan_id')); if (p) arr = arr.filter(u => u.plan === p.name); } if (q.get('verified')) arr = arr.filter(u => String(u.verified) === q.get('verified')); const pg = page(arr, q.get('page')); return ok({ users: pg.slice, pagination: pg.pagination }); }],
    ['PATCH', /\/admin\/users\/(\d+)\/ban/, m => { const u = uById(m[1]); u.banned = !u.banned; return ok({ banned: u.banned }); }],
    ['PATCH', /\/admin\/users\/(\d+)\/update_subscription/, (m, b) => { const u = uById(m[1]); const p = PLANS.find(x => x.id == b.plan_id); u.plan = p.name; u.plan_is_admin_grant = p.price_cents > 0; return ok({ plan_name: p.name, plan_is_admin_grant: u.plan_is_admin_grant }); }],
    ['GET', /\/admin\/moderation$/, () => ok({ pending: kyc.pending, verified: kyc.verified, rejected: kyc.rejected, pagination: { total_count: kyc.pending.length } })],
    ['PATCH', /\/admin\/moderation\/(\d+)\/(verify_user|reject_photo|ban_user|undo_rejection)/, m => { ['pending', 'verified', 'rejected'].forEach(k => { kyc[k] = kyc[k].filter(u => u.id != m[1]); }); return ok({ ok: true }); }],
    ['POST', /\/admin\/moderation\/(\d+)\/reanalyze/, () => ok({ ok: true })],
    ['GET', /\/admin\/reports/, (m, b, q) => { let arr = reports.slice(); if (q.get('status') === 'pending') arr = arr.filter(r => !r.resolved); if (q.get('status') === 'resolved') arr = arr.filter(r => r.resolved); if (q.get('category')) arr = arr.filter(r => r.category === q.get('category')); const pg = page(arr, q.get('page')); return ok({ stats: { pending: reports.filter(r => !r.resolved).length, resolved: reports.filter(r => r.resolved).length, banned: 312, median_response_hours: 5.4 }, by_category: groupCount(reports, 'category'), reports: pg.slice, pagination: pg.pagination }); }],
    ['PATCH', /\/admin\/reports\/(\d+)\/resolve/, m => { const r = reports.find(x => x.id == m[1]); r.resolved = !r.resolved; return ok({ resolved: r.resolved }); }],
    ['GET', /\/admin\/performance/, () => ok({ database: { status: 'ok', latency_ms: 4.8, pool: { size: 10, busy: 2 }, cache_adapter: 'solid_cache' }, revenue: { total_brl: 186420.5, mrr_brl: (642 * 1999 + 233 * 4799) / 100, paid_payments: 4211, premium_users: 875, conversion_rate: 6.8 }, jobs: { queued: 3, failed_24h: 1, latency_s: 1.2 }, app: { uptime_pct: 99.94, p95_ms: 286, errors_24h: 14, version: 'web 2026.12.03' } })],
    ['GET', /\/admin\/engagement/, (m, b, q) => { const d = +(q.get('days') || 30); const s = last(d); return ok({ kpis: { active_users: Math.round(7480 * Math.min(1, d / 30)), match_rate: 18.6, total_messages: sum(s, 'messages'), total_likes: sum(s, 'matches') * 6 }, by_gender: [{ gender: 'male', active_users: 3940, share_pct: 52.7, messages_sent: Math.round(sum(s, 'messages') * 0.55), likes_given: sum(s, 'matches') * 4 }, { gender: 'female', active_users: 3320, share_pct: 44.4, messages_sent: Math.round(sum(s, 'messages') * 0.42), likes_given: sum(s, 'matches') * 2 }, { gender: 'non_binary', active_users: 220, share_pct: 2.9, messages_sent: Math.round(sum(s, 'messages') * 0.03), likes_given: sum(s, 'matches') * 0.2 | 0 }], swipe_stats: [{ gender: 'male', likes_given: 82000, likes_received: 41000, matches: 11800, match_rate: 14.4 }, { gender: 'female', likes_given: 39000, likes_received: 88000, matches: 11800, match_rate: 30.3 }], response_time: [{ gender: 'male', avg_minutes: 18.2, avg_formatted: '18 min', response_count: 22100 }, { gender: 'female', avg_minutes: 41.5, avg_formatted: '41 min', response_count: 17800 }], by_shift: [{ shift: 'Manhã', messages: 31000, active_users: 2100 }, { shift: 'Tarde', messages: 52000, active_users: 3300 }, { shift: 'Noite', messages: 98000, active_users: 5200 }, { shift: 'Madrugada', messages: 21000, active_users: 900 }], top_rankings: { top_engaged: users.slice(10, 20).map((u, i) => ({ id: u.id, username: u.name, gender: u.gender, plan: u.plan, score: 980 - i * 61 })), top_liked: users.slice(20, 30).map((u, i) => ({ id: u.id, username: u.name, gender: u.gender, plan: u.plan, score: 610 - i * 37 })), top_liking: users.slice(30, 40).map((u, i) => ({ id: u.id, username: u.name, gender: u.gender, plan: u.plan, score: 1220 - i * 80 })), top_responders: users.slice(40, 50).map((u, i) => ({ id: u.id, username: u.name, gender: u.gender, plan: u.plan, avg_minutes: 0.8 + i * 0.4 })) } }); }],
    ['GET', /\/admin\/feature_adoption/, () => ok({ features: [{ key: 'voice', label: 'Mensagens de voz', pct: 34 }, { key: 'photo', label: 'Fotos no chat', pct: 41 }, { key: 'reactions', label: 'Reações em mensagens', pct: 52 }, { key: 'stories', label: 'Publicou story', pct: 19 }, { key: 'prompts', label: 'Respondeu prompts do perfil', pct: 63 }, { key: 'prompt_reply', label: 'Respondeu prompt de alguém', pct: 22 }, { key: 'mimos', label: 'Mandou mimo', pct: 9 }, { key: 'safety', label: 'Abriu a Central de Segurança', pct: 14 }, { key: 'city_search', label: 'Explorou outra cidade', pct: 11 }, { key: '3d_map', label: 'Usou o mapa 3D', pct: 47 }] })],
    ['GET', /\/admin\/insights/, () => ok({ by_education: groupCount(users, 'education_level'), by_interest: { Praia: 4210, Música: 3980, Academia: 3120, Barzinho: 2890, Viagens: 2640, Futebol: 2210, Cinema: 1930, Gastronomia: 1880, Dança: 1240, Games: 980 }, by_age_range: { '18–24': 3410, '25–34': 5980, '35–44': 2610, '45+': 846 }, top_cities: Object.fromEntries(CITY_ROWS.map(c => [c.city, c.users])), top_occupations: { Estudante: 1820, Empreendedor: 1240, Advogado: 610, Enfermeira: 580, Desenvolvedor: 540, Professor: 520, Vendedor: 480, Designer: 360, Médico: 310, Arquiteto: 260 } })],
    ['GET', /\/admin\/plans$/, () => ok({ plans: PLANS, meta: { active: PLANS.filter(p => p.active).length, inactive: PLANS.filter(p => !p.active).length } })],
    ['POST', /\/admin\/plans$/, (m, b) => { const p = Object.assign({ id: PLANS.length + 1, active_subscriptions: 0 }, b.plan); PLANS.push(p); return ok({ plan: p }); }],
    ['PATCH', /\/admin\/plans\/(\d+)/, (m, b) => { const p = PLANS.find(x => x.id == m[1]); Object.assign(p, b.plan); return ok({ plan: p }); }],
    ['DELETE', /\/admin\/plans\/(\d+)/, m => { PLANS.find(x => x.id == m[1]).active = false; return ok({}); }],
    ['GET', /\/admin\/logs/, (m, b, q) => { let arr = logs.slice(); if (q.get('log_action')) arr = arr.filter(l => l.action === q.get('log_action')); if (q.get('user_id')) arr = arr.filter(l => String(l.target_id) === q.get('user_id')); const pg = page(arr, q.get('page')); return ok({ logs: pg.slice, pagination: pg.pagination }); }],
    /* novos */
    ['GET', /\/admin\/revenue/, () => { const months = []; for (let i = 11; i >= 0; i--) { const d = new Date(); d.setMonth(d.getMonth() - i); const g = 1 + (11 - i) * 0.22; months.push({ month: d.toLocaleDateString('pt-BR', { month: 'short' }).replace('.', ''), subscriptions_cents: Math.round(1450000 * g * (0.9 + rnd() * 0.2)), mimo_fees_cents: Math.round(420000 * g * g * (0.9 + rnd() * 0.2)), avulso_cents: Math.round(90000 * g * (0.8 + rnd() * 0.4)) }); } return ok({ mrr_cents: 642 * 1999 + 233 * 4799, mrr_prev_cents: 612 * 1999 + 211 * 4799, arr_cents: (642 * 1999 + 233 * 4799) * 12, paying_users: 875, arppu_cents: Math.round((642 * 1999 + 233 * 4799) / 875), conversion_pct: 6.8, churn_pct: 7.9, ltv_cents: Math.round((642 * 1999 + 233 * 4799) / 875 / 0.079), revenue_30d_cents: 2734100, revenue_prev_30d_cents: 2381900, by_source_30d: { subscriptions_cents: 2130000, mimo_fees_cents: 498000, avulso_cents: 106100 }, by_plan: [{ name: 'Plus', subscribers: 642, mrr_cents: 642 * 1999, churn_pct: 8.6 }, { name: 'Gold', subscribers: 233, mrr_cents: 233 * 4799, churn_pct: 5.9 }], months, upgrade_triggers: [{ key: 'likes_upsell', label: 'Ver quem te deu oi', pct: 41 }, { key: 'invisible', label: 'Modo oculto', pct: 19 }, { key: 'city', label: 'Explorar cidades', pct: 16 }, { key: 'prompt_gold', label: 'Prompt Gold', pct: 9 }, { key: 'rewind', label: 'Voltar perfil', pct: 8 }, { key: 'limit', label: 'Limite de mensagens', pct: 7 }] }); }],
    ['GET', /\/admin\/cities/, () => ok({ cities: CITY_ROWS })],
    ['GET', /\/admin\/mimos\/catalog/, () => ok(mimoCatalog)],
    ['GET', /\/admin\/mimos\/analytics/, (m, b, q) => ok(mimoAnalytics(+(q.get('days') || 30)))],
    ['GET', /\/admin\/mimos\/transactions/, (m, b, q) => { let arr = mimoTx.slice(); if (q.get('status')) arr = arr.filter(t => t.status === q.get('status')); const s = (q.get('q') || '').toLowerCase(); if (s) arr = arr.filter(t => (t.sender.name + (t.receiver ? t.receiver.name : '') + t.item.name).toLowerCase().includes(s)); const pg = page(arr, q.get('page')); return ok({ transactions: pg.slice, pagination: pg.pagination }); }],
    ['POST', /\/admin\/mimos\/transactions\/(\d+)\/refund/, m => { const t = mimoTx.find(x => x.id == m[1]); t.status = 'refunded'; return ok({ transaction: t }); }],
    ['POST', /\/admin\/mimos\/items$/, (m, b) => { const c = mimoCatalog.categories.find(x => x.id == b.item.category_id) || mimoCatalog.categories[0]; const it = Object.assign({ id: itemId++, position: c.items.length + 1, stats: { sent_30d: 0, gmv_30d_cents: 0 } }, b.item); c.items.push(it); return ok({ item: it }); }],
    ['PATCH', /\/admin\/mimos\/items\/(\d+)/, (m, b) => { let found; mimoCatalog.categories.forEach(c => { const i = c.items.findIndex(x => x.id == m[1]); if (i > -1) { found = Object.assign(c.items[i], b.item); if (b.item.category_id && b.item.category_id != c.id) { c.items.splice(i, 1); mimoCatalog.categories.find(x => x.id == b.item.category_id).items.push(found); } } }); return ok({ item: found }); }],
    ['DELETE', /\/admin\/mimos\/items\/(\d+)/, m => { mimoCatalog.categories.forEach(c => { c.items = c.items.filter(x => x.id != m[1]); }); return ok({}); }],
    ['POST', /\/admin\/mimos\/categories$/, (m, b) => { const c = Object.assign({ id: mimoCatalog.categories.length + 1, position: mimoCatalog.categories.length + 1, active: true, items: [] }, b.category); mimoCatalog.categories.push(c); return ok({ category: c }); }],
    ['PATCH', /\/admin\/mimos\/categories\/(\d+)/, (m, b) => { const c = mimoCatalog.categories.find(x => x.id == m[1]); Object.assign(c, b.category); return ok({ category: c }); }],
    ['PATCH', /\/admin\/mimos\/reorder/, (m, b) => { (b.categories || []).forEach((cid, i) => { const c = mimoCatalog.categories.find(x => x.id == cid); if (c) c.position = i + 1; }); mimoCatalog.categories.sort((a, z) => a.position - z.position); return ok({}); }],
    ['PATCH', /\/admin\/mimos\/settings/, (m, b) => { Object.assign(mimoCatalog.settings, b.settings); return ok({ settings: mimoCatalog.settings }); }],
    ['POST', /\/admin\/mimos\/bulk_price/, (m, b) => { mimoCatalog.categories.filter(c => !b.category_id || c.id == b.category_id).forEach(c => c.items.forEach(i => i.tiers.forEach(t => { let v = Math.round(t.price_cents * (1 + b.percent / 100)); if (b.round_90) v = Math.max(90, Math.round(v / 100) * 100 - 10); t.price_cents = v; }))); return ok(mimoCatalog); }],
    ['GET', /\/admin\/wallet\/summary/, () => ok({ custody_cents: users.reduce((a, u) => a + u.wallet_cents, 0) * 3, pending_payouts_cents: payouts.filter(p => p.status === 'pending').reduce((a, p) => a + p.amount_cents, 0), pending_payouts_count: payouts.filter(p => p.status === 'pending').length, deposits_30d_cents: sum(last(30), 'deposits_cents'), withdrawals_30d_cents: sum(last(30), 'withdrawals_cents'), avg_payout_hours: 6.2, reconciliation: { last_run_at: iso(now - 14 * 60e3), status: 'ok', divergences: 0, pending_deposits: 3 }, daily: last(30).map(r => ({ date: r.date, deposits_cents: r.deposits_cents, withdrawals_cents: r.withdrawals_cents })) })],
    ['GET', /\/admin\/payouts/, (m, b, q) => { let arr = payouts.slice(); if (q.get('status')) arr = arr.filter(p => p.status === q.get('status')); arr.sort((a, z) => z.created_at.localeCompare(a.created_at)); const pg = page(arr, q.get('page')); return ok({ payouts: pg.slice, pagination: pg.pagination }); }],
    ['PATCH', /\/admin\/payouts\/(\d+)\/(approve|reject)/, (m, b) => { const p = payouts.find(x => x.id == m[1]); p.status = m[2] === 'approve' ? 'paid' : 'rejected'; p.processed_at = iso(Date.now()); if (b && b.reason) p.reject_reason = b.reason; return ok({ payout: p }); }],
    ['GET', /\/admin\/wallet\/ledger/, () => ok({ entries: Array.from({ length: 30 }, (_, i) => { const u = pick(users); const t = pick(['deposit', 'withdrawal', 'mimo_sent', 'mimo_received', 'fee']); const v = ri(500, 30000); return { id: 88000 + i, created_at: iso(now - i * ri(1, 6) * 3600e3), type: t, user: lite(u), amount_cents: t === 'withdrawal' || t === 'mimo_sent' ? -v : t === 'fee' ? Math.round(v * 0.0701) : v, balance_after_cents: ri(0, 60000), reference: t === 'deposit' ? 'MP-' + ri(1e8, 9e8) : t.startsWith('mimo') ? 'MIMO-' + ri(52000, 52120) : t === 'withdrawal' ? 'PIX-' + ri(7000, 7026) : '—' }; }) })],
    ['GET', /\/admin\/stories/, (m, b, q) => { let arr = stories.slice(); if (q.get('status') === 'reported') arr = arr.filter(s => s.reports_count > 0); arr.sort((a, z) => z.reports_count - a.reports_count); return ok({ stories: arr, stats: { active: stories.length, reported: stories.filter(s => s.reports_count > 0).length, posted_24h: stories.length + 18, avg_views: 212 } }); }],
    ['DELETE', /\/admin\/stories\/(\d+)/, m => { const i = stories.findIndex(s => s.id == m[1]); if (i > -1) stories.splice(i, 1); return ok({}); }],
    ['GET', /\/admin\/safety/, () => ok({ kpis: { location_shares_30d: 1284, panic_alerts_30d: 37, blocks_30d: 2140, unmatches_30d: 3920, reports_per_1k: 4.1, median_report_response_hours: 5.4, banned_30d: 58, kyc_verified_pct: 61.6 }, daily: last(30).map(r => ({ date: r.date, shares: ri(25, 60), panic: ri(0, 3), blocks: ri(50, 95) })), panic_by_hour: Array.from({ length: 24 }, (_, h) => h >= 22 || h < 3 ? ri(3, 8) : ri(0, 2)), recent_panic: users.slice(70, 75).map((u, i) => ({ id: 400 + i, user: lite(u), at: iso(now - i * ri(10, 60) * 3600e3), city: u.city, had_location: rnd() < 0.8, followed_up: i > 1 })) })],
    ['GET', /\/admin\/prompts/, () => ok({ prompts })],
    ['POST', /\/admin\/prompts$/, (m, b) => { const p = Object.assign({ id: 60 + prompts.length, key: 'p' + (60 + prompts.length), answers_count: 0, reply_rate: 0 }, b.prompt); prompts.push(p); return ok({ prompt: p }); }],
    ['PATCH', /\/admin\/prompts\/(\d+)/, (m, b) => { const p = prompts.find(x => x.id == m[1]); Object.assign(p, b.prompt); return ok({ prompt: p }); }],
    ['GET', /\/admin\/broadcasts\/estimate/, (m, b, q) => { let n = totalUsers; if (q.get('city')) n *= 0.34; if (q.get('state')) n *= 0.5; if (q.get('plan')) n *= q.get('plan') === 'Free' ? 0.93 : 0.05; if (q.get('gender')) n *= 0.5; if (q.get('inactive_days')) n *= 0.3; return ok({ reach: Math.round(n * 0.82) }); }],
    ['GET', /\/admin\/broadcasts/, () => ok({ broadcasts })],
    ['POST', /\/admin\/broadcasts$/, (m, b) => { const x = Object.assign({ id: broadcasts.length + 20, status: b.broadcast.scheduled_at ? 'scheduled' : 'sent', sent_at: b.broadcast.scheduled_at ? null : iso(Date.now()), opens: 0, reach: b.broadcast.reach || 0 }, b.broadcast); broadcasts.unshift(x); return ok({ broadcast: x }); }],
    ['GET', /\/admin\/market_report/, (m, b, q) => { const c = CITY_ROWS.find(x => x.city === q.get('city')) || CITY_ROWS[0]; const an = mimoAnalytics(30); return ok({ city: c.city, state: c.state, period_days: +(q.get('days') || 30), audience: { total: c.users, active_30d: Math.round(c.active_7d * 1.6), female_pct: c.female_pct, verified_pct: c.verified_pct }, age: { '18–24': 27, '25–34': 46, '35–44': 20, '45+': 7 }, peak_hours: [{ label: 'Sex · 20h–23h', idx: 100 }, { label: 'Sáb · 16h–22h', idx: 94 }, { label: 'Dom · 15h–19h', idx: 71 }, { label: 'Qui · 19h–22h', idx: 58 }], interests: [['Praia', 44], ['Música ao vivo', 39], ['Barzinho', 33], ['Academia', 29], ['Gastronomia', 24], ['Viagens', 21]], mimo_demand: an.by_category.slice(0, 6).map(x => ({ name: x.name, icon: x.icon, share: Math.round(x.count / an.kpis.count * 100) })), top_mimos: an.top_items.slice(0, 5).map(x => ({ name: x.name, icon: x.icon })), min_group_size: 50 }); }],
    // Editar site (etapa 5): um pedaço dos textos de verdade, para a demonstração
    ['GET', /\/admin\/site\/history/, () => ok({ versions: [
      { id: 3, status: 'published', note: 'Pergunta nova sobre o Gold', published_at: iso(now - 2 * day), published_by: { name: 'Samuel' }, changes: ['perguntas.items', 'hero.sub'], changes_total: 2 },
      { id: 2, status: 'archived', note: 'Foto nova do mapa', published_at: iso(now - 9 * day), published_by: { name: 'Samuel' }, changes: ['conheca_app.rows.0.image', 'conheca_app.rows.0.title'], changes_total: 2 },
      { id: 1, status: 'archived', note: null, published_at: iso(now - 20 * day), published_by: { name: 'Felipe' }, changes: [], changes_total: 0 }] })],
    ['GET', /\/admin\/site$/, () => { const D = siteDemo(); return ok({ available: true, defaults: D, content: JSON.parse(JSON.stringify(D)), limits: { 'hero.badge': 40, 'hero.sub': 200, 'hero.support': 220, 'hero.proof': 40, 'hero.marquee': 30, 'como_funciona.kicker': 40, 'como_funciona.title': 90, 'como_funciona.text': 360, 'perguntas.items.question': 140, 'perguntas.items.answer': 700, 'depoimentos.items.quote': 420, 'depoimentos.items.name': 40, 'depoimentos.items.place': 40, 'depoimentos.items.badge': 40, 'banner.text': 140, 'banner.link_label': 30, 'banner.link_url': 300, 'video.kicker': 40, 'video.title': 90, 'video.text': 300 },
      default_images: { 'conheca_app.rows.0.image': PHONE_SVG }, sections: Object.entries(SITE_SECTIONS).map(([key, label]) => ({ key, label })), placeholders: [{ key: 'mensagens_gratis', label: 'mensagens grátis por dia', value: '3 mensagens' }],
      draft: null, published: { id: 3, status: 'published', note: 'Pergunta nova sobre o Gold', published_at: iso(now - 2 * day), published_by: { name: 'Samuel' } }, assets: [], rules: { image_max_mb: 10, video_max_mb: 50, screen: { width: 780, height: 1688 }, min_width: 600 } }); }],
    ['PUT', /\/admin\/site\/draft/, (m, b) => ok({ draft: { id: 4, status: 'draft', updated_at: iso(now), updated_by: { name: 'Você' } }, content: b.content })],
    ['DELETE', /\/admin\/site\/draft/, () => ok({ ok: true, content: siteDemo() })],
    ['POST', /\/admin\/site\/preview/, () => ok({ url: null })],
    ['POST', /\/admin\/site\/(publish|restore)/, () => ok({ published: { id: 5, status: 'published', published_at: iso(now) } })],
    ['POST', /\/admin\/site\/assets/, () => ok({ asset: { id: 99, kind: 'image', url: PHONE_SVG, small: false, name: 'foto.webp' } })],
    ['GET', /\/admin\/visits\/today/, () => ok({ visits: 412, visitors: 356, signups: 23, online_now: 17, enabled: true })],
    ['GET', /\/admin\/visits\/links/, () => ok({ kinds: { outdoor: 'Outdoor ou cartaz', instagram: 'Instagram', anuncio: 'Anúncio pago', evento: 'Evento ou parceiro', whatsapp: 'WhatsApp', outro: 'Outro' }, links: [['Outdoor Salvador', 'outdoor', 'Outdoor ou cartaz', 30, 2], ['Bio do Instagram', 'instagram', 'Instagram', 900, 61], ['Festa Bar do Porto', 'evento', 'Evento ou parceiro', 214, 19]].map(([name, kind, kl, v, sg], i) => ({ id: i + 1, name, slug: name.toLowerCase().normalize('NFD').replace(/[^a-z0-9]+/g, '-'), kind, kind_label: kl, destination: '/', active: true, url: 'https://geomatchbr.com.br/l/' + name.toLowerCase().normalize('NFD').replace(/[^a-z0-9]+/g, '-'), created_at: iso(now - (i + 2) * 864e5 * 6), visits: v, signups: sg, qr_svg: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 21 21"><rect width="21" height="21" fill="#fff"/><path d="M1 1h7v7H1zM13 1h7v7h-7zM1 13h7v7H1z" fill="none" stroke="#000" stroke-width="1.4"/><path d="M3 3h3v3H3zM15 3h3v3h-3zM3 15h3v3H3zM10 2h2v2h-2zM10 6h1v4h-1zM13 10h3v2h-3zM10 13h2v3h-2zM14 14h2v2h-2zM17 13h3v1h-3zM15 17h5v3h-5z"/></svg>' })) })],
    ['GET', /\/admin\/visits\/export/, () => ({ ok: true, status: 200, data: new Blob(['\ufeffGeoMatch · visitas do site (demonstração)\n'], { type: 'text/csv' }) })],
    ['GET', /\/admin\/visits/, (m, b, q) => {
      const p = q.get('preset') || '7d', days = p === 'today' ? 1 : p === '30d' ? 30 : 7;
      const daily = Array.from({ length: days }, (_, i) => { const d = new Date(now - (days - 1 - i) * 864e5); const w = d.getDay(); const v = Math.round((w === 5 || w === 6 ? 520 : 340) * (0.85 + rnd() * 0.3)); return { date: localYMD(d), visits: v, visitors: Math.round(v * 0.86) }; });
      const visits = daily.reduce((a, d) => a + d.visits, 0), visitors = daily.reduce((a, d) => a + d.visitors, 0);
      const src = [['instagram', 'Instagram', .41], ['direct', 'Link direto', .19], ['google', 'Google', .13], ['link', 'Links de divulgação', .1], ['whatsapp', 'WhatsApp', .08], ['share', 'Compartilhamento', .05], ['ad', 'Anúncio', .03], ['other', 'Outros sites', .01]];
      const signups = Math.round(visits * 0.056);
      return ok({ from: daily[0].date, to: daily[daily.length - 1].date,
        kpis: { visits, visitors, avg_seconds: 74, signups, subscribed: Math.round(signups * 0.09), online_now: 17, visits_prev: Math.round(visits * 0.88), visitors_prev: Math.round(visitors * 0.9), avg_seconds_prev: 69, signups_prev: Math.round(signups * 0.81), subscribed_prev: Math.round(signups * 0.07) },
        daily,
        sources: src.map(([key, label, f]) => ({ key, label, visits: Math.round(visits * f), signups: Math.round(signups * f * (key === 'link' ? 1.4 : 1)) })),
        links: [{ id: 1, name: 'Outdoor Salvador', kind: 'Outdoor ou cartaz', visits: Math.round(visits * 0.012), signups: 2 }, { id: 2, name: 'Bio do Instagram', kind: 'Instagram', visits: Math.round(visits * 0.07), signups: Math.round(signups * 0.12) }, { id: 3, name: 'Festa Bar do Porto', kind: 'Evento ou parceiro', visits: Math.round(visits * 0.018), signups: 4 }],
        cities: [['Salvador', 'BA', .34], ['Itabuna', 'BA', .18], ['Ilhéus', 'BA', .11], ['Lauro de Freitas', 'BA', .07], ['Feira de Santana', 'BA', .05], ['São Paulo', 'SP', .04], ['Vitória da Conquista', 'BA', .03]].map(([city, state, f]) => ({ city, state, visits: Math.round(visits * f) })),
        devices: [{ key: 'iphone', label: 'iPhone', visits: Math.round(visits * .46) }, { key: 'android', label: 'Android', visits: Math.round(visits * .44) }, { key: 'computer', label: 'Computador', visits: Math.round(visits * .09) }, { key: 'other', label: 'Outros', visits: Math.round(visits * .01) }],
        pages: [['/', .82], ['/instalar', .21], ['/plans', .09], ['/users/sign_up', .07], ['/suporte', .02], ['/termos', .01]].map(([page, f]) => ({ page, views: Math.round(visits * f) })),
        sections: { home_visits: Math.round(visits * .82), items: [['Hero', 1], ['Como funciona', .71], ['Onde usar', .58], ['Conheça o app', .49], ['Segurança', .38], ['GeoMatch Gold', .31], ['Depoimentos', .24], ['CTA Final', .16]].map(([section, f]) => ({ section, visits: Math.round(visits * .82 * f) })) },
        scroll: { home_visits: Math.round(visits * .82), depths: [[25, .74], [50, .48], [75, .29], [100, .15]].map(([depth, f]) => ({ depth, visits: Math.round(visits * .82 * f) })) },
        hours: { weekdays: ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'], grid: Array.from({ length: 7 }, (_, d) => Array.from({ length: 24 }, (_, h) => Math.round((h < 7 ? .1 : h < 12 ? .5 : h < 18 ? .8 : h < 23 ? 1.3 : .4) * (d === 5 || d === 6 ? 1.5 : 1) * visits / 168 * (0.8 + rnd() * .4)))) },
        clicks: [{ key: 'ios', label: 'Baixar para iPhone', clicks: Math.round(visits * .14) }, { key: 'android', label: 'Baixar para Android', clicks: Math.round(visits * .12) }, { key: 'signup', label: 'Criar conta', clicks: Math.round(visits * .05) }, { key: 'plus', label: 'Plus', clicks: Math.round(visits * .02) }, { key: 'gold', label: 'Gold', clicks: Math.round(visits * .015) }],
        video: { plays: Math.round(visits * .11), completes: Math.round(visits * .04) },
        shares: [{ key: 'whatsapp', label: 'WhatsApp', clicks: Math.round(visits * .012), visits: Math.round(visits * .04) }, { key: 'copy', label: 'Copiar link', clicks: Math.round(visits * .004), visits: Math.round(visits * .006) }, { key: 'native', label: 'Menu do celular', clicks: Math.round(visits * .006), visits: Math.round(visits * .01) }],
        funnel: [{ key: 'visits', label: 'Visitas', count: visits }, { key: 'download', label: 'Tocaram em baixar', count: Math.round(visits * .21) }, { key: 'signup', label: 'Criaram conta', count: signups }, { key: 'paid', label: 'Assinaram', count: Math.round(signups * .09) }],
        settings: { enabled: true, available: true, geo_ready: true, can_toggle: true } });
    }],
    ['GET', /\/admin\/tiers/, () => ok({ windows: { likes_hours: 5, messages_hours: 24 }, features: { invisible_mode: 'Modo oculto', hide_age: 'Esconder a idade', hide_ads: 'Não ver anúncios', see_who_liked_me: 'Ver quem deu oi', see_who_i_liked: 'Ver os ois enviados', rewind_profile: 'Voltar perfil', search_by_distance: 'Explorar cidades', reply_prompts: 'Responder perguntas do perfil' }, tiers: [{ id: 1, code: 'free', name: 'Free', price_cents: 0, likes_limit: 47, messages_limit: 3, subscribers: 7400, coupon_users: 0, features: {} }, { id: 2, code: 'plus', name: 'Plus', price_cents: 1990, likes_limit: null, messages_limit: null, subscribers: 410, coupon_users: 36, features: { see_who_liked_me: true, see_who_i_liked: true } }, { id: 3, code: 'gold', name: 'Gold', price_cents: 3990, likes_limit: null, messages_limit: null, subscribers: 180, coupon_users: 300, features: { invisible_mode: true, hide_age: true, hide_ads: true, see_who_liked_me: true, see_who_i_liked: true, rewind_profile: true, search_by_distance: true, reply_prompts: true } }] })],
    ['GET', /\/admin\/vouchers/, () => ok({ enabled: false, can_pay: true, totals: { owed_cents: 22500, open_cents: 52500, partners: [] }, kinds: ['bar', 'restaurante', 'loja', 'perfumaria', 'floricultura', 'outro'], partners: [{ id: 1, name: 'Perfumaria Lis', kind: 'perfumaria', city: 'Itabuna', contact: 'Lia · (73) 99999-0000', status: 'active', has_access: true, owed_cents: 22500, counts: { issued: 7, redeemed: 12, converted: 1, returned: 0, canceled: 1 } }], items: [{ id: 9, name: 'Kit Lis', partner_id: 1, codes_source: 'geomatch', stock_left: null }], vouchers: [{ id: 'v1', code_tail: 'K7QM', product: 'Kit Lis', partner: 'Perfumaria Lis', partner_id: 1, receiver: 'Ana Clara', status: 'redeemed', status_label: 'Retirado', payout_cents: 7500, created_at: iso(now - 4 * day), expires_at: iso(now + 26 * day), redeemed_at: iso(now - 1 * day), partner_paid_at: null }] })],
    ['GET', /\/admin\/ads\/diagnose/, () => ok({ person: { id: 42, name: 'Marina Souza', plan: 'Free', plan_code: 'free', city: 'Salvador', age: 27, can_hide: false }, counter_ready: true, hidden: false, settings: { ads_every_people: 13, ads_max_per_window: 3, ads_skip_seconds: 5 }, swipes: 4, shown: 0, resets_at: iso(now + 3 * 3600e3), ads: [{ id: 1, title: 'Chopp em dobro', brand: 'Bar do Porto', placement: 'home', placement_label: 'Início', status: 'live', media_kind: 'image', impressions: 4210, misses: ['é só para Itabuna e a pessoa está em Salvador'] }] })],
    ['GET', /\/admin\/ads/, () => ok({ settings: { ads_every_people: 13, ads_max_per_window: 3, ads_skip_seconds: 5 }, placements: { home: 'Início', mimos: 'Mimos' }, plans: ['free', 'plus', 'gold'], max_video_seconds: 90, ads: [{ id: 1, brand: 'Bar do Porto', title: 'Chopp em dobro', phrase: 'Se conectaram? Chama pra um chopp.', highlight: 'Parceiro GeoMatch · quarta a sexta', site_url: null, instagram: 'bardoporto', whatsapp: null, adult: true, footer_notice: 'Beba com moderação. Venda proibida para menores de 18 anos.', placement: 'home', placement_label: 'Início', plan_codes: ['free', 'plus', 'gold'], city: 'Itabuna', min_age: null, max_age: null, starts_at: iso(now - 2 * day), ends_at: iso(now + 3 * day), active: true, status: 'live', media_kind: 'image', media_url: null, impressions: 4210, clicks: { site: 0, instagram: 312, whatsapp: 0, share: 0 }, created_at: iso(now - 3 * day) }] })],
    ['GET', /\/admin\/coupons/, () => ok({ details: true, kinds: { event: 'Evento', partnership: 'Parceria', gift: 'Presente', promoter: 'Divulgador', unique: 'Códigos únicos' }, coupons: [{ id: 1, code: 'FESTA7', kind: 'event', kind_label: 'Evento', partner: 'Festival de Verão', plan_code: 'gold', duration_days: 7, usage_limit: 300, used_count: 212, active: true, available: true, expires_at: iso(now + 5 * day), link: 'https://geomatchbr.com.br/cupom/FESTA7', qr_svg: '', results: { activated: 212, new_accounts: 140, subscribed_after: 19 } }] })],
    ['GET', /\/admin\/devices/, () => ok({ reported: true, choices: [{ key: 'undecided', label: 'Ainda não respondeu', count: 410 }, { key: 'off', label: 'Não compartilha', count: 655 }, { key: 'foreground', label: 'Só com o app aberto', count: 5210 }, { key: 'background', label: 'Também em segundo plano', count: 1840 }], device: [{ platform: 'android', label: 'Android', total: 4100, permissions: [{ key: 'always', label: 'Sempre', count: 1500 }, { key: 'when_in_use', label: 'Durante o uso', count: 2300 }, { key: 'denied', label: 'Não permitir', count: 300 }] }, { platform: 'ios', label: 'iPhone', total: 2600, permissions: [{ key: 'unknown', label: 'O app não informou', count: 2600 }] }], versions: [{ platform: 'android', label: 'Android', version: '2.4.1', count: 3100 }, { platform: 'android', label: 'Android', version: '2.3.0', count: 1000 }] })],
    ['GET', /\/admin\/photos/, () => ok({ available: true, filter: { enabled: false, switched_on: false, configured: false, table: true, review_min: 50, block_min: 90, owner: true }, counts: {}, items: [] })],
    ['GET', /\/admin\/app_settings/, () => ok({ settings: appSettings })],
    ['PATCH', /\/admin\/app_settings/, (m, b) => { Object.assign(appSettings, b.settings); return ok({ settings: appSettings }); }],
    ['GET', /\/admin\/team/, () => ok({ team, roles: { finance: 'Financeiro', support: 'Atendimento', content: 'Conteúdo do site' }, roles_supported: true, mfa_available: true, me_owner: true })],
    ['POST', /\/admin\/team$/, (m, b) => { const t = Object.assign({ id: team.length + 1, name: b.member.email, last_seen_at: null, mfa: false }, b.member); team.push(t); return ok({ member: t }); }]
  ];

  function handle(method, path, body) {
    const u = new URL(path, 'https://x.local'); const q = u.searchParams;
    for (const [mth, re, fn] of routes) {
      if (mth !== method) continue; const m = u.pathname.match(re);
      if (m) { try { return fn(m, body || {}, q); } catch (e) { console.error('[demo]', e); return { ok: false, status: 500, data: { error: String(e) } }; } }
    }
    return { ok: false, status: 404, data: { error: 'Rota de demonstração não encontrada: ' + method + ' ' + u.pathname } };
  }
  return { handle, FLAGS, CITIES };
})();
