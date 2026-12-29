import { Controller } from "@hotwired/stimulus"
import { siteBeacon } from "../site_beacon"

// Botão "Compartilhar o GeoMatch" do rodapé do site (shared/_site_footer). O link leva a
// marca utm_source=share&utm_medium=<canal>: a visita que chegar por ele conta como
// compartilhamento na tela Visitas. Quem copiar o endereço da barra não é contado.
export default class extends Controller {
  static targets = ["native", "done"]
  static values = { text: { type: String, default: "Olha o GeoMatch: mostra quem está a até 300 metros de você, em tempo real." } }

  connect() {
    if (this.hasNativeTarget && navigator.share) this.nativeTarget.hidden = false
  }

  url(channel) {
    return `${window.location.origin}/?utm_source=share&utm_medium=${channel}`
  }

  whatsapp() {
    siteBeacon("share", { channel: "whatsapp" })
    window.open(`https://wa.me/?text=${encodeURIComponent(`${this.textValue} ${this.url("whatsapp")}`)}`, "_blank", "noopener")
  }

  async copy() {
    siteBeacon("share", { channel: "copy" })
    const link = this.url("copy")
    try {
      await navigator.clipboard.writeText(link)
      this.say("Link copiado.")
    } catch (_) {
      window.prompt("Copie o link:", link)
    }
  }

  async native() {
    siteBeacon("share", { channel: "native" })
    try { await navigator.share({ title: "GeoMatch", text: this.textValue, url: this.url("native") }) } catch (_) { /* cancelou */ }
  }

  say(msg) {
    if (!this.hasDoneTarget) return
    this.doneTarget.textContent = msg
    clearTimeout(this.sayTimer)
    this.sayTimer = setTimeout(() => { this.doneTarget.textContent = "" }, 2500)
  }
}
