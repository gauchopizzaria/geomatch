// Itens 2 e 6 do painel do ADM 2: ao abrir, conta ao servidor o aparelho, a versão do
// app e a permissão de localização que está valendo no celular (POST /app/estado), e
// mostra o aviso de atualização que o servidor devolver:
//   "soft"     → aviso leve, dá para fechar (não volta para a mesma versão)
//   "required" → aviso obrigatório, só para defeito grave ou segurança
//
// O que cada app nativo pode expor (qualquer um basta; sem nada, vai "unknown"):
//   window.GeoMatchNative = { version: "2.4.1", locationPermission: "always" | "when_in_use" | "denied" }
//   Android: window.Android.getAppVersion() e window.Android.getLocationPermission()
//   User-Agent com "GeoMatch-Android/2.4.1" ou "GeoMatch-iOS/2.4.1"
import { currentPlatform } from "./live_location"

const ONCE_KEY = "gm_app_state_sent"
const SOFT_KEY = "gm_update_soft_dismissed"

function nativeInfo() {
  const info = window.GeoMatchNative || {}
  let version = info.version || null
  let permission = info.locationPermission || null
  try {
    if (!version && window.Android?.getAppVersion) version = window.Android.getAppVersion()
    if (!permission && window.Android?.getLocationPermission) permission = window.Android.getLocationPermission()
  } catch (_) { /* app antigo sem os métodos */ }
  if (!version) {
    const m = navigator.userAgent.match(/GeoMatch[-_ ]?(?:iOS|Android|App)?\/(\d+(?:\.\d+){0,3})/i)
    if (m) version = m[1]
  }
  return { version, permission }
}

async function webPermission() {
  try {
    if (!navigator.permissions?.query) return "unknown"
    const st = await navigator.permissions.query({ name: "geolocation" })
    return { granted: "when_in_use", denied: "denied", prompt: "prompt" }[st.state] || "unknown"
  } catch (_) {
    return "unknown"
  }
}

function showNotice(notice) {
  if (!notice || document.getElementById("gm-update")) return
  if (notice.level === "soft" && localStorage.getItem(SOFT_KEY) === String(notice.latest_version || "")) return

  const required = notice.level === "required"
  const box = document.createElement("div")
  box.id = "gm-update"
  box.className = `gm-update${required ? " gm-update--required" : ""}`
  box.setAttribute("role", "dialog")
  box.setAttribute("aria-modal", required ? "true" : "false")
  box.innerHTML = `
    <div class="gm-update__card">
      <h2 class="gm-update__title">${required ? "Atualize o GeoMatch" : "Versão nova do GeoMatch"}</h2>
      <p class="gm-update__text"></p>
      <a class="gm-update__primary" target="_blank" rel="noopener">Atualizar agora</a>
      ${required ? "" : '<button type="button" class="gm-update__later">Agora não</button>'}
    </div>`
  box.querySelector(".gm-update__text").textContent = notice.message || ""
  box.querySelector(".gm-update__primary").href = notice.store_url || "/"
  box.querySelector(".gm-update__later")?.addEventListener("click", () => {
    localStorage.setItem(SOFT_KEY, String(notice.latest_version || ""))
    box.remove()
  })
  document.body.appendChild(box)
}

async function reportAppState() {
  const platform = currentPlatform()
  const key = `${ONCE_KEY}:${new Date().toDateString()}`
  if (sessionStorage.getItem(key)) {
    const cached = sessionStorage.getItem(`${key}:notice`)
    if (cached) showNotice(JSON.parse(cached))
    return
  }

  const native = nativeInfo()
  const permission = native.permission || (platform === "web" ? await webPermission() : "unknown")
  const token = document.querySelector('meta[name="csrf-token"]')?.content
  try {
    const response = await fetch("/app/estado", {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": token || "" },
      body: JSON.stringify({ platform, version: native.version, permission })
    })
    if (!response.ok) return
    const data = await response.json()
    sessionStorage.setItem(key, "1")
    if (data.notice) {
      sessionStorage.setItem(`${key}:notice`, JSON.stringify(data.notice))
      showNotice(data.notice)
    }
  } catch (_) { /* sem rede: tenta na próxima tela */ }
}

document.addEventListener("turbo:load", reportAppState)
