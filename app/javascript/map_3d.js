import { toggleLiveTracking, startLiveTracking, resetTracking, isCurrentlyTracking, stopNativeTracking, currentPlatform, backgroundTrackingAllowed } from "./live_location";
import { openUpgradeModal } from "./upgrade_modal";
import { MAP_TOASTS, showMapToast, hideMapToast } from "./map_toast";
// Turf.js é esperado estar disponível globalmente (ex: via CDN)
// import * as turf from '@turf/turf'; // Removido para evitar erro de build se não instalado

// ===== KILL-SWITCH GLOBAL: despacha map:loaded após 10s não importa o que aconteça =====
// GPS tem timeout de 8s; o kill-switch precisa ser posterior para não revelar o mapa
// na posição errada enquanto o GPS ainda está resolvendo.
setTimeout(() => {
  const wrapper = document.querySelector('[data-controller="map-loader"]');
  if (wrapper) {
    console.log('[GeoMatch] Kill-switch global: disparando map:loaded após 10s');
    wrapper.dispatchEvent(new CustomEvent("map:loaded"));
  }
}, 10000);
// ========================================================================================


// --- Configurações e Estado Global ---
const INITIAL_RANGE_METERS = 150;
const FETCH_COOLDOWN_MS = 10000;
// Alturas da gaveta "Por perto agora" (vh): recolhida (CSS) e aberta
const NEARBY_SHEET_MAX_VH = 88;
// Deslocamento a partir do qual a câmera volta a centralizar na pessoa e a busca é refeita
const RECENTER_AFTER_METERS = 150;

function distanceMeters(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const toRad = (deg) => deg * Math.PI / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(a));
}
const STORAGE_KEYS = {
  RANGE: "geomatch_range",
  INVISIBLE_MODE: "geomatch_invisible_mode",
};

let map;
let mapResizeObserver = null;
let mapResizeInterval = null;
// Quem está fora do mapa dos outros (modo oculto / localização desligada) não recebe
// posições em tempo real (o servidor só avisa quem tem posição até 300 m) — então
// a lista é recarregada de tempos em tempos
let hiddenRefreshInterval = null;
const HIDDEN_REFRESH_MS = 60000;
let emptyNearbyResponses = 0;
// O servidor manda posições aproximadas (até ~110 m do ponto real) e só de quem está
// de fato até 300 m: a folga evita tirar do radar quem está perto da borda
const APPROX_POSITION_TOL_M = 110;
let fixedUserLat = null;
// De onde veio a posição atual: "gps" ou a salva no banco ("db_fallback"/"db_no_geo").
// Com a do banco, a primeira leitura real do GPS move a câmera (trackingCallback).
let locationSource = null;
let fixedUserLng = null;
let currentRangeMeters = parseInt(localStorage.getItem(STORAGE_KEYS.RANGE)) || INITIAL_RANGE_METERS;
// Filtro de gênero SEMPRE inicia em "all" (Todos) — não persiste entre visitas.
// A escolha vale apenas enquanto o usuário está na tela do mapa.
let currentGenderFilter = "all";
let mapboxUserMarkers = {}; // Para gerenciar marcadores de usuários no Mapbox
let mapboxMarkerDistances = {}; // { userId: distanceKm } — para filtragem client-side por raio
let mapboxUserData = {}; // { userId: userData } — dados mais recentes por usuário
let lastUserFetchTime = 0;
let isFetchingNearby = false;
let nearbyFetchController = null;
let isUserInvisible = false;
let rotationAnimId = null;
let rotationTimer = null;
let isCinematicMode = false;
let cinematicPopup = null;
let activeMarkerEl = null;
let genderHudTimer = null;

const radarSourceId = 'radar-circle-source';
const radarLayerId = 'radar-circle-layer';

// --- Gender filter cycle definition ---
const GENDER_STATES = [
  { key: "all",        label: "Todos",       svgKeys: ["all"]       },
  { key: "male",       label: "Homens",      svgKeys: ["male"]      },
  { key: "female",     label: "Mulheres",    svgKeys: ["female"]    },
  { key: "non-binary", label: "Não Binário", svgKeys: ["nonbinary"] },
];

// Mesma geometria dos ícones do botão segmentado (users/_gender_filter_icon.html.erb)
// para o HUD exibir exatamente o símbolo selecionado. O gradiente gm-gold-grad usa
// gradientUnits="userSpaceOnUse" (0→24) — obrigatório para pintar as linhas retas.
const GENDER_SVGS = {
  all: `<svg viewBox="0 0 24 24" fill="none" stroke="url(#gm-gold-grad)" stroke-width="2" stroke-linecap="round" xmlns="http://www.w3.org/2000/svg">
    <circle cx="8" cy="8" r="4"/><circle cx="16" cy="8" r="4"/>
    <path d="M3 20c0-3.3 2.7-6 6-6M21 20c0-3.3-2.7-6-6-6" stroke-linejoin="round"/>
  </svg>`,
  male: `<svg viewBox="0 0 24 24" fill="none" stroke="url(#gm-gold-grad)" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" xmlns="http://www.w3.org/2000/svg">
    <circle cx="10" cy="14" r="6"/><path d="M14.5 9.5 20 4M14 4h6v6"/>
  </svg>`,
  female: `<svg viewBox="0 0 24 24" fill="none" stroke="url(#gm-gold-grad)" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" xmlns="http://www.w3.org/2000/svg">
    <circle cx="12" cy="9" r="6"/><path d="M12 15v7M9 19h6"/>
  </svg>`,
  nonbinary: `<svg viewBox="0 0 24 24" fill="none" stroke="url(#gm-gold-grad)" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" xmlns="http://www.w3.org/2000/svg">
    <rect x="5" y="5" width="14" height="14" rx="3" transform="rotate(45 12 12)"/>
  </svg>`,
};

// --- Haversine: distância métrica real entre dois pontos geográficos ---
function haversineDistanceM(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const φ1 = lat1 * Math.PI / 180;
  const φ2 = lat2 * Math.PI / 180;
  const Δφ = (lat2 - lat1) * Math.PI / 180;
  const Δλ = (lng2 - lng1) * Math.PI / 180;
  const a = Math.sin(Δφ / 2) ** 2 + Math.cos(φ1) * Math.cos(φ2) * Math.sin(Δλ / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// --- Funções de Interface (UI) ---

// Função para exibir mensagens rápidas (Toasts) — mantida para uso genérico
function showQuickMessage(text) {
  let toast = document.getElementById("gender-toast");
  if (!toast) {
    toast = document.createElement("div");
    toast.id = "gender-toast";
    document.body.appendChild(toast);
  }
  toast.textContent = text;
  toast.classList.add("show");
  setTimeout(() => { toast.classList.remove("show"); }, 2000);
}

// HUD imersivo para o filtro de gênero
function showGenderHUD(state) {
  const hud      = document.getElementById("gender-hud");
  const iconsEl  = document.getElementById("gender-hud-icons");
  const labelEl  = document.getElementById("gender-hud-label");
  if (!hud || !iconsEl || !labelEl) return;

  // Cancela timer anterior (clique rápido)
  if (genderHudTimer) { clearTimeout(genderHudTimer); genderHudTimer = null; }

  // Injeta ícones e texto
  iconsEl.innerHTML = state.svgKeys.map(k => GENDER_SVGS[k]).join("");
  iconsEl.dataset.count = state.svgKeys.length;
  labelEl.textContent = state.label;

  // Exibe
  hud.classList.remove("fade-out");
  hud.classList.add("show");

  // Esconde após 3s com fade-out suave
  genderHudTimer = setTimeout(() => {
    hud.classList.remove("show");
    hud.classList.add("fade-out");
    genderHudTimer = setTimeout(() => {
      hud.classList.remove("fade-out");
      genderHudTimer = null;
    }, 500);
  }, 3000);
}

// Aviso em pílula no topo (#map-toast): showMapToast / MAP_TOASTS em map_toast.js

// --- Autorização de localização (LGPD) ---
// #current-user-data[data-location-consent]: undecided | off | foreground | background
// (User#location_consent_state). Nada de GPS antes da resposta; segundo plano nativo
// só com "background" (autorização registrada em user_consents).
function locationConsentData() { return document.getElementById('current-user-data'); }
function locationConsent() { return locationConsentData()?.dataset.locationConsent || 'undecided'; }
function locationAllowed(state = locationConsent()) { return state === 'foreground' || state === 'background'; }

// Segundo plano ainda não perguntado, no app nativo (só lá ele existe): quem permitiu
// "com o app aberto" na etapa Mapa do cadastro vê a folha à parte, sem "Agora não".
function shouldAskBackground(state = locationConsent()) {
  return state === 'foreground' &&
    locationConsentData()?.dataset.backgroundUndecided === 'true' &&
    currentPlatform() === 'android';
}

// Quem ainda não respondeu. Android: a folha (o Google Play exige o aviso dentro do app
// ANTES do pedido do sistema). iPhone e navegador: sem folha — liga, e o pedido do
// próprio sistema vem em seguida.
async function firstLocationDecision() {
  if (currentPlatform() === 'android') return askLocationConsent();
  return (await saveLocationSharing('allow')) || locationConsent();
}

function backgroundAllowed(state = locationConsent()) {
  return backgroundTrackingAllowed(state, locationConsentData()?.dataset.backgroundUndecided === 'true');
}

// Abre a folha (users/_location_consent_sheet) e grava a escolha. Resolve com o novo estado.
function askLocationConsent() {
  const sheet = document.getElementById('location-consent-sheet');
  const data = locationConsentData();
  if (!sheet || !data) return Promise.resolve(locationConsent());

  // Fora do container do mapa: dentro dele a barra de baixo cobria o fim da folha
  if (sheet.parentElement !== document.body) document.body.appendChild(sheet);
  sheet.hidden = false;
  return new Promise((resolve) => {
    sheet.querySelectorAll('[data-location-choice]').forEach((button) => {
      button.onclick = async () => {
        const buttons = sheet.querySelectorAll('button');
        buttons.forEach((b) => { b.disabled = true; });
        let state = locationConsent();
        try {
          const response = await fetch(data.dataset.locationConsentUrl, {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.content || ''
            },
            body: JSON.stringify({ choice: button.dataset.locationChoice })
          });
          if (response.ok) state = (await response.json()).location_consent || state;
        } catch (error) {
          console.warn('[GeoMatch] Não deu para salvar a autorização de localização:', error);
        }
        data.dataset.locationConsent = state;
        data.dataset.backgroundUndecided = 'false';
        data.dataset.sharingLocation = String(locationAllowed(state));
        if (state !== 'background') stopNativeTracking();
        // App Android: qual pedido do sistema fazer agora ("uso" ou "sempre"). Opcional:
        // versões do app sem esse método seguem como antes.
        if (state === 'background') {
          window.Android?.pedirPermissaoLocalizacao?.(button.dataset.locationChoice === 'always' ? 'sempre' : 'uso');
        }
        buttons.forEach((b) => { b.disabled = false; });
        sheet.hidden = true;
        resolve(state);
      };
    });
  });
}

// Botão da seta: "off" tira a pessoa do mapa no servidor (sem retirar a autorização de
// segundo plano); "allow" religa como estava. Resolve com o novo estado, ou null se falhar.
async function saveLocationSharing(choice) {
  const data = locationConsentData();
  if (!data) return null;
  try {
    const response = await fetch(data.dataset.locationConsentUrl, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.content || ''
      },
      body: JSON.stringify({ choice })
    });
    if (!response.ok) return null;
    const state = (await response.json()).location_consent;
    data.dataset.locationConsent = state;
    data.dataset.sharingLocation = String(locationAllowed(state));
    return state;
  } catch (error) {
    console.warn('[GeoMatch] Não deu para salvar a localização:', error);
    return null;
  }
}

