import { Controller } from "@hotwired/stimulus"
import { currentPlatform } from "../live_location"

// Cadastro, etapa 3 — Mapa (users/onboarding_map). A explicação vem antes do pedido
// do sistema: só depois do toque em "Permitir localização" o navegador/celular pergunta.
//   allow → POST choice "allow" (com o app aberto) e pede a permissão do sistema
//   skip  → POST choice "none" (fora do mapa)
// Os dois seguem para o app (nextValue), dê certo ou não. O segundo plano é outra
// autorização, perguntada depois pelo mapa do app nativo (map_3d.js).
export default class extends Controller {
  static targets = ["button"]
  static values = { url: String, next: String }

  async allow(event) {
    event?.preventDefault()
    this.busy(true)
    await this.save("allow")
    // App Android: o pedido do sistema só vem depois da folha do mapa (map_3d.js) —
    // o Google Play exige o aviso de segundo plano antes dele
    if (currentPlatform() !== "android") await this.askSystemPermission()
    this.go()
  }

  async skip() {
    this.busy(true)
    await this.save("none")
    this.go()
  }

  async save(choice) {
    try {
      await fetch(this.urlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Accept": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || ""
        },
        body: JSON.stringify({ choice, source: "signup" })
      })
    } catch (error) {
      console.warn("[GeoMatch] Não deu para salvar a escolha de localização:", error)
    }
  }

  // Abre o pedido do sistema. Resolve sempre: o mapa tenta de novo depois, se precisar.
  askSystemPermission() {
    if (!navigator.geolocation) return Promise.resolve()

    return new Promise((resolve) => {
      const done = () => resolve()
      navigator.geolocation.getCurrentPosition(done, done, { timeout: 15000, maximumAge: 60000 })
      setTimeout(done, 20000)
    })
  }

  go() {
    window.location.assign(this.nextValue)
  }

  busy(on) {
    this.buttonTargets.forEach((button) => { button.disabled = on })
  }
}
