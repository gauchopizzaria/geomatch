let watchId = null;
let isTracking = false;
let lastLat = null;
let lastLng = null;
let nativeLocationCallback = null;

// Deslocamento mínimo real (metros) para propagar uma atualização de posição.
// Filtra o ruído inerente do GPS — o celular parado reporta variações de 1-4m continuamente.
const MIN_MOVE_METERS = 5;

function haversineMeters(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const φ1 = lat1 * Math.PI / 180;
  const φ2 = lat2 * Math.PI / 180;
  const Δφ = (lat2 - lat1) * Math.PI / 180;
  const Δλ = (lng2 - lng1) * Math.PI / 180;
  const a = Math.sin(Δφ / 2) ** 2 + Math.cos(φ1) * Math.cos(φ2) * Math.sin(Δλ / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// Rastreio em segundo plano (iPhone/Android): options.background vem de
// backgroundTrackingAllowed. Sem ele, só o GPS do navegador com o app aberto (watchPosition).

// Inicia rastreamento direto — sempre liga, independente do estado anterior.
export function startLiveTracking(map, buttonElement, onLocationChange, options = {}) {
  if (watchId !== null) {
    navigator.geolocation.clearWatch(watchId);
    watchId = null;
  }
  isTracking = false;
  lastLat = null;
  lastLng = null;
  startTracking(buttonElement, onLocationChange, options);
}

// Alterna entre ligado/desligado — usar no evento de click do botão.
export function toggleLiveTracking(map, buttonElement, onLocationChange, options = {}) {
  if (isTracking) {
    stopTracking(buttonElement);
    return false;
  } else {
    startTracking(buttonElement, onLocationChange, options);
    return true;
  }
}

// De qual aparelho é este acesso (o logout remove só os tokens dele)
export function currentPlatform() {
  if (window.webkit?.messageHandlers?.locationHandler) return "ios";
  if (window.Android) return "android";
  return "web";
}

// O rastreio nativo pode seguir em segundo plano?
//   - "background": autorização registrada (folha do Android ou Privacidade)
//   - iPhone sem resposta registrada: vale a permissão do sistema ("Durante o uso" já
//     permite continuar em segundo plano). Quem recusou ou retirou continua sem.
export function backgroundTrackingAllowed(state, undecided) {
  return state === 'background' ||
    (state === 'foreground' && undecided && currentPlatform() === 'ios');
}

// Para o rastreio dos apps nativos (logout, localização desligada, segundo plano
// retirado). Pode ser chamado mesmo se nada estiver rodando.
export function stopNativeTracking() {
  if (window.webkit?.messageHandlers?.locationHandler) {
    window.webkit.messageHandlers.locationHandler.postMessage({ action: 'stopTracking' });
  }
  if (window.Android?.pararRastreioSegundoPlano) {
    window.Android.pararRastreioSegundoPlano();
  }
}

// Liga o rastreio em segundo plano dos apps nativos (só com autorização registrada)
function startNativeBackground() {
  // === BLOCO iOS ===
  // Envia o token JWT para o Swift fazer POST direto em background (Authorization: Bearer).
  if (window.webkit?.messageHandlers?.locationHandler) {
    const apiToken = document.querySelector('meta[name="api-token"]')?.content ?? '';
    window.webkit.messageHandlers.locationHandler.postMessage({ action: 'startTracking', apiToken: apiToken });
  }

  // === BLOCO Android ===
  if (window.Android?.iniciarRastreioSegundoPlano) {
    const apiToken = document.querySelector('meta[name="api-token"]')?.content ?? '';
    const userId = document.querySelector('meta[name="current-user-id"]')?.content ?? '';
    window.Android.iniciarRastreioSegundoPlano(userId, apiToken);
  }
}

// Limpa estado do GPS sem efeitos colaterais de UI — usar no turbo:before-cache.
export function resetTracking(buttonElement) {
  if (watchId !== null) {
    navigator.geolocation.clearWatch(watchId);
    watchId = null;
  }
  isTracking = false;
  lastLat = null;
  lastLng = null;
  if (buttonElement) buttonElement.classList.remove("active-tracking");
}

// map não é mais usado internamente — parâmetro mantido nos exports para compatibilidade
function startTracking(buttonElement, onLocationChange, options = {}) {
  if (!("geolocation" in navigator)) {
    alert("Geolocalização não suportada pelo seu navegador.");
    return;
  }

  isTracking = true;
  nativeLocationCallback = onLocationChange || null;
  if (buttonElement) buttonElement.classList.add("active-tracking");

  if (options.background) startNativeBackground();

  watchId = navigator.geolocation.watchPosition(
    (position) => {
      const lat = position.coords.latitude;
      const lng = position.coords.longitude;

      // Filtra ruído GPS: ignora posições que não representam deslocamento real.
      // Primeiro fix sempre passa (lastLat === null) para inicializar a posição.
      if (lastLat !== null) {
        const dist = haversineMeters(lastLat, lastLng, lat, lng);
        if (dist < MIN_MOVE_METERS) return;
        console.log(`🚶 Movimento real detectado: ${dist.toFixed(1)}m`);
      } else {
        console.log("📍 Posição inicial fixada");
      }

      lastLat = lat;
      lastLng = lng;

      if (onLocationChange) onLocationChange(lat, lng);
    },
    (error) => {
      // PERMISSION_DENIED (1): utilizador negou acesso — para o rastreamento definitivamente.
      // POSITION_UNAVAILABLE (2) e TIMEOUT (3): condições temporárias (ecrã bloqueado,
      // GPS a aquecer, app em segundo plano) — apenas regista e continua.
      // O watchPosition continuará a receber posições assim que o GPS recuperar.
      if (error.code === 1) {
        console.warn("⚠️ GPS: permissão negada — a parar rastreamento.");
        stopTracking(buttonElement);
      } else {
        console.warn(`⚠️ GPS temporariamente indisponível (código ${error.code}): ${error.message} — a aguardar recuperação.`);
      }
    },
    {
      enableHighAccuracy: true,
      maximumAge: 10000, // aceita posição de até 10s atrás — reduz chamadas redundantes ao GPS
      timeout:    30000  // 30s para acomodar GPS a arrancar após desbloqueio do ecrã ou volta ao primeiro plano
    }
  );
}

function stopTracking(buttonElement) {
  if (watchId !== null) {
    navigator.geolocation.clearWatch(watchId);
    watchId = null;
  }
  isTracking = false;
  lastLat = null;
  lastLng = null;
  nativeLocationCallback = null;
  if (buttonElement) buttonElement.classList.remove("active-tracking");

  stopNativeTracking();
}

export function isCurrentlyTracking() {
  return isTracking;
}

// Ponte nativa iOS (Swift → JS): chamada pela WebView quando o app envia posição em background.
// Aplica o mesmo filtro de ruído do watchPosition para evitar updates desnecessários.
window.handleNativeLocationUpdate = (latitude, longitude) => {
  const lat = parseFloat(latitude);
  const lng = parseFloat(longitude);
  if (isNaN(lat) || isNaN(lng)) return;

  if (lastLat !== null) {
    const dist = haversineMeters(lastLat, lastLng, lat, lng);
    if (dist < MIN_MOVE_METERS) return;
    console.log(`🌐 [iOS Native] Movimento: ${dist.toFixed(1)}m`);
  } else {
    console.log("🌐 [iOS Native] Posição inicial recebida");
  }

  lastLat = lat;
  lastLng = lng;

  if (nativeLocationCallback) nativeLocationCallback(lat, lng);

  const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content;
  fetch('/users/update_location', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-CSRF-Token': csrfToken || ''
    },
    body: JSON.stringify({ latitude: lat, longitude: lng })
  }).catch(err => console.warn('⚠️ [iOS Native] Falha ao enviar localização:', err));
};

// Ponte nativa Android (Kotlin → JS): chamada pelo WebView quando o serviço de segundo plano envia posição.
// Aplica o mesmo filtro de ruído do watchPosition para evitar updates desnecessários.
window.handleAndroidLocationUpdate = (latitude, longitude) => {
  const lat = parseFloat(latitude);
  const lng = parseFloat(longitude);
  if (isNaN(lat) || isNaN(lng)) return;

  if (lastLat !== null) {
    const dist = haversineMeters(lastLat, lastLng, lat, lng);
    if (dist < MIN_MOVE_METERS) return;
    console.log(`🌐 [Android Native] Movimento: ${dist.toFixed(1)}m`);
  } else {
    console.log("🌐 [Android Native] Posição inicial recebida");
  }

  lastLat = lat;
  lastLng = lng;

  if (nativeLocationCallback) nativeLocationCallback(lat, lng);

  const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content;
  fetch('/users/update_location', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-CSRF-Token': csrfToken || ''
    },
    body: JSON.stringify({ latitude: lat, longitude: lng })
  }).catch(err => console.warn('⚠️ [Android Native] Falha ao enviar localização:', err));
};