// Halo em volta do botão tocado (o olho fica com o halo verde do mockup)
function pingFab(button, ms = 900) {
  if (!button) return;
  clearTimeout(button._pingTimer);
  button.classList.add("is-pinged");
  button._pingTimer = setTimeout(() => button.classList.remove("is-pinged"), ms);
}

function showLoadingAnimation() {
  const count = document.getElementById("nearby-count");
  if (count && !Object.keys(mapboxUserMarkers).length) count.textContent = "Procurando...";
}

function hideLoadingAnimation() {
  // Implementação pode ser vazia ou remover skeletons
}

// ===================== GAVETA "POR PERTO AGORA" =====================
// Recolhida: faixa de avatares (#nearby-strip). Aberta: chips + lista (#users-list).
// Ninguém no raio: #nearby-empty (cartão; aberta, também o radar e "Enquanto isso").
let nearbySheetUsers = [];
let nearbyChip = "all";
let nearbyRangeKm = Infinity;

// "menos de 50 m", "~100 m", "~1,2 km" — a posição no mapa é aproximada
function nearbyDistanceLabel(km) {
  const meters = Number(km) * 1000;
  if (!Number.isFinite(meters)) return "";
  if (meters < 50) return "menos de 50 m";
  if (meters < 1000) return `~${Math.round(meters / 50) * 50} m`;
  return `~${(meters / 1000).toFixed(1).replace(".", ",")} km`;
}

function escapeHtml(text) {
  const div = document.createElement("div");
  div.textContent = text ?? "";
  return div.innerHTML;
}

function myHobbies() {
  try { return JSON.parse(document.getElementById("current-user-data")?.dataset.hobbies || "[]"); }
  catch (_) { return []; }
}

function sharesInterest(user) {
  const mine = myHobbies();
  if (!mine.length) return false;
  return (user.hobbies_list || []).some((h) => mine.includes(String(h).trim().toLowerCase()));
}

function renderNearbySheet(users) {
  nearbySheetUsers = users;
  const strip = document.getElementById("nearby-strip");
  const list = document.getElementById("users-list");
  if (!strip || !list) return;

  const verifiedSvg = '<svg class="nb-verified" viewBox="0 0 24 24" aria-label="Perfil verificado"><circle cx="12" cy="12" r="10"/><path d="M7.5 12.4l3 2.9 6-6.1"/></svg>';
  const pinSvg = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0z"/><circle cx="12" cy="10" r="3"/></svg>';
  const chatSvg = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>';
  const token = document.querySelector('meta[name="csrf-token"]')?.content || "";

  const avatar = (user, size) => `
    <span class="nb-avatar nb-avatar--${size}">
      <img src="${escapeHtml(user.avatar_url || '/default-avatar.png')}" alt="" loading="lazy">
      ${user.online ? '<i class="nb-online" aria-label="Online agora"></i>' : ''}
    </span>`;

  strip.innerHTML = users.map((user) => {
    const first = String(user.username || user.display_name || "Usuário").split(" ")[0];
    return `
      <li data-user-id="${user.id}" data-dist-km="${user.distance_km || 0}">
        <button type="button" class="nb-strip-item" data-nearby-focus="${user.id}">
          ${avatar(user, "md")}
          <span class="nb-strip-name">${escapeHtml(first)}${user.verified ? verifiedSvg : ""}</span>
          <span class="nb-strip-dist">${nearbyDistanceLabel(user.distance_km)}</span>
        </button>
      </li>`;
  }).join("");

  list.innerHTML = users.map((user) => {
    const name = escapeHtml(user.username || user.display_name || "Usuário");
    const age = userAge(user);
    const status = user.online ? '<b class="nb-status-on">Online agora</b>' : '<span>Ativo há pouco</span>';
    return `
      <li class="nb-row user-list-item" data-user-id="${user.id}" data-dist-km="${user.distance_km || 0}">
        <button type="button" class="nb-row-main" data-nearby-focus="${user.id}">
          ${avatar(user, "lg")}
          <span class="nb-row-text">
            <span class="nb-row-name"><strong>${name}</strong>${age ? ` <span>${age}</span>` : ""}${user.verified ? verifiedSvg : ""}</span>
            <span class="nb-row-meta">${pinSvg}${nearbyDistanceLabel(user.distance_km)} · ${status}</span>
          </span>
        </button>
        <form class="nb-chat-form" action="/start_chat/${encodeURIComponent(user.id)}" method="post">
          <input type="hidden" name="authenticity_token" value="${escapeHtml(token)}">
          <button type="submit" class="nb-chat" aria-label="Mandar mensagem para ${name}" title="Mandar mensagem">${chatSvg}</button>
        </form>
      </li>`;
  }).join("");

  // Toque na pessoa: recolhe a gaveta, voa até o pin e abre a prévia
  document.querySelectorAll("[data-nearby-focus]").forEach((btn) => {
    btn.onclick = () => focusNearbyUser(btn.dataset.nearbyFocus);
  });

  applyNearbyVisibility();
}

function focusNearbyUser(userId) {
  const user = mapboxUserData[userId];
  const marker = mapboxUserMarkers[userId];
  if (!user || !marker) return;
  setNearbySheetExpanded(false);

  const markerEl = marker.getElement();
  if (activeMarkerEl && activeMarkerEl !== markerEl) activeMarkerEl.style.opacity = '1';
  activeMarkerEl = markerEl;
  isCinematicMode = true;
  document.body.classList.add('cinematic-mode');
  stopRotation();
  map.flyTo({ center: marker.getLngLat(), zoom: 18, pitch: 60, duration: 2000, essential: true });
  openCinematicPopup(user);
  map.once('moveend', () => {
    setTimeout(() => { if (isCinematicMode) startTimedRotation(null); }, 50);
  });
}

// Raio do controle (filterMarkersByRange) + chip escolhido → quem aparece; selo e vazio
function applyNearbyVisibility() {
  const byId = Object.fromEntries(nearbySheetUsers.map((u) => [String(u.id), u]));
  let inRange = 0;
  let shown = 0;

  document.querySelectorAll("#nearby-strip [data-user-id], #users-list [data-user-id]").forEach((el) => {
    const user = byId[el.dataset.userId];
    const within = user && parseFloat(el.dataset.distKm) <= nearbyRangeKm;
    const chipOk = user && (nearbyChip === "all" ||
                            (nearbyChip === "verified" && user.verified) ||
                            (nearbyChip === "interests" && sharesInterest(user)));
    el.hidden = !(within && chipOk);
    if (el.closest("#users-list")) {
      if (within) inRange++;
      if (within && chipOk) shown++;
    }
  });

  const count = document.getElementById("nearby-count");
  if (count) count.textContent = inRange ? `${inRange} ${inRange === 1 ? "pessoa" : "pessoas"}` : "Procurando...";

  const empty = inRange === 0;
  const toggle = (id, hidden) => { const el = document.getElementById(id); if (el) el.hidden = hidden; };
  toggle("nearby-empty", !empty);
  toggle("nearby-chips", empty);
  toggle("nearby-foot", empty);
  toggle("nearby-none", empty || shown > 0);
  document.querySelector(".nb-sheet")?.classList.toggle("is-empty", empty);
}

function setNearbySheetExpanded(expanded) {
  const sheet = document.querySelector(".nb-sheet");
  if (!sheet) return;
  sheet.classList.toggle("is-expanded", expanded);
  sheet.style.height = expanded ? `${NEARBY_SHEET_MAX_VH}vh` : "";
}

// Altura REAL da barra de navegação de baixo → --nb-nav (a gaveta reserva esse espaço e os
// botões do mapa ficam logo acima da gaveta). No Safari do iPhone a barra cresce por causa
// da barra do navegador e 72px fixos deixavam a faixa de avatares escondida atrás dela.
function syncNearbyNavInset() {
  const container = document.querySelector(".discover-fullscreen-container");
  if (!container || container.dataset.nbInsetWired) return;
  container.dataset.nbInsetWired = "1";

  const measure = () => {
    const nav = document.querySelector(".sidebar");
    if (!nav || document.body.classList.contains("turbo-native")) return;
    const style = getComputedStyle(nav);
    if (style.display === "none" || style.visibility === "hidden") return container.style.setProperty("--nb-nav", "0px");
    const box = container.getBoundingClientRect();
    const inset = Math.max(0, Math.round(box.bottom - nav.getBoundingClientRect().top));
    if (inset < box.height / 2) container.style.setProperty("--nb-nav", `${inset}px`); // só barra de baixo
  };

  measure();
  requestAnimationFrame(measure);
  window.addEventListener("resize", measure);
  window.visualViewport?.addEventListener("resize", measure);
  const nav = document.querySelector(".sidebar");
  if (nav && "ResizeObserver" in window) new ResizeObserver(measure).observe(nav);
}

function initNearbyChips() {
  document.querySelectorAll("[data-nearby-chip]").forEach((chip) => {
    chip.onclick = () => {
      nearbyChip = chip.dataset.nearbyChip;
      document.querySelectorAll("[data-nearby-chip]").forEach((c) => {
        const on = c === chip;
        c.classList.toggle("is-active", on);
        c.setAttribute("aria-pressed", String(on));
      });
      applyNearbyVisibility();
    };
  });
}

// Folha do perfil completo (#user-popup — conteúdo de GET /users/:id?context=map)
function closeUserPopup() {
  const popup = document.getElementById("user-popup");
  if (!popup || popup.hidden) return;

  popup.classList.remove("is-open");
  const sheet = popup.querySelector(".map-profile-sheet");
  if (sheet) sheet.style.transform = "";
  clearTimeout(popup._closeTimer);
  popup._closeTimer = setTimeout(() => {
    popup.hidden = true;
    const body = document.getElementById("map-profile-body");
    if (body) body.innerHTML = "";
  }, 300);
}

// --- Funções Cinematográficas ---

function stopRotation() {
  if (rotationAnimId) { cancelAnimationFrame(rotationAnimId); rotationAnimId = null; }
  if (rotationTimer) { clearTimeout(rotationTimer); rotationTimer = null; }
}

