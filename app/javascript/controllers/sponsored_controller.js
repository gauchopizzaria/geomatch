import { Controller } from "@hotwired/stimulus"

// Anúncio no Início e nos Mimos (item 17 do painel do ADM 2 — app/views/ads).
// - Conta que apareceu quando a imagem/vídeo carrega (POST /anuncios/:id/visto).
// - Imagem que não carrega (erro ou 8 s) tira o anúncio na hora: no Início aparece a pessoa
//   seguinte, nos Mimos a seção some. Nunca fica um espaço vazio.
// - Vídeo só sai se der erro. Se demorar (vídeo grande, internet lenta) ou se o celular não
//   deixar tocar sozinho (app do iPhone, modo economia), o anúncio fica com a capa e o botão
//   de play — antes ele sumia depois de 8 s e a pessoa nem via.
// - Início: "Pular" só libera depois de skipSeconds; até lá o número da contagem fica no lugar
//   da seta (documento "Lógica dos anúncios", item 1).
// - Toques nos botões: só contam (POST /anuncios/:id/toque); o link abre fora do app.
// - "Mandar p/ Fulano" (Mimos): manda o anúncio na conversa (POST /anuncios/:id/mandar).
const LOAD_TIMEOUT_MS = 8000

export default class extends Controller {
  static targets = ["media", "skip", "skipLabel", "skipCount"]
  static values = { seenUrl: String, clickUrl: String, shareUrl: String, receiverId: String,
                    skipSeconds: { type: Number, default: 5 }, hasMedia: Boolean }

  connect() {
    this.done = false
    if (!this.hasMediaValue || !this.hasMediaTarget) return this.failed()

    const media = this.mediaTarget
    const video = media.tagName === "VIDEO"
    const ready = video ? media.readyState >= 2 : (media.complete && media.naturalWidth > 0)
    if (ready) this.loaded()
    else this.timer = setTimeout(() => (video ? this.showPlayable() : this.failed()), LOAD_TIMEOUT_MS)
  }

  // Vídeo que ainda não abriu: mostra com a capa e os controles para a pessoa tocar
  showPlayable() {
    if (this.seen || this.done) return
    this.mediaTarget.controls = true
    this.loaded()
  }

  disconnect() {
    clearTimeout(this.timer)
    clearInterval(this.countdown)
  }

  loaded() {
    if (this.seen) return
    this.seen = true
    clearTimeout(this.timer)
    this.post(this.seenUrlValue)
    const media = this.mediaTarget
    if (media.tagName === "VIDEO") {
      const playing = media.play?.()
      // Celular que não deixa o vídeo tocar sozinho: aparece o botão de play
      if (playing?.catch) playing.catch(() => { media.controls = true })
    }
    this.startCountdown()
  }

  failed() {
    if (this.seen) return
    clearTimeout(this.timer)
    this.dismiss()
  }

  startCountdown() {
    if (!this.hasSkipTarget) return
    let left = Math.max(0, this.skipSecondsValue)
    const paint = () => {
      if (left <= 0) {
        clearInterval(this.countdown)
        this.skipTarget.removeAttribute("aria-label")
        this.skipTarget.disabled = false
        this.skipTarget.classList.remove("is-counting")
        this.skipLabelTarget.textContent = "Pular"
        return
      }
      this.skipTarget.disabled = true
      this.skipTarget.classList.add("is-counting")
      if (this.hasSkipCountTarget) this.skipCountTarget.textContent = left
      this.skipTarget.setAttribute("aria-label", `Pular em ${left} segundos`)
      left -= 1
    }
    paint()
    if (left > 0) this.countdown = setInterval(paint, 1000)
  }

  skip() {
    if (this.hasSkipTarget && this.skipTarget.disabled) return
    this.dismiss()
  }

  // Tira o anúncio: no Início mostra a pessoa que estava guardada atrás dele
  dismiss() {
    if (this.done) return
    this.done = true
    const area = this.element.parentElement
    this.element.remove()
    const next = area && area.querySelector("[data-ad-next]")
    if (next) next.hidden = false
  }

  click(event) {
    const button = event.currentTarget.dataset.button
    this.post(this.clickUrlValue, { button })
  }

  async share(event) {
    const btn = event.currentTarget
    if (btn.disabled) return
    btn.disabled = true
    try {
      const res = await fetch(this.shareUrlValue, {
        method: "POST",
        headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": this.csrf() },
        body: JSON.stringify({ receiver_id: this.receiverIdValue })
      })
      const data = await res.json().catch(() => ({}))
      this.toast(res.ok ? data.message : (data.error || "Não deu para mandar agora."))
      if (!res.ok) btn.disabled = false
    } catch (_) {
      btn.disabled = false
      this.toast("Sem conexão. Tente de novo.")
    }
  }

  post(url, extra = {}) {
    if (!url) return
    const body = new FormData()
    body.append("authenticity_token", this.csrf())
    Object.entries(extra).forEach(([k, v]) => body.append(k, v))
    if (navigator.sendBeacon && navigator.sendBeacon(url, body)) return
    fetch(url, { method: "POST", body, keepalive: true, credentials: "same-origin" }).catch(() => {})
  }

  csrf() {
    return document.querySelector('meta[name="csrf-token"]')?.content || ""
  }

  toast(text) {
    if (!text) return
    const el = document.createElement("div")
    el.className = "ad-toast"
    el.setAttribute("role", "status")
    el.textContent = text
    document.body.appendChild(el)
    setTimeout(() => el.remove(), 3200)
  }
}
