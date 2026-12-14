import { Controller } from "@hotwired/stimulus"

// Tela "Pagar com Pix" (/pix/:token — app/views/pix_charges/show.html.erb).
// Copia o código Pix e consulta /pix/:token/status a cada 5s; quando o Inter
// confirma o pagamento, mostra "Pagamento recebido" e leva para o destino.
export default class extends Controller {
  static targets = ["waiting", "paid", "expired", "card", "code", "copyButton", "copyLabel", "statusText"]
  static values = { statusUrl: String, successUrl: String, state: String }

  static POLL_MS = 5000
  static MAX_POLLS = 720 // 1 hora com a tela aberta

  connect() {
    this.polls = 0
    if (this.stateValue === "paid") this.goToSuccess(1800)
    if (this.stateValue === "waiting") this.schedule()
    this.onVisible = () => { if (document.visibilityState === "visible" && this.stateValue === "waiting") this.check() }
    document.addEventListener("visibilitychange", this.onVisible)
  }

  disconnect() {
    clearTimeout(this.timer)
    clearTimeout(this.redirectTimer)
    document.removeEventListener("visibilitychange", this.onVisible)
  }

  schedule() {
    clearTimeout(this.timer)
    if (this.polls >= this.constructor.MAX_POLLS) return
    this.timer = setTimeout(() => this.check(), this.constructor.POLL_MS)
  }

  async check() {
    clearTimeout(this.timer)
    this.polls += 1
    try {
      const response = await fetch(this.statusUrlValue, { headers: { Accept: "application/json" }, credentials: "same-origin" })
      if (response.ok) {
        const data = await response.json()
        if (data.redirect_url) this.successUrlValue = data.redirect_url
        this.show(data.state)
      }
    } catch (_) {
      // sem rede: tenta de novo no próximo ciclo
    }
    if (this.stateValue === "waiting") this.schedule()
  }

  show(state) {
    if (!state || state === "unknown") return
    this.stateValue = state
    this.waitingTarget.hidden = state !== "waiting"
    this.paidTarget.hidden = state !== "paid"
    this.expiredTarget.hidden = state !== "expired"
    if (this.hasCardTarget) this.cardTarget.hidden = state !== "waiting"
    if (state === "paid") {
      navigator.vibrate?.(40)
      this.goToSuccess(1800)
    }
  }

  goToSuccess(delay) {
    clearTimeout(this.redirectTimer)
    this.redirectTimer = setTimeout(() => {
      if (window.Turbo) window.Turbo.visit(this.successUrlValue)
      else window.location.href = this.successUrlValue
    }, delay)
  }

  select() {
    this.codeTarget.select()
  }

  async copy() {
    const code = this.codeTarget.value
    let ok = false
    try {
      await navigator.clipboard.writeText(code)
      ok = true
    } catch (_) {
      // WebView sem a API de área de transferência: seleciona e usa o comando antigo
      this.codeTarget.focus()
      this.codeTarget.select()
      this.codeTarget.setSelectionRange(0, code.length)
      ok = document.execCommand?.("copy") ?? false
    }
    this.copyLabelTarget.textContent = ok ? "Código copiado!" : "Selecione e copie o código acima"
    this.copyButtonTarget.classList.toggle("is-copied", ok)
    clearTimeout(this.copyTimer)
    this.copyTimer = setTimeout(() => {
      this.copyLabelTarget.textContent = "Copiar código Pix"
      this.copyButtonTarget.classList.remove("is-copied")
    }, 2500)
  }
}