function startTimedRotation(onComplete) {
  stopRotation();
  const startBearing = map.getBearing();
  const startTime = performance.now();
  const DURATION = 30000;

  function rotate(now) {
    const elapsed = now - startTime;
    if (elapsed >= DURATION) {
      rotationAnimId = null;
      if (isCinematicMode && onComplete) onComplete();
      return;
    }
    const progress = elapsed / DURATION;
    // Curva de seno: mais suave que quadrática em movimentos longos
    const easedProgress = -(Math.cos(Math.PI * progress) - 1) / 2;
    map.setBearing(startBearing + 360 * easedProgress);
    rotationAnimId = requestAnimationFrame(rotate);
  }

  rotationAnimId = requestAnimationFrame(rotate);
}

function resetCamera() {
  stopRotation();
  isCinematicMode = false;
  document.body.classList.remove('cinematic-mode');
  map.easeTo({ pitch: 0, bearing: 0, duration: 800, easing: t => t });
}

// Sem data de nascimento (ou data inválida) não mostra idade nenhuma — antes caía
// numa idade inventada (25), que podia esconder a falta do dado
function calculateAge(birthdate) {
  if (!birthdate) return null;
  const birth = new Date(birthdate);
  if (isNaN(birth.getTime())) return null;
  const today = new Date();
  let age = today.getFullYear() - birth.getFullYear();
  const monthDiff = today.getMonth() - birth.getMonth();
  if (monthDiff < 0 || (monthDiff === 0 && today.getDate() < birth.getDate())) age--;
  return age;
}

// Idade vem pronta do servidor (null quando a pessoa escondeu a idade — Gold)
function userAge(user) {
  if (user.age !== undefined) return user.age;
  return user.birthdate ? calculateAge(user.birthdate) : null;
}

// Fora do mapa dos outros: modo oculto ou "Localização em tempo real" desligada
function hiddenFromOthers() {
  const data = document.getElementById('current-user-data')?.dataset;
  return !!data && (data.invisible === 'true' || data.sharingLocation === 'false');
}

// "Menos de 300 m de você" — a posição no mapa é aproximada (quadrícula de 100 m),
// então a distância vai arredondada para cima, de 100 em 100 m
function distanceLabel(km) {
  const meters = Number(km) * 1000;
  if (!Number.isFinite(meters)) return "";
  if (meters < 1000) return `Menos de ${Math.max(100, Math.ceil(meters / 100) * 100)} m de você`;
  return `A ${(meters / 1000).toFixed(1).replace(".", ",")} km de você`;
}

// Prévia do pin (#mini-card-overlay): cartão preso em cima do pin da pessoa,
// com fotos, Ver perfil, mensagem e curtir.
// Este arquivo roda duas vezes na página (application.js e o include do discover_3d):
// os botões são religados a cada abertura (.onclick) e a pessoa aberta fica no próprio
// elemento (card._user), que as duas cópias enxergam.
let pinCardUser = null;
let pinCardPhotos = [];
let pinCardIndex = 0;

function openCinematicPopup(user) {
  const card = document.getElementById('mini-card-overlay');
  if (!card) return;

  clearTimeout(card._closeTimer);
  pinCardUser = user;
  card._user = user;
  pinCardIndex = 0;
  pinCardPhotos = (user.photos_urls && user.photos_urls.length) ? user.photos_urls
                : (user.avatar_url ? [user.avatar_url] : []);

  const age = userAge(user);
  document.getElementById('pin-card-name').textContent = user.username || user.display_name || 'Usuário';
  document.getElementById('pin-card-age').textContent = age ? ` ${age}` : '';
  document.getElementById('pin-card-verified').hidden = !user.verified;
  document.getElementById('pin-card-distance').textContent = distanceLabel(user.distance_km ?? user.distance);
  document.getElementById('pin-card-online').hidden = !user.online;

  // user_id=0 na URL do formulário de mensagem → id da pessoa
  [['pin-card-chat-form', 'chat']].forEach(([id]) => {
    const form = document.getElementById(id);
    if (!form) return;
    if (!form.dataset.baseAction) form.dataset.baseAction = form.getAttribute('action');
    form.action = form.dataset.baseAction
      .replace(/\/0(\/?)(\?|$)/, `/${user.id}$1$2`)
      .replace('user_id=0', `user_id=${user.id}`);
  });
  loadPinCardLike(user);
  prefetchMapProfile(user.id); // "Ver perfil" abre sem tela de carregando

  document.getElementById('pin-card-close').onclick = (e) => { e.stopPropagation(); closeCinematicPopup(); };
  document.getElementById('pin-card-prev').onclick = () => stepPinCardPhoto(-1);
  document.getElementById('pin-card-next').onclick = () => stepPinCardPhoto(1);
  document.getElementById('pin-card-view').onclick = () => { closeCinematicPopup(); showUserPopup(user); };
  // Cliques no cartão não chegam ao mapa (que fecharia a prévia)
  card.onclick = (e) => e.stopPropagation();

  mountPinCardPhotos();
  renderPinCardPhoto();
  card.hidden = false;
  card.classList.remove('is-open');
  positionPinCard();
  requestAnimationFrame(() => card.classList.add('is-open'));
}

// Fotos da prévia em CAMADAS: uma <img> por foto, todas montadas uma sobre a outra e já
// baixando quando a prévia abre. Ao passar, a foto atual continua visível até a próxima estar
// baixada e decodificada; aí a próxima entra POR CIMA com um fade curto e só depois a anterior
// é escondida. Nunca há um quadro sem foto — trocar o src de uma <img> só (como antes) deixava
// o quadrado vazio por um instante no Safari, o "flash" escuro do fundo.
// O estado fica no próprio elemento (#pin-card-layers): este arquivo roda duas vezes na página.
function mountPinCardPhotos() {
  const layers = document.getElementById('pin-card-layers');
  const card = document.getElementById('mini-card-overlay');
  if (!layers || !card) return;

  layers.replaceChildren(...pinCardPhotos.map((url, i) => {
    const img = document.createElement('img');
    img.className = 'pin-card-img';
    img.alt = '';
    img.draggable = false;
    img.decoding = 'async';
    img.fetchPriority = i === 0 ? 'high' : 'low';
    img.src = url; // pré-carrega todas as fotos da pessoa
    return img;
  }));
  layers._shown = -1;
  layers._z = 0;
  layers._token = 0;
  card.classList.toggle('has-photo', pinCardPhotos.length > 0);
}

function renderPinCardPhoto() {
  const layers = document.getElementById('pin-card-layers');
  const bars = document.getElementById('pin-card-bars');
  if (!layers || !bars) return;

  // As barrinhas respondem na hora do toque
  bars.innerHTML = pinCardPhotos.length > 1
    ? pinCardPhotos.map((_, i) => `<span class="${i === pinCardIndex ? 'is-active' : ''}"></span>`).join('')
    : '';

  const imgs = layers.children;
  const index = pinCardIndex;
  const target = imgs[index];
  if (!target || layers._shown === index) return;

  const token = ++layers._token; // tocou de novo antes de carregar: vale o último toque
  const reveal = () => {
    if (token !== layers._token) return;
    layers._shown = index;
    target.style.zIndex = ++layers._z;  // por cima da foto que está na tela
    target.classList.add('is-active');  // fade-in sobre ela (ela segue opaca por baixo)
    clearTimeout(layers._cleanup);
    layers._cleanup = setTimeout(() => {
      if (layers._shown !== index) return;
      Array.from(imgs).forEach((img) => { if (img !== target) img.classList.remove('is-active'); });
    }, 260);
  };

  // decode() espera baixar e decodificar; foto quebrada: fica a atual
  const ready = target.decode ? target.decode() : new Promise((resolve, reject) => {
    if (target.complete && target.naturalWidth) return resolve();
    target.addEventListener('load', resolve, { once: true });
    target.addEventListener('error', reject, { once: true });
  });
  ready.then(reveal, () => { if (target.complete && target.naturalWidth) reveal(); });
}

function stepPinCardPhoto(step) {
  if (pinCardPhotos.length < 2) return;
  const next = pinCardIndex + step;
  if (next < 0 || next >= pinCardPhotos.length) return;
  pinCardIndex = next;
  renderPinCardPhoto();
}

// Coração da prévia (like_toggle_controller.js): passa a pessoa e o estado da curtida,
// inclusive quanto falta da janela para desfazer
function loadPinCardLike(user) {
  const button = document.querySelector('#pin-card-like-slot .like-toggle');
  if (!button) return;
  const undoSeconds = user.like_undo_until
    ? Math.max(0, Math.ceil((user.like_undo_until - Date.now()) / 1000))
    : (user.like_undo_seconds || 0);
  button.dispatchEvent(new CustomEvent('like-toggle:load', {
    detail: { userId: user.id, liked: !!user.liked, likeId: user.like_id || 0, undoSeconds,
              name: user.username || user.display_name || "" }
  }));
}

// Acompanha o pin a cada quadro do mapa (voo da câmera, giro, arrastar)
function positionPinCard() {
  const card = document.getElementById('mini-card-overlay');
  if (!card || card.hidden || !pinCardUser || !map) return;
  const marker = mapboxUserMarkers[pinCardUser.id];
  if (!marker) return;

  const point = map.project(marker.getLngLat());
  const width = card.offsetWidth;
  const height = card.offsetHeight;
  const MARGIN = 12;
  const left = Math.min(Math.max(point.x - width / 2, MARGIN), window.innerWidth - width - MARGIN);
  const top = Math.max(point.y - 23 - 12 - height, MARGIN); // 23 = meio pin, 12 = seta + folga

  card.style.left = `${left}px`;
  card.style.top = `${top}px`;
  card.style.setProperty('--pin-arrow-x', `${Math.min(Math.max(point.x - left, 24), width - 24)}px`);
}

function closeCinematicPopup() {
  const card = document.getElementById('mini-card-overlay');
  if (card && !card.hidden) {
    card.classList.remove('is-open');
    clearTimeout(card._closeTimer);
    card._closeTimer = setTimeout(() => { card.hidden = true; pinCardUser = null; card._user = null; }, 220);
  }
  if (activeMarkerEl) { activeMarkerEl.style.opacity = '1'; activeMarkerEl = null; }
  resetCamera();
}

// --- Funções de Mapa e Dados ---

