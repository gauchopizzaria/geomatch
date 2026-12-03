// Mantém a tela do celular acesa enquanto grava ou toca uma mensagem de voz.
//
// Por quê: no iPhone o bloqueio automático (30 s por padrão) apaga a tela mesmo com o
// dedo parado no microfone — segurar sem mexer não conta como uso — e, na gravação
// travada, ninguém toca na tela. Com a tela apagada a página vai para o segundo plano e
// a gravação para no meio.
//
//   keepAwake("recording") / allowSleep("recording") — quem pediu solta; a tela só volta
//   a poder apagar quando ninguém mais precisa (gravação e player são independentes).
//
// Camadas, da melhor para a reserva:
//   1. Screen Wake Lock (navigator.wakeLock) — Safari 16.4+, Chrome/Android.
//   2. App iOS: avisa o handler nativo "idleTimerHandler" (UIApplication.isIdleTimerDisabled),
//      que vale mesmo onde o WKWebView não oferece o Wake Lock.
//   3. Reserva: um vídeo mudo de 2 s em loop (public/media/keep-awake.mp4, 2 KB),
//      escondido — enquanto um vídeo toca, o iOS não bloqueia a tela (técnica do NoSleep.js).
// O Wake Lock cai quando a página vai para o segundo plano: volta sozinho ao voltar.

// Arquivo do próprio site (public/media): a CSP (media-src self/https) bloqueia vídeo em data:
const SILENT_MP4 = "/media/keep-awake.mp4"

const holders = new Set()
let sentinel = null
let video = null
let listening = false

export function keepAwake(holder) {
  holders.add(holder)
  listen()
  enable()
}

export function allowSleep(holder) {
  holders.delete(holder)
  if (holders.size === 0) disable()
}

function nativeHandler() {
  return window.webkit?.messageHandlers?.idleTimerHandler || null
}

function enable() {
  try { nativeHandler()?.postMessage({ disabled: true }) } catch (_) { /* app sem o handler */ }

  // O vídeo começa já, dentro do toque (o iOS só deixa dar play num gesto); se o Wake
  // Lock pegar, ele para.
  startVideo()
  requestWakeLock()
}

async function requestWakeLock() {
  if (!("wakeLock" in navigator) || sentinel || document.visibilityState !== "visible") return

  try {
    const lock = await navigator.wakeLock.request("screen")
    if (holders.size === 0) { lock.release().catch(() => {}); return }
    sentinel = lock
    sentinel.addEventListener("release", () => { sentinel = null })
    stopVideo() // o Wake Lock basta
  } catch (_) {
    // Sem permissão / sem suporte (alguns WKWebView): fica o vídeo
  }
}

function disable() {
  try { nativeHandler()?.postMessage({ disabled: false }) } catch (_) { /* app sem o handler */ }
  if (sentinel) {
    sentinel.release().catch(() => {})
    sentinel = null
  }
  stopVideo()
}

function startVideo() {
  if (!video) {
    video = document.createElement("video")
    video.setAttribute("playsinline", "")
    video.setAttribute("muted", "")
    video.setAttribute("aria-hidden", "true")
    video.muted = true
    video.loop = true
    video.src = SILENT_MP4
    Object.assign(video.style, {
      position: "fixed", width: "1px", height: "1px", opacity: "0.01",
      pointerEvents: "none", left: "-10px", bottom: "0"
    })
  }
  if (!video.isConnected) document.body.appendChild(video)
  const playing = video.play()
  if (playing && playing.catch) playing.catch(() => { /* sem gesto: o Wake Lock / app nativo cobrem */ })
}

function stopVideo() {
  if (!video) return
  video.pause()
  video.remove()
}

// Voltou do segundo plano com alguém ainda precisando: pede a tela acesa de novo
function listen() {
  if (listening) return
  listening = true
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible" && holders.size > 0) requestWakeLock()
  })
  document.addEventListener("turbo:before-cache", () => {
    holders.clear()
    disable()
  })
}
