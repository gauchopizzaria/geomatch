import BottomSheetController from "./bottom_sheet_controller"
import { showToast } from "../show_toast"
import { stopNativeTracking, currentPlatform } from "../live_location"

// "Sair da sua conta?" — folha inferior de Meu Perfil (base: bottom_sheet_controller.js).
// "Sair" faz DELETE da sessão (Users::SessionsController#destroy responde JSON) e
// recarrega: sem login, a página manda para a entrada.
export default class extends BottomSheetController {
  static targets = ["leave"] // + backdrop, sheet, stay (herdados)
  static values = { url: String }

  async logout() {
    if (this.busy) return
    this.busy = true
    this.leaveTarget.disabled = true
    this.leaveTarget.textContent = "Saindo..."

    try {
      // Antes de sair: para o rastreio nativo e cancela o Web Push deste navegador.
      // O servidor remove só os tokens de notificação deste aparelho (platform/endpoint).
      stopNativeTracking()
      const endpoint = await this.unsubscribeWebPush()
      const response = await fetch(this.urlValue, {
        method: "DELETE",
        headers: {
          "Accept": "application/json",
          "Content-Type": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
        },
        body: JSON.stringify({ platform: currentPlatform(), endpoint })
      })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)
      window.location.reload()
    } catch (error) {
      console.error("[GeoMatch] Erro ao sair:", error)
      this.busy = false
      this.leaveTarget.disabled = false
      this.leaveTarget.textContent = "Sair"
      showToast("Não deu para sair agora. Verifique a conexão e tente de novo.", true)
    }
  }

  async unsubscribeWebPush() {
    try {
      const registration = await navigator.serviceWorker?.getRegistration()
      const subscription = await registration?.pushManager?.getSubscription()
      if (!subscription) return null
      const endpoint = subscription.endpoint
      await subscription.unsubscribe()
      return endpoint
    } catch (_error) {
      return null
    }
  }
}