function updateRadarVisuals() {
  const container = document.querySelector(".discover-fullscreen-container");
  if (!map || !fixedUserLat || !container) return;

  // 1. Posicionamento do Spotlight (CSS)
  const point = map.project([fixedUserLng, fixedUserLat]);
  container.style.setProperty('--radar-x', `${point.x}px`);
  container.style.setProperty('--radar-y', `${point.y}px`);

  // 2. Escala do Raio via projeção direta — correto em qualquer zoom/pitch,
  //    evita o erro da constante 256px-vs-512px dos tiles do Mapbox GL.
  const latDelta = (currentRangeMeters / 1000) / 111.32;
  const edgePoint = map.project([fixedUserLng, fixedUserLat + latDelta]);
  const radiusInPixels = Math.abs(edgePoint.y - point.y);
  container.style.setProperty('--radar-radius', `${radiusInPixels}px`);

  // 3. Círculo Geográfico (Turf.js no Mapbox) — isolado em try/catch: se o turf
  // (CDN) não carregar ou o style trocar no meio, a ancoragem CSS acima já rodou
  // e o círculo continua preso à localização do usuário.
  try {
    if (map.isStyleLoaded() && typeof turf !== 'undefined') {
      const center = [fixedUserLng, fixedUserLat];
      const circle = turf.circle(center, currentRangeMeters / 1000, { steps: 64, units: 'kilometers' });

      if (map.getSource(radarSourceId)) {
        map.getSource(radarSourceId).setData(circle);
      } else {
        map.addSource(radarSourceId, { 'type': 'geojson', 'data': circle });
        map.addLayer({
          'id': radarLayerId,
          'type': 'fill',
          'source': radarSourceId,
          'paint': { 'fill-color': '#F4E4BC', 'fill-opacity': 0.1 }
        });
      }
    }
  } catch (e) {
    console.error('[GeoMatch] Falha ao desenhar círculo geojson do radar:', e);
  }
}

function filterMarkersByRange() {
  const limitKm = currentRangeMeters / 1000;
  // 75m de tolerância de GPS: dois celulares encostados podem registrar 50-100m de
  // distância devido à imprecisão da antena. Sem essa margem, raios curtos (<150m)
  // ocultam usuários fisicamente próximos cujas coordenadas têm erro de GPS.
  const GPS_TOL_KM = 0.075;
  const effectiveLimitKm = limitKm + GPS_TOL_KM;
  let visibleCount = 0;

  Object.entries(mapboxMarkerDistances).forEach(([userId, distKm]) => {
    const marker = mapboxUserMarkers[userId];
    if (!marker) return;
    const visible = distKm <= effectiveLimitKm;
    marker.getElement().style.display = visible ? '' : 'none';
    if (visible) visibleCount++;
  });

  // Gaveta: mesmos limites (selo "N pessoas", faixa, lista e o vazio)
  nearbyRangeKm = effectiveLimitKm;
  applyNearbyVisibility();
}

// Gaveta "Por perto agora" em dia com o tempo real: quem chega entra, quem sai sai.
function upsertNearbySheetUser(user) {
  const others = nearbySheetUsers.filter((u) => String(u.id) !== String(user.id));
  const previous = nearbySheetUsers.find((u) => String(u.id) === String(user.id));
  renderNearbySheet([ ...others, { ...previous, ...user } ].sort((a, b) => (a.distance_km || 0) - (b.distance_km || 0)));
}

// Tira a pessoa do mapa e da gaveta
function removeNearbyUser(uid) {
  mapboxUserMarkers[uid]?.remove();
  delete mapboxUserMarkers[uid];
  delete mapboxMarkerDistances[uid];
  delete mapboxUserData[uid];
  renderNearbySheet(nearbySheetUsers.filter((u) => String(u.id) !== String(uid)));
  filterMarkersByRange();
}

async function loadNearbyUsers(latitude, longitude, rangeMeters, genderFilter) {
  // Cancela qualquer fetch em andamento — garante que o filtro ativo sempre vence.
  if (nearbyFetchController) nearbyFetchController.abort();
  nearbyFetchController = new AbortController();
  isFetchingNearby = true;
  showLoadingAnimation();

  try {
    let url = `/users/nearby?latitude=${latitude}&longitude=${longitude}&range=${rangeMeters}`;
    if (genderFilter !== "all") url += `&gender=${genderFilter}`;

    const response = await fetch(url, { signal: nearbyFetchController.signal });
    if (!response.ok) throw new Error("Falha na rede");
    const users = await response.json();
    console.log('[GeoMatch] Usuários por perto:', users.length);

    if (users.length === 0) {
      // Resposta vazia — não limpa marcadores existentes.
      // O GPS recém-desbloqueado pode ter jitter e colocar o utilizador ligeiramente
      // fora do raio por um ciclo. Os marcadores persistem até a próxima resposta com dados.
      // Duas respostas vazias seguidas: não há mesmo ninguém — sem isso o pin de quem já
      // saiu ficava parado na tela.
      emptyNearbyResponses += 1;
      if (emptyNearbyResponses >= 2 || !Object.keys(mapboxUserMarkers).length) {
        Object.values(mapboxUserMarkers).forEach(m => m.remove());
        mapboxUserMarkers = {};
        mapboxMarkerDistances = {};
        renderNearbySheet([]);
      }
      hideLoadingAnimation();
      return;
    }

    emptyNearbyResponses = 0;
    // Só limpa e reconstrói quando há dados frescos para repor
    Object.values(mapboxUserMarkers).forEach(m => m.remove());
    mapboxUserMarkers = {};
    mapboxMarkerDistances = {};

    users.forEach(user => {
      let uLat = parseFloat(user.latitude);
      let uLng = parseFloat(user.longitude);

      // Polar scatter + rigid Haversine clamp:
      // after jitter, verify the real geographic distance and force the point
      // strictly inside the radar boundary — the avatar center never escapes the ring.
      {
        const mPerDegLat = 111000;
        const mPerDegLng = 111000 * Math.cos(fixedUserLat * Math.PI / 180);
        const maxScatterM = Math.min(25, currentRangeMeters * 0.12);
        const angle = Math.random() * 2 * Math.PI;
        const r = Math.random() * maxScatterM;
        uLat += (r * Math.sin(angle)) / mPerDegLat;
        uLng += (r * Math.cos(angle)) / mPerDegLng;

        // Hard clamp: Haversine gives the true arc distance; Euclidean vector
        // is used only for direction (safe at sub-300m scale).
        const limitM = currentRangeMeters - 2;
        const realDistM = haversineDistanceM(fixedUserLat, fixedUserLng, uLat, uLng);
        if (realDistM > limitM) {
          const dLatM = (uLat - fixedUserLat) * mPerDegLat;
          const dLngM = (uLng - fixedUserLng) * mPerDegLng;
          const vecLen = Math.sqrt(dLatM * dLatM + dLngM * dLngM);
          if (vecLen > 0) {
            const scale = limitM / vecLen;
            uLat = fixedUserLat + (dLatM * scale) / mPerDegLat;
            uLng = fixedUserLng + (dLngM * scale) / mPerDegLng;
          } else {
            uLat = fixedUserLat + limitM / mPerDegLat;
            uLng = fixedUserLng;
          }
        }
      }

      if (!isNaN(uLat) && !isNaN(uLng)) {
        const el = document.createElement('div');
        el.className = 'premium-marker';
        el.innerHTML = `<img src="${user.avatar_url || '/default-avatar.png'}" class="premium-marker-img" alt="${user.username || ''}">`;

        const marker = new mapboxgl.Marker(el, { anchor: 'center' })
          .setLngLat([uLng, uLat])
          .addTo(map);
        mapboxUserMarkers[user.id] = marker;
        mapboxMarkerDistances[user.id] = user.distance_km || 0;
        mapboxUserData[user.id] = user;
        el.addEventListener('click', (e) => {
          e.stopPropagation();
          if (activeMarkerEl && activeMarkerEl !== el) activeMarkerEl.style.opacity = '1';
          activeMarkerEl = el;
          isCinematicMode = true;
          document.body.classList.add('cinematic-mode');
          stopRotation();
          map.flyTo({ center: [uLng, uLat], zoom: 18, pitch: 60, duration: 2000, essential: true });
          openCinematicPopup(user);
          map.once('moveend', () => {
            setTimeout(() => {
              if (!isCinematicMode) return;
              startTimedRotation(null);
            }, 50);
          });
        });
      }

    });

    renderNearbySheet(users);
    filterMarkersByRange();
    hideLoadingAnimation();
  } catch (error) {
    if (error.name === 'AbortError') return; // fetch cancelado por novo filtro — silencioso
    console.error("Erro ao carregar usuários próximos:", error);
    hideLoadingAnimation();
    const count = document.getElementById("nearby-count");
    if (count && !Object.keys(mapboxUserMarkers).length) count.textContent = "Sem conexão";
  } finally {
    isFetchingNearby = false;
    nearbyFetchController = null;
  }
}

// --- Tempo Real: handler para dados recebidos via MapChannel ---
function _handleMapRealtime(data) {
  const currentUserId = document.querySelector('meta[name="current-user-id"]')?.content;
  if (!map || !window._mapIsReady) return;
  if (String(data.user_id) === String(currentUserId)) return; // nunca duplicar o próprio usuário

  const uid = data.user_id;

  // --- SAÍDA: remove marcador quando o usuário desconecta ---
  if (data.action === "leave") {
    removeNearbyUser(uid);
    return;
  }

  // --- UPDATE: adiciona ou reposiciona marcador ---
  if (data.action !== "update") return;
  if (!fixedUserLat || !fixedUserLng) return;

  // Respeita o filtro de gênero ativo — realtime não deve bypassar a seleção do usuário
  if (currentGenderFilter !== 'all') {
    const GENDER_REALTIME_MAP = {
      'male':       ['homem', 'male'],
      'female':     ['mulher', 'female'],
      'non-binary': ['não binário', 'nao binario', 'non-binary', 'não-binário']
    };
    const allowed = GENDER_REALTIME_MAP[currentGenderFilter] || [];
    const incomingGender = (data.gender || '').toLowerCase();
    if (!allowed.includes(incomingGender)) {
      // Remove do mapa se estava visível com filtro anterior
      if (mapboxUserMarkers[uid]) removeNearbyUser(uid);
      return;
    }
  }

  // Distância real em metros — respeita o filtro de raio atual
  const realDistM = haversineDistanceM(fixedUserLat, fixedUserLng, data.lat, data.lng);
  if (realDistM > currentRangeMeters + APPROX_POSITION_TOL_M) {
    // Saiu do radar: remove se existia
    removeNearbyUser(uid);
    return;
  }

  // Remove marcador anterior (se existir) para recriar com nova posição
  const existing = mapboxUserMarkers[uid];
  if (existing) { existing.remove(); delete mapboxUserMarkers[uid]; }

  // Aplica scatter de privacidade idêntico ao de loadNearbyUsers
  let uLat = data.lat;
  let uLng = data.lng;
  {
    const mPerDegLat = 111000;
    const mPerDegLng  = 111000 * Math.cos(fixedUserLat * Math.PI / 180);
    const maxScatterM = Math.min(25, currentRangeMeters * 0.12);
    const angle = Math.random() * 2 * Math.PI;
    const r     = Math.random() * maxScatterM;
    uLat += (r * Math.sin(angle)) / mPerDegLat;
    uLng += (r * Math.cos(angle)) / mPerDegLng;
    const limitM    = currentRangeMeters - 2;
    const distCheck = haversineDistanceM(fixedUserLat, fixedUserLng, uLat, uLng);
    if (distCheck > limitM) {
      const dLatM  = (uLat - fixedUserLat) * mPerDegLat;
      const dLngM  = (uLng - fixedUserLng) * mPerDegLng;
      const vecLen = Math.sqrt(dLatM * dLatM + dLngM * dLngM);
      if (vecLen > 0) {
        const scale = limitM / vecLen;
        uLat = fixedUserLat + (dLatM * scale) / mPerDegLat;
        uLng = fixedUserLng + (dLngM * scale) / mPerDegLng;
      }
    }
  }

  const distKm = parseFloat((realDistM / 1000).toFixed(1));
  const userData = {
    id: uid, username: data.username, latitude: data.lat, longitude: data.lng,
    avatar_url: data.avatar_url, verified: data.verified, bio: data.bio,
    city: data.city, gender: data.gender, interested_in: data.interested_in,
    hobbies_list: data.hobbies_list, age: data.age ?? null,
    distance_km: distKm, online: true
  };
  mapboxUserData[uid] = userData;

  const el = document.createElement('div');
  el.className = 'premium-marker';
  el.innerHTML = `<img src="${data.avatar_url || '/default-avatar.png'}" class="premium-marker-img" alt="${data.username || ''}">`;

  const marker = new mapboxgl.Marker(el, { anchor: 'center' })
    .setLngLat([uLng, uLat])
    .addTo(map);
  mapboxUserMarkers[uid] = marker;
  mapboxMarkerDistances[uid] = distKm;

  el.addEventListener('click', (e) => {
    e.stopPropagation();
    const latest = mapboxUserData[uid] || userData;
    if (activeMarkerEl && activeMarkerEl !== el) activeMarkerEl.style.opacity = '1';
    activeMarkerEl = el;
    isCinematicMode = true;
    document.body.classList.add('cinematic-mode');
    stopRotation();
    map.flyTo({ center: [uLng, uLat], zoom: 18, pitch: 60, duration: 2000, essential: true });
    openCinematicPopup(latest);
    map.once('moveend', () => {
      setTimeout(() => { if (!isCinematicMode) return; startTimedRotation(null); }, 50);
    });
  });

  upsertNearbySheetUser(userData);
  filterMarkersByRange();
}

