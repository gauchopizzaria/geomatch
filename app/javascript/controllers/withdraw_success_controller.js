import { Controller } from "@hotwired/stimulus"

// Aviso "Saque a caminho!" na Carteira (app/views/pages/_withdraw_success.html.erb).
// Tira ?saque=solicitado da URL ao abrir (recarregar não reabre) e fecha pelo X,
// tocando fora do cartão ou com Esc.
export default class extends Controller {
  static targets = ["card"]

  connect() {
    document.documentElement.classList.add("wl-sheet-locked")
    navigator.vibrate?.(30)

    const url = new URL(window.location.href)
    if (url.searchParams.has("saque")) {
      url.searchParams.delete("saque")
      url.searchParams.delete("id")
      window.history.replaceState(window.history.state, "", url.pathname + url.search + url.hash)
    }
  }

  disconnect() {
    document.documentElement.classList.remove("wl-sheet-locked")
  }

  closeOnBackdrop(event) {
    if (!this.cardTarget.contains(event.target)) this.close()
  }

  close() {
    if (this.closing) return
    this.closing = true
    this.element.classList.add("is-closing")
    setTimeout(() => this.element.remove(), 220)
  }
}
