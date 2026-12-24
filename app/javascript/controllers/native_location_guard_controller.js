import { Controller } from "@hotwired/stimulus"
import { stopNativeTracking } from "../live_location"

// Para o rastreio dos apps nativos ao abrir uma tela em que o segundo plano não está
// autorizado (ex.: Privacidade e localização depois de retirar a autorização).
export default class extends Controller {
  connect() {
    stopNativeTracking()
  }
}