// "Ver perfil": busca o perfil completo no servidor (o mesmo de /users/:id, variante
// do mapa) e abre a folha por cima do mapa
// Perfil do mapa sem tela de "Carregando": o HTML do perfil (GET /users/:id?context=map)
// é buscado já quando a prévia do pin abre, e a 1ª foto dele é aquecida no cache do
// navegador. No "Ver perfil" ele costuma estar pronto e a folha sobe com o perfil inteiro.
// Se ainda não chegou, a folha sobe na hora com a foto, o nome e a idade que a prévia já
// tem, e o perfil completo entra no lugar quando chegar. O cache fica no window porque
// este arquivo roda duas vezes na página; cada busca vale por 60 s e é usada uma vez só
// (um oi/favorito dado depois não fica com o estado velho).
const MAP_PROFILE_TTL = 60 * 1000;

function mapProfileCache() {
  return (window.__mapProfileCache ||= new Map());
}

function prefetchMapProfile(userId) {
  if (userId === undefined || userId === null) return null;
  const key = String(userId);
  const cache = mapProfileCache();
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < MAP_PROFILE_TTL) return hit.promise;

  const entry = { at: Date.now(), html: null };
  entry.promise = fetch(`/users/${encodeURIComponent(key)}?context=map`, { headers: { Accept: "text/html" } })
    .then((response) => {
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      return response.text();
    })
    .then((html) => {
      entry.html = html;
      warmMapProfilePhoto(html);
      return html;
    })
    .catch((error) => {
      if (cache.get(key) === entry) cache.delete(key);
      throw error;
    });
  entry.promise.catch(() => {}); // a prévia não usa o resultado; quem abre a folha trata o erro
  cache.set(key, entry);
  return entry.promise;
}

function takeMapProfile(userId) {
  const key = String(userId);
  const cache = mapProfileCache();
  const hit = cache.get(key);
  cache.delete(key);
  if (hit && Date.now() - hit.at < MAP_PROFILE_TTL) return hit;
  return null;
}

function forgetMapProfile(userId) {
  if (userId !== undefined && userId !== null) mapProfileCache().delete(String(userId));
}

// Baixa a 1ª foto do perfil antes de a folha abrir (a do topo da folha)
function warmMapProfilePhoto(html) {
  try {
    const doc = new DOMParser().parseFromString(html, "text/html");
    const img = doc.querySelector(".up-hero img");
    const src = img?.getAttribute("src");
    if (src) { const warm = new Image(); warm.decoding = "async"; warm.src = src; }
  } catch (_) { /* só otimização */ }
}

// Topo do perfil montado com o que a prévia do pin já tem (mesmas classes do
// users/_full_profile), para a folha subir na hora enquanto o perfil completo chega
function mapProfilePreviewHtml(user) {
  const photo = (user.photos_urls && user.photos_urls[0]) || user.avatar_url || "";
  const name = escapeHtml(String(user.username || user.display_name || "Usuário").split(" ")[0]);
  const age = userAge(user);
  return `
    <div class="user-profile is-in-map is-preview">
      <section class="up-hero ${photo ? "has-photos" : "is-empty"}">
        ${photo ? `<img class="up-preview-photo" src="${escapeHtml(photo)}" alt="">` : ""}
        <div class="up-shade" aria-hidden="true"></div>
        <span class="up-handle" aria-hidden="true"></span>
        <button type="button" class="up-round up-close" aria-label="Fechar perfil" data-map-profile-close>
          <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg>
        </button>
        <div class="up-info">
          <h1 class="up-name"><strong>${name}</strong>${age ? `<span class="up-age">${escapeHtml(String(age))}</span>` : ""}</h1>
        </div>
      </section>
    </div>`;
}

function fillMapProfile(user, html) {
  const body = document.getElementById("map-profile-body");
  if (!body) return;
  body.innerHTML = html;
  const distance = body.querySelector("[data-map-profile-distance]");
  const label = distanceLabel(user.distance_km ?? user.distance);
  if (distance && label) {
    distance.querySelector("span").textContent = label;
    distance.hidden = false;
  }
}

async function showUserPopup(user) {
  const popup = document.getElementById("user-popup");
  const body = document.getElementById("map-profile-body");
  if (!popup || !body) return;

  clearTimeout(popup._closeTimer);
  // Fora do .discover-fullscreen-container (fixed, que prende o z-index): só assim a
  // folha fica por cima da barra de navegação de baixo, como no mockup
  if (popup.parentElement !== document.body) document.body.appendChild(popup);
  popup.dataset.userId = user.id;
  const sheet = popup.querySelector(".map-profile-sheet");

  const cached = takeMapProfile(user.id);
  if (cached?.html) {
    fillMapProfile(user, cached.html);
  } else {
    body.innerHTML = mapProfilePreviewHtml(user);
  }
  sheet.scrollTop = 0;
  popup.hidden = false;
  requestAnimationFrame(() => popup.classList.add("is-open"));
  if (cached?.html) { sheet.focus({ preventScroll: true }); return; }

  try {
    const html = await (cached?.promise || prefetchMapProfile(user.id));
    forgetMapProfile(user.id); // usado agora: a próxima abertura busca de novo
    if (popup.dataset.userId !== String(user.id) || popup.hidden) return; // fechou ou abriu outro perfil
    fillMapProfile(user, html);
    sheet.focus({ preventScroll: true });
  } catch (error) {
    console.error("[GeoMatch] Perfil do mapa:", error);
    if (popup.dataset.userId !== String(user.id) || popup.hidden) return;
    body.innerHTML = `
      <div class="map-profile-error">
        <strong>Não deu para abrir o perfil</strong>
        <p>Verifique a conexão e tente de novo.</p>
        <button type="button" data-map-profile-close>Fechar</button>
      </div>`;
  }
}

// Fechar a folha (seta, fora dela, Esc, arrastar para baixo) e reagir às ações dela
// e da prévia do pin
let likeSyncWired = false;

function initProfileSheetAndPinCard() {
  if (!likeSyncWired) {
    likeSyncWired = true;
    document.addEventListener("like-toggle:changed", (e) => {
      const { userId, liked, likeId, undoUntil } = e.detail || {};
      forgetMapProfile(userId); // o perfil já buscado tinha o botão de oi antigo
      const user = mapboxUserData[userId];
      if (!user) return;
      Object.assign(user, { liked, like_id: likeId, like_undo_until: undoUntil, like_undo_seconds: 0 });
      // A outra cópia do arquivo pode ter a prévia aberta para essa pessoa
      const card = document.getElementById("mini-card-overlay");
      if (card?._user && card._user.id === userId && card._user !== user) {
        Object.assign(card._user, { liked, like_id: likeId, like_undo_until: undoUntil, like_undo_seconds: 0 });
      }
    });
  }

  const popup = document.getElementById("user-popup");
  const sheet = popup?.querySelector(".map-profile-sheet");
  const card = document.getElementById("mini-card-overlay");

  if (popup && !popup.dataset.wired) {
    popup.dataset.wired = "1";
    popup.addEventListener("click", (e) => {
      if (e.target.closest("[data-map-profile-close]")) { e.preventDefault(); closeUserPopup(); }
    });

    // Arrastar para baixo fecha — só com a folha no topo da rolagem
    let startY = null, delta = 0;
    sheet.addEventListener("touchstart", (e) => {
      if (sheet.scrollTop > 0 || e.target.closest(".pc-slides")) { startY = null; return; }
      startY = e.touches[0].clientY; delta = 0;
      sheet.classList.add("is-dragging");
    }, { passive: true });
    sheet.addEventListener("touchmove", (e) => {
      if (startY === null) return;
      delta = Math.max(0, e.touches[0].clientY - startY);
      if (delta > 0 && e.cancelable) e.preventDefault();
      sheet.style.transform = delta ? `translateY(${delta}px)` : "";
    }, { passive: false });
    sheet.addEventListener("touchend", () => {
      if (startY === null) return;
      sheet.classList.remove("is-dragging");
      startY = null;
      if (delta > 110) closeUserPopup(); else sheet.style.transform = "";
    });
  }

  if (!window._mapProfileKeysWired) {
    window._mapProfileKeysWired = true;
    document.addEventListener("keydown", (e) => {
      if (e.key !== "Escape") return;
      if (popup && !popup.hidden) closeUserPopup();
      else if (card && !card.hidden) closeCinematicPopup();
    });

    // "Agora não": o servidor responde 200 (source=map) e a folha fecha. Curtir é do
    // like_toggle_controller.js (curte e, por alguns segundos, desfaz).
    document.addEventListener("turbo:submit-end", (e) => {
      if (!e.detail.success) return;
      const form = e.target;
      if (form.matches("[data-map-profile-dismiss]")) closeUserPopup();
    });
  }
}

function initializeMapAndLocation() {
  // ===== VERIFICAÇÃO DE SEGURANÇA =====
  if (typeof mapboxgl === 'undefined') {
    console.error('[GeoMatch] CRÍTICO: mapboxgl não está definido globalmente!');
    console.error('[GeoMatch] Verifique se o script Mapbox GL está carregando antes do módulo ES6');
    return;
  }

  const mapboxTokenEl = document.querySelector('meta[name="mapbox-token"]');
  if (!mapboxTokenEl) {
    console.error('[GeoMatch] CRÍTICO: meta tag mapbox-token não encontrada!');
    return;
  }

  const mapboxToken = mapboxTokenEl.content;
  if (!mapboxToken) {
    console.error('[GeoMatch] CRÍTICO: mapbox-token está vazio! Verifique ENV[MAPBOX_TOKEN]');
    return;
  }

  mapboxgl.accessToken = mapboxToken;
  console.log('[GeoMatch] Mapbox token configurado ✓');

  const mapElement = document.getElementById('map-3d');
  if (!mapElement) {
    console.error('[GeoMatch] CRÍTICO: elemento #map-3d não encontrado no DOM!');
    return;
  }

  mapElement.innerHTML = '';

  // --- Prioridade 2 (Banco de Dados): lê coords do data-attribute injetado pela view ---
  // Se o GPS for negado ou demorar, o mapa ao menos inicia na região correta do usuário,
  // pré-carregando tiles úteis mesmo que o loader ainda cubra tudo.
  const dbLat = parseFloat(mapElement.dataset.userLat) || null;
  const dbLng = parseFloat(mapElement.dataset.userLng) || null;
  const hasDbCoords = dbLat && dbLng && dbLat !== 0 && dbLng !== 0;
  const initialCenter = hasDbCoords ? [dbLng, dbLat] : [-39.2781, -14.7876];

  // Inicia em 2D (pitch 0, bearing 0)
  console.log('[GeoMatch] Criando Mapbox Map — hasDbCoords:', hasDbCoords);
  map = new mapboxgl.Map({
    container: 'map-3d',
    style: 'mapbox://styles/mapbox/standard',
    center: initialCenter, // DB coords ou fallback — o loader cobre qualquer salto residual
    zoom: 14,
    pitch: 0,
    bearing: 0,
    antialias: false, // Economiza GPU no mobile — principal causa de crash no Safari/iOS
    trackResize: true,
    fadeDuration: 150 // Evita buracos visíveis ao trocar tiles durante zoom no iPhone
  });

  console.log('[GeoMatch] Mapbox Map instanciado ✓', map);

  map.on('click', () => { if (isCinematicMode || cinematicPopup) closeCinematicPopup(); });
  map.on('move', positionPinCard);

  map.once('load', () => {
    console.log('[GeoMatch] Mapbox map.load disparado ✓');
    window._mapIsReady = true;
    if (typeof window._onMapLoaded === 'function') {
      console.log('[GeoMatch] Chamando window._onMapLoaded()');
      window._onMapLoaded();
    }
    map.resize();
    setTimeout(() => map.resize(), 500);
    setTimeout(() => map.resize(), 900);
  });

  // Revela o mapa — dispara map:loaded para o Stimulus map-loader esconder a animação
  window._revealMap = (() => {
    let revealed = false;
    return () => {
      console.log('[GeoMatch] Tentando remover loader...');
      if (revealed) return;
      revealed = true;
      map.resize();
      const wrapper = document.querySelector('[data-controller="map-loader"]');
      if (wrapper) {
        wrapper.dispatchEvent(new CustomEvent("map:loaded"));
      } else {
        console.log('[GeoMatch] Wrapper map-loader não encontrado');
      }
    };
  })();

  // ResizeObserver: detecta mudança de tamanho do container e força redesenho do canvas
  if (mapResizeObserver) mapResizeObserver.disconnect();
  mapResizeObserver = new ResizeObserver(() => { if (map) map.resize(); });
  mapResizeObserver.observe(mapElement);

  // Intervalo de segurança: acorda o canvas a cada 500ms pelos primeiros 3s
  if (mapResizeInterval) clearInterval(mapResizeInterval);
  mapResizeInterval = setInterval(() => { if (map) map.resize(); }, 500);
  setTimeout(() => { clearInterval(mapResizeInterval); mapResizeInterval = null; }, 3000);

  // O style.load é async para poder aguardar a promise de localização.
  // window._locationPromise foi criada no turbo:load — o GPS já está rodando em paralelo
  // com o carregamento do estilo do Mapbox. Nenhuma chamada GPS duplicada aqui.
  map.on('style.load', async () => {
    map.setConfigProperty('basemap', 'lightPreset', 'day');
    // Prédios/árvores 3D apenas em zoom > 16 — poupa GPU no zoom padrão (14)
    const update3D = () => {
      const show = map.getZoom() > 16;
      map.setConfigProperty('basemap', 'show3dObjects', show);
      map.setConfigProperty('basemap', 'show3dTrees', show);
    };
    update3D();
    map.on('zoomend', update3D); // Só roda ao soltar o dedo — não bloqueia a GPU frame a frame
    map.setConfigProperty('basemap', 'showPointOfInterestLabels', false);

    // --- Aguarda resolução de localização (GPS ou banco de dados) ---
    // Se o GPS já tiver resolvido antes do style.load, o await retorna imediatamente.
    // Se o GPS ainda estiver em andamento, aguarda aqui enquanto o loader cobre o mapa.
    const coords = await window._locationPromise;

    if (coords && coords.lat && coords.lng) {
      fixedUserLat = coords.lat;
      fixedUserLng = coords.lng;
      locationSource = coords.source;
      window.presenceSetLocation?.(coords.lat, coords.lng);

      // jumpTo (sem animação): o loader ainda está visível, então não há "pulo" para o usuário.
      // flyTo causaria o salto visível porque anima desde a posição errada até a correta.
      map.jumpTo({ center: [coords.lng, coords.lat], zoom: 14 });

      console.log(`[GeoMatch] Posição definida via ${coords.source}`);
      updateRadarVisuals();
      loadNearbyUsers(fixedUserLat, fixedUserLng, currentRangeMeters, currentGenderFilter);
    } else {
      // Sem coordenadas válidas — informa o usuário e mantém o loader com aviso
      console.error('[GeoMatch] Sem coordenadas disponíveis.');
      const loaderCaption = document.querySelector('.map-loading__caption');
      if (loaderCaption) loaderCaption.textContent = 'Ative o GPS para usar o GeoMatch.';
    }
  });

  // Throttle via requestAnimationFrame para não recalcular turf.circle() a cada frame.
  // try/finally: se updateRadarVisuals lançar UMA exceção, rafPending ficaria travado
  // em true e o círculo pararia de seguir o mapa para sempre.
  let rafPending = false;
  map.on('move', () => {
    if (rafPending) return;
    rafPending = true;
    requestAnimationFrame(() => {
      try {
        updateRadarVisuals();
      } catch (e) {
        console.error('[GeoMatch] updateRadarVisuals falhou:', e);
      } finally {
        rafPending = false;
      }
    });
  });

  // Garante que o radar reflita o zoom final após qualquer animação terminar.
  // O handler de 'move' com rAF pode ter rodado pela última vez num zoom intermediário.
  map.on('moveend', updateRadarVisuals);
}

// --- Event Listeners e Inicialização ---

// Libera toda memória de GPU/WebGL antes do Turbo cachear ou navegar — previne crash no iOS
document.addEventListener("turbo:before-cache", () => {
  stopRotation();
  // Desregistra o handler de tempo real — a subscrição ao canal permanece viva
  // (gerenciada por presence.js) para o usuário não desaparecer do mapa de outros.
  window.setMapRealtimeHandler?.(null);
  // Limpa estado do GPS para que a próxima visita sempre inicie com rastreamento ligado
  resetTracking(document.getElementById('fab-live-tracking'));
  if (mapResizeObserver) { mapResizeObserver.disconnect(); mapResizeObserver = null; }
  if (mapResizeInterval) { clearInterval(mapResizeInterval); mapResizeInterval = null; }
  if (hiddenRefreshInterval) { clearInterval(hiddenRefreshInterval); hiddenRefreshInterval = null; }
  if (map) {
    map.remove();
    map = null;
    mapboxUserMarkers = {};
    mapboxMarkerDistances = {};
    mapboxUserData = {};
    fixedUserLat = null;
    fixedUserLng = null;
  }
});

// Fallback: corrige canvas ao retornar de outra aba
window.addEventListener('focus', () => { if (map && document.getElementById('map-3d')) map.resize(); });

// Garante resize ao voltar para a página via Turbo Drive (cache restaurado)
document.addEventListener("turbo:render", () => {
  if (map && document.getElementById('map-3d')) map.resize();
});

document.addEventListener("turbo:load", () => {
  console.log('[GeoMatch] turbo:load disparado - verificando se é página de mapa');
  if (typeof Turbo !== 'undefined' && Turbo.cache) Turbo.cache.clear();

  window._mapIsReady = false;
  window._onMapLoaded = null;

  const loader = document.querySelector('.map-loading');
  const mapContainer = document.getElementById('map-3d');

  console.log('[GeoMatch] mapContainer encontrado?', !!mapContainer);

  // Sem mapa nesta página: destrói loader e qualquer instância obsoleta
  if (!mapContainer) {
    if (loader) loader.remove();
    if (map) { try { map.remove(); } catch (_) {} map = null; }
    return;
  }

  // --- Reload único pós-login ---
  // Na primeira visita vinda do login, a página recarrega silenciosamente por baixo do loader.
  // O sessionStorage evita loop infinito: só recarrega UMA vez por sessão de login.
  const fromLogin = document.referrer.includes('sign_in') ||
                    document.referrer.includes('login')   ||
                    document.referrer.includes('session');
  const reloadDone = sessionStorage.getItem('geomatch_reload_done') === '1';

  if (fromLogin && !reloadDone) {
    console.log('[GeoMatch] Primeiro acesso pós-login — reload silencioso');
    sessionStorage.setItem('geomatch_reload_done', '1');
    window.location.reload();
    return; // interrompe; a página reinicia com o loader já visível
  }
  // ------------------------------

  console.log('[GeoMatch] Loader iniciado');

  // --- Prioridade 1 (GPS) + Prioridade 2 (Banco) — iniciado AGORA, antes do Mapbox ---
  //
  // Dois objetivos com uma única chamada:
  //   1. Força o popup de permissão no iOS ANTES do Mapbox instanciar (UX correto)
  //   2. Começa a resolução real de coordenadas sem duplicar requisições
  //
  // O resultado fica em window._locationPromise para ser awaited dentro de style.load.
  // A promise SEMPRE resolve (nunca rejeita) — o fallback para DB coords está no catch.
  {
    const dbLat = parseFloat(mapContainer.dataset.userLat) || null;
    const dbLng = parseFloat(mapContainer.dataset.userLng) || null;
    const hasDbCoords = dbLat && dbLng && dbLat !== 0 && dbLng !== 0;

    // Antes do pedido do sistema: quem ainda não respondeu vê a folha de autorização.
    // Sem autorização, nada de GPS (nem a posição antiga do banco).
    window._locationDecision = locationConsent() === 'undecided'
      ? firstLocationDecision()
      : shouldAskBackground()
        ? askLocationConsent()
        : Promise.resolve(locationConsent());

    window._locationPromise = window._locationDecision.then((state) => new Promise((resolve) => {
      if (!locationAllowed(state)) {
        resolve(null);
        return;
      }
      if (!('geolocation' in navigator)) {
        console.log('[GeoMatch] Geolocation indisponível — usando coords do banco');
        resolve(hasDbCoords
          ? { lat: dbLat, lng: dbLng, source: 'db_no_geo' }
          : null
        );
        return;
      }

      navigator.geolocation.getCurrentPosition(
        (position) => {
          console.log('[GeoMatch] GPS resolvido ✓');
          resolve({ lat: position.coords.latitude, lng: position.coords.longitude, source: 'gps' });
        },
        (error) => {
          console.warn(`[GeoMatch] GPS falhou (código ${error.code}): ${error.message}`);
          if (error.code === 1) {
            // Permissão negada — alerta movido para cá (antes era dentro de style.load)
            alert('O GeoMatch precisa da sua localização para funcionar. Por favor, verifique as permissões do seu navegador/celular.');
          }
          resolve(hasDbCoords
            ? { lat: dbLat, lng: dbLng, source: 'db_fallback' }
            : null
          );
        },
        // maximumAge 30s: o iPhone costuma ter uma leitura recente e responde na hora;
        // com 0 ele espera um fix novo e, pelo navegador, passava dos 8s e caía na
        // posição salva no banco (o bairro de antes)
        { enableHighAccuracy: true, maximumAge: 30000, timeout: 8000 }
      );
    }));
  }

  // Sincronização: revela o mapa apenas quando os TRÊS flags forem verdadeiros:
  //   timerFired   — timer mínimo de 2.5s para garantir que o Mapbox renderizou
  //   mapFired     — evento 'load' do Mapbox disparou
  //   locationFired — GPS ou DB coords foram resolvidos
  //
  // Declarados FORA do setTimeout para que o .then() da locationPromise acesse o escopo.
  let timerFired    = false;
  let mapFired      = false;
  let locationFired = false;

  const tryReveal = () => {
    if (!timerFired || !mapFired || !locationFired) return;
    console.log('[GeoMatch] Três condições OK (timer + mapa + localização) — revelando mapa');
    if (window._revealMap) window._revealMap();
    sessionStorage.removeItem('geomatch_reload_done');
  };

  // Terceiro flag: localização resolvida (GPS ou DB)
  window._locationPromise.then(() => { locationFired = true; tryReveal(); });

  // Debounce 300ms para o Turbo finalizar a transição de DOM
  setTimeout(() => {
    initializeMapAndLocation();
    requestAnimationFrame(() => { if (map) map.resize(); });

    window._onMapLoaded = () => { mapFired = true; tryReveal(); };
    setTimeout(() => { timerFired = true; tryReveal(); }, 2500);
  }, 300);

  // Registra o handler de tempo real na camada global de presença (presence.js).
  // A subscrição ao MapChannel é gerenciada globalmente — não criamos uma nova aqui.
  window.setMapRealtimeHandler?.(_handleMapRealtime);

  const rangeSlider = document.getElementById("radar-range");
  const rangeValueText = document.getElementById("range-value-text");
  const radarControl = document.querySelector('.radar-control-floating');
  const containerElement = document.querySelector('.discover-fullscreen-container');
  const fabCenterMap = document.getElementById("fab-center-map");
  const toggleVisibilityBtn = document.getElementById("toggle-visibility-btn");
  const fabLiveTracking = document.getElementById("fab-live-tracking");
  initProfileSheetAndPinCard();

  // SLIDER DE RAIO
  if (rangeSlider && rangeValueText) {
    const updateSliderVisuals = (val) => {
      rangeValueText.textContent = val;
      const max = rangeSlider.max || 300;
      const percent = (val / max) * 100;
      // Trilho: preenchido (de baixo até o polegar) com --radar-fill, o resto com --radar-rest
      rangeSlider.style.backgroundImage = `linear-gradient(to right, var(--radar-fill) 0%, var(--radar-fill) ${percent}%, var(--radar-rest) ${percent}%, var(--radar-rest) 100%)`;
      updateRadarVisuals();
    };

    rangeSlider.value = currentRangeMeters;
    updateSliderVisuals(currentRangeMeters);
    
    rangeSlider.addEventListener("input", (e) => {
      const val = parseInt(e.target.value, 10);
      currentRangeMeters = val;
      updateSliderVisuals(val);
      filterMarkersByRange();
    });
    
    rangeSlider.addEventListener("change", () => {
      localStorage.setItem(STORAGE_KEYS.RANGE, currentRangeMeters);
      if (fixedUserLat && fixedUserLng) {
        loadNearbyUsers(fixedUserLat, fixedUserLng, currentRangeMeters, currentGenderFilter);
      }
    });
  }

  // Radar control é fixo — posicionado pelo CSS, sem drag JS.

  // FILTRO GÊNERO — controle segmentado (partial users/_gender_filter + Stimulus
  // gender-filter). O Stimulus dispara "gm:gender-changed" no document com a chave
  // canônica (all/male/female/non-binary); aqui limpamos os marcadores e refazemos
  // o fetch. Reset por visita: o módulo JS sobrevive a navegações Turbo, então sem
  // isto um filtro escolhido antes de sair da tela "vazaria" para a próxima entrada.
  currentGenderFilter = "all";

  // Guarda contra listener duplicado — este setup roda a cada turbo:load.
  if (window._gmGenderHandler) {
    document.removeEventListener("gm:gender-changed", window._gmGenderHandler);
  }
  window._gmGenderHandler = (event) => {
    const key = event.detail?.key || "all";
    if (key === currentGenderFilter) return;
    currentGenderFilter = key;

    const state = GENDER_STATES.find(s => s.key === key) || GENDER_STATES[0];
    showGenderHUD(state);

    // Limpa marcadores stale imediatamente — evita desalinhamento visual enquanto
    // o novo fetch não chega. O fetch cancelará qualquer request anterior.
    Object.values(mapboxUserMarkers).forEach(m => m.remove());
    mapboxUserMarkers = {};
    mapboxMarkerDistances = {};
    mapboxUserData = {};
    renderNearbySheet([]);

    if (fixedUserLat && fixedUserLng) {
      loadNearbyUsers(fixedUserLat, fixedUserLng, currentRangeMeters, currentGenderFilter);
    }
  };
  document.addEventListener("gm:gender-changed", window._gmGenderHandler);

  // BOTTOM SHEET
  const bottomSheet = document.querySelector(".users-bottom-sheet");
  const handle = document.querySelector(".bottom-sheet-handle");
  // Só uma das duas cópias deste arquivo liga a alça (senão um toque abre e já fecha)
  if (bottomSheet && handle && !handle.dataset.nbWired) {
    handle.dataset.nbWired = "1";
    let startY = 0; let startHeight = 0; let isDraggingSheet = false;
    let startVh = 0;
    const SNAP_MIN = 25; const SNAP_MAX = NEARBY_SHEET_MAX_VH; const SNAP_THRESHOLD = 50;
    let dragMoved = false;
    const onDragStart = (e) => {
      isDraggingSheet = true;
      bottomSheet.classList.add("dragging");
      startY = e.touches ? e.touches[0].clientY : e.clientY;
      startHeight = bottomSheet.getBoundingClientRect().height;
      startVh = (startHeight / window.innerHeight) * 100;
      dragMoved = false;
    };
    const onDragMove = (e) => {
      if (!isDraggingSheet) return;
      e.preventDefault();
      const currentY = e.touches ? e.touches[0].clientY : e.clientY;
      const deltaY = startY - currentY;
      if (Math.abs(deltaY) > 6) dragMoved = true;
      let newHeight = startHeight + deltaY;
      const minH = window.innerHeight * (SNAP_MIN / 100);
      const maxH = window.innerHeight * (SNAP_MAX / 100);
      if (newHeight < minH) newHeight = minH + (newHeight - minH) * 0.2;
      if (newHeight > maxH) newHeight = maxH + (newHeight - maxH) * 0.2;
      bottomSheet.style.height = `${newHeight}px`;
    };
    const onDragEnd = () => {
      if (!isDraggingSheet) return;
      isDraggingSheet = false;
      bottomSheet.classList.remove("dragging");
      const currentHeight = bottomSheet.getBoundingClientRect().height;
      const viewportHeight = window.innerHeight;
      const currentVh = (currentHeight / viewportHeight) * 100;
      // Toque na alça (sem arrastar) abre/fecha
      if (!dragMoved) return setNearbySheetExpanded(!bottomSheet.classList.contains("is-expanded"));
      setNearbySheetExpanded(currentVh > 40);
    };
    handle.addEventListener("mousedown", onDragStart);
    handle.addEventListener("touchstart", onDragStart, { passive: false });
    window.addEventListener("mousemove", onDragMove);
    window.addEventListener("touchmove", onDragMove, { passive: false });
    window.addEventListener("mouseup", onDragEnd);
    window.addEventListener("touchend", onDragEnd);
    handle.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") { e.preventDefault(); setNearbySheetExpanded(!bottomSheet.classList.contains("is-expanded")); }
    });
  }
  initNearbyChips();
  syncNearbyNavInset();

  // BOTÃO CENTRALIZAR MAPA — reset para visão 2D de navegação
  if (fabCenterMap) {
    fabCenterMap.addEventListener("click", () => {
      closeCinematicPopup();
      // fixedUserLat/Lng são sempre válidos quando o mapa está visível (reveal só ocorre após coords)
      if (fixedUserLat && fixedUserLng) {
        map.flyTo({ center: [fixedUserLng, fixedUserLat], zoom: 14, pitch: 0, bearing: 0, essential: true });
      }
    });
  }

  // MODO TEMPO REAL (FOLLOW ME)
  // Callback reutilizado tanto na inicialização automática quanto no click manual
  const trackingCallback = (newLat, newLng) => {
    // O mapa abriu na posição salva (o GPS demorou) ou a pessoa andou bastante:
    // leva a câmera até a posição real e refaz a busca na hora
    const movedMeters = (fixedUserLat && fixedUserLng)
      ? distanceMeters(fixedUserLat, fixedUserLng, newLat, newLng)
      : Infinity;
    const recenter = locationSource !== "gps" || movedMeters > RECENTER_AFTER_METERS;

    fixedUserLat = newLat;
    fixedUserLng = newLng;
    locationSource = "gps";
    window.presenceSetLocation?.(newLat, newLng);
    updateRadarVisuals();

    if (recenter) {
      // Com a prévia de um pin aberta a câmera não se mexe sozinha
      if (!isCinematicMode) map.easeTo({ center: [newLng, newLat], duration: 900 });
      lastUserFetchTime = Date.now();
      loadNearbyUsers(newLat, newLng, currentRangeMeters, currentGenderFilter);
      return;
    }

    const now = Date.now();
    if (now - lastUserFetchTime > FETCH_COOLDOWN_MS) {
      lastUserFetchTime = now;
      // /users/nearby already updates location in the DB + broadcasts; presence.js
      // handles the background heartbeat — no need to call update_location separately.
      loadNearbyUsers(newLat, newLng, currentRangeMeters, currentGenderFilter);
    }
  };

  if (fabLiveTracking) {
    fabLiveTracking.addEventListener("click", async () => {
      if (fabLiveTracking._saving) return;
      fabLiveTracking._saving = true;
      try {
        if (isCurrentlyTracking()) {
          // Só avisa "não está mais visível" depois que o servidor tirou mesmo do mapa
          if (await saveLocationSharing('off') === null) {
            showMapToast({ icon: "navOff", tone: "sand", title: "Não deu para desligar",
                           text: "Você continua visível. Verifique a conexão e tente de novo." });
            return;
          }
          window.presenceSetLocation?.(null, null); // para o envio a cada 30 s (presence.js)
        } else if (locationConsent() === 'undecided') {
          if (!locationAllowed(await firstLocationDecision())) return;
        } else if (!locationAllowed()) {
          if (!locationAllowed(await saveLocationSharing('allow'))) return;
          if (shouldAskBackground() && !locationAllowed(await askLocationConsent())) return;
        }
      } finally {
        fabLiveTracking._saving = false;
      }
      // O segundo plano nativo (iPhone/Android) só liga com autorização registrada
      const isNowTracking = toggleLiveTracking(map, fabLiveTracking, trackingCallback,
                                               { background: backgroundAllowed() });
      fabLiveTracking.classList.toggle("is-off", !isNowTracking);
      showMapToast(isNowTracking ? MAP_TOASTS.trackingOn : MAP_TOASTS.trackingOff);
    });
  }

  // MODO INVISÍVEL
  if (toggleVisibilityBtn) {
    const eyeOpen = toggleVisibilityBtn.querySelector(".eye-open");
    const eyeClosed = toggleVisibilityBtn.querySelector(".eye-closed");

    const updateVisibilityUI = (isInvisible) => {
      isUserInvisible = isInvisible;
      if (isInvisible) {
        toggleVisibilityBtn.classList.add("active");
        toggleVisibilityBtn.classList.add("invisible-mode");
        if (eyeOpen) eyeOpen.classList.add("hidden");
        if (eyeClosed) eyeClosed.classList.remove("hidden");
      } else {
        toggleVisibilityBtn.classList.remove("active");
        toggleVisibilityBtn.classList.remove("invisible-mode");
        if (eyeOpen) eyeOpen.classList.remove("hidden");
        if (eyeClosed) eyeClosed.classList.add("hidden");
      }
    };

    const userData = document.getElementById('current-user-data');
    const initialInvisible = userData ? (userData.dataset.invisible === 'true') : false;
    updateVisibilityUI(initialInvisible);

    // "Ver Gold" do aviso: abre o mesmo modal de upgrade de antes
    const openInvisibleUpgrade = () => openUpgradeModal("invisible");

    // Imediato: o botão (e o "hiddenFromOthers" do próprio mapa) muda NO CLIQUE; o
    // servidor é avisado em seguida com o estado desejado — e, ao ficar visível, com a
    // posição atual, para reaparecer na hora para quem está perto (UsersController
    // #toggle_visibility). Se o servidor recusar, volta ao último estado confirmado.
    // Cliques rápidos: um pedido por vez, sempre com o último estado escolhido.
    const canInvisible = !userData || userData.dataset.canInvisible !== "false";
    let confirmedInvisible = initialInvisible;
    let wantedInvisible = initialInvisible;
    let syncing = false;

    const applyInvisible = (isInvisible) => {
      updateVisibilityUI(isInvisible);
      if (userData) userData.dataset.invisible = String(isInvisible);
    };

    const syncInvisible = async () => {
      if (syncing) return;
      syncing = true;
      const target = wantedInvisible;

      try {
        const token = document.querySelector('meta[name="csrf-token"]').content;
        const body = { invisible: target };
        if (!target && fixedUserLat && fixedUserLng) {
          body.latitude = fixedUserLat;
          body.longitude = fixedUserLng;
        }
        const response = await fetch('/users/toggle_visibility', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'Accept': 'application/json', 'X-CSRF-Token': token },
          body: JSON.stringify(body)
        });

        if (response.status === 403) {
          wantedInvisible = confirmedInvisible;
          applyInvisible(confirmedInvisible);
          showMapToast({ ...MAP_TOASTS.goldOnly, action: { label: "Ver Gold", onClick: openInvisibleUpgrade } });
          pingFab(toggleVisibilityBtn, MAP_TOASTS.goldOnly.duration);
          return;
        }
        if (!response.ok) throw new Error(`HTTP ${response.status}`);

        const data = await response.json();
        confirmedInvisible = data.invisible;
      } catch (error) {
        console.error("Erro ao alternar visibilidade:", error);
        // Não salvou: a tela volta ao que vale de verdade
        wantedInvisible = confirmedInvisible;
        applyInvisible(confirmedInvisible);
        showMapToast({ icon: "eye", tone: "sand", title: "Não deu para mudar o modo oculto", text: "Verifique a conexão e tente de novo." });
      } finally {
        syncing = false;
        // Clicou de novo enquanto salvava: manda o último estado escolhido
        if (wantedInvisible !== confirmedInvisible) syncInvisible();
      }
    };

    toggleVisibilityBtn.addEventListener("click", () => {
      pingFab(toggleVisibilityBtn);

      // Sem Gold: o aviso aparece na hora, sem ir ao servidor
      if (!canInvisible) {
        showMapToast({ ...MAP_TOASTS.goldOnly, action: { label: "Ver Gold", onClick: openInvisibleUpgrade } });
        pingFab(toggleVisibilityBtn, MAP_TOASTS.goldOnly.duration);
        return;
      }

      wantedInvisible = !wantedInvisible;
      applyInvisible(wantedInvisible);
      showMapToast(wantedInvisible ? MAP_TOASTS.hiddenOn : MAP_TOASTS.hiddenOff);
      syncInvisible();
    });
  }

  // Liga o rastreamento ao abrir o mapa — só depois da autorização (folha de
  // localização). Sem ela, o mapa abre sem a sua posição e o app continua usável.
  const decision = window._locationDecision || Promise.resolve(locationConsent());
  decision.then((state) => setTimeout(() => {
    if (!fabLiveTracking) return;
    if (locationAllowed(state)) {
      startLiveTracking(map, fabLiveTracking, trackingCallback, { background: backgroundAllowed(state) });
      fabLiveTracking.classList.remove("is-off");
      showMapToast(MAP_TOASTS.trackingOn);
    } else {
      fabLiveTracking.classList.add("is-off");
      showMapToast({
        icon: "navOff", tone: "sand", title: "Localização desligada",
        text: "Você não aparece no mapa. Ative para ver quem está perto.", duration: 8000,
        action: { label: "Ativar", onClick: () => fabLiveTracking.click() }
      });
    }
  }, 1000));

  if (hiddenRefreshInterval) clearInterval(hiddenRefreshInterval);
  hiddenRefreshInterval = setInterval(() => {
    if (!map || !window._mapIsReady || document.visibilityState !== "visible") return;
    // Para todos (não só quem está oculto): tira quem parou de mandar posição, mesmo com
    // este aparelho parado. Com a prévia de um pin aberta, espera.
    if (isCinematicMode || !fixedUserLat || !fixedUserLng) return;
    if (Date.now() - lastUserFetchTime <= FETCH_COOLDOWN_MS) return;
    lastUserFetchTime = Date.now();
    loadNearbyUsers(fixedUserLat, fixedUserLng, currentRangeMeters, currentGenderFilter);
  }, HIDDEN_REFRESH_MS);

  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState !== "visible") return;
    if (!("geolocation" in navigator)) return;
    if (!locationAllowed()) return; // sem autorização, sem GPS
    navigator.geolocation.getCurrentPosition(
      (position) => {
        fixedUserLat = position.coords.latitude;
        fixedUserLng = position.coords.longitude;
        window.presenceSetLocation?.(fixedUserLat, fixedUserLng);
        updateRadarVisuals();
        const now = Date.now();
        if (now - lastUserFetchTime > FETCH_COOLDOWN_MS) {
          lastUserFetchTime = now;
          loadNearbyUsers(fixedUserLat, fixedUserLng, currentRangeMeters, currentGenderFilter);
        }
      },
      (error) => { console.warn("⚠️ Localização após desbloqueio:", error.message); },
      // maximumAge: 30000 → aceita posição de até 30s atrás.
      // Evita falha imediata enquanto o GPS aquece após desbloqueio do ecrã.
      // timeout: 15000 → aguarda até 15s por um fix fresco antes de usar posição em cache.
      { enableHighAccuracy: true, maximumAge: 30000, timeout: 15000 }
    );
  });

  const style = document.createElement("style");
  style.textContent = `
    .user-location-marker { position: relative; width: 40px; height: 40px; }
    .user-location-dot { width: 12px; height: 12px; background: #ccc099; border-radius: 50%; border: 2px solid #fff; position: relative; z-index: 10; top: 14px; left: 14px; }
    .user-location-pulse { position: absolute; width: 40px; height: 40px; border-radius: 50%; border: 3px solid rgba(212, 175, 55, 0.85); animation: pulse 0.9s ease-out infinite; }
    @keyframes pulse { 0% { transform: scale(0.6); opacity: 1; } 100% { transform: scale(1.35); opacity: 0; } }
    .loading-skeleton { display: flex; gap: 10px; padding: 10px; background: #252527; border-radius: 8px; margin-bottom: 5px; }
    .skeleton-avatar { width: 40px; height: 40px; background: #444; border-radius: 50%; }
    .skeleton-text { flex: 1; display: flex; flex-direction: column; gap: 5px; justify-content: center; }
    .skeleton-line { height: 10px; background: #444; border-radius: 4px; width: 80%; }
    .premium-marker { width: 46px; height: 46px; border-radius: 50%; border: 3px solid #22c55e; box-shadow: 0 0 0 0 rgba(34,197,94,0.5), 0 4px 15px rgba(0,0,0,0.15); overflow: hidden; cursor: pointer; pointer-events: auto; position: relative; z-index: 10; transition: opacity 0.25s ease; will-change: transform; animation: markerPulse 2s ease-out infinite; }
    .premium-marker:hover { transform: scale(1.1); animation-play-state: paused; }
    .premium-marker-img { width: 100%; height: 100%; object-fit: cover; display: block; pointer-events: none; }
    @keyframes markerPulse { 0% { box-shadow: 0 0 0 0 rgba(34,197,94,0.6), 0 4px 15px rgba(0,0,0,0.15); } 70% { box-shadow: 0 0 0 12px rgba(34,197,94,0), 0 4px 15px rgba(0,0,0,0.15); } 100% { box-shadow: 0 0 0 0 rgba(34,197,94,0), 0 4px 15px rgba(0,0,0,0.15); } }
    .mapboxgl-marker { pointer-events: auto !important; }
    body.cinematic-mode .premium-marker { box-shadow: none !important; animation-play-state: paused !important; border-color: rgba(34,197,94,0.4) !important; }
  `;
  document.head.appendChild(style);
});