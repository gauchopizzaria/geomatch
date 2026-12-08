import BottomSheetController from "./bottom_sheet_controller"

// Folha "Novidade" (shared/_announcement_sheet.html.erb) — aviso em massa do painel admin.
// Abre sozinha com o aviso que a pessoa ainda não viu (value "pending", vindo do servidor)
// e também quando o admin envia com o app aberto: notification_channel.js dispara o evento
// gm:announcement na janela. Fechar (Entendi, tocar fora, arrastar, ou seguir o link)
// grava que viu — a folha não volta. A prévia do admin ("Enviar teste") vem sem id e não
// grava nada.
const OPEN_DELAY_MS = 600 // deixa a tela terminar de montar antes de subir a folha

export default class extends BottomSheetController {
  static targets = ["title", "body", "link"] // + backdrop, sheet, stay (herdados)
  static values = { pending: String }

  connect() {
    const data = this.parse(this.pendingValue)
    if (data) this._openTimer = setTimeout(() => this.show(data), OPEN_DELAY_MS)
  }

  disconnect() {
    clearTimeout(this._openTimer)
    super.disconnect()
  }

  receive(event) {
    if (event.detail) this.show(event.detail)
  }

  show(data) {
    if (!data || !data.title) return
    if (data.id && this.seenIds().has(String(data.id))) return

    this.current = data
    this.titleTarget.textContent = data.title
    this.bodyTarget.textContent = data.body || ""

    if (data.link_url) {
      this.linkTarget.href = data.link_url
      this.linkTarget.textContent = data.link_label || "Ver novidade"
      if (data.external) {
        this.linkTarget.target = "_blank"
        this.linkTarget.rel = "noopener"
      } else {
        this.linkTarget.removeAttribute("target")
        this.linkTarget.removeAttribute("rel")
      }
      this.linkTarget.hidden = false
    } else {
      this.linkTarget.hidden = true
    }

    if (this.backdropTarget.hidden) this.open()
  }

  dismiss() {
    this.close()
  }

  // Seguir o link também conta como visto; o navegador segue o href normalmente
  follow() {
    this.markSeen()
    this.close()
  }

  close() {
    const wasOpen = !this.backdropTarget.hidden
    super.close()
    if (wasOpen) this.markSeen()
  }

  markSeen() {
    const id = this.current?.id
    if (!id) return
    this.current = null
    this.rememberSeen(id)

    fetch(`/novidades/${encodeURIComponent(id)}/visto`, {
      method: "POST",
      keepalive: true, // não se perde se a pessoa sair da página logo em seguida
      headers: {
        "Accept": "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content
      }
    }).catch((error) => console.warn("[GeoMatch] Aviso: não deu para marcar como visto", error))
  }

  // Também na memória da aba: o Turbo pode mostrar a página do cache (com o aviso
  // ainda pendente) antes de buscar a nova
  seenIds() {
    try {
      return new Set(JSON.parse(sessionStorage.getItem("gm-announcements-seen") || "[]"))
    } catch (_) {
      return new Set()
    }
  }

  rememberSeen(id) {
    try {
      const ids = this.seenIds()
      ids.add(String(id))
      sessionStorage.setItem("gm-announcements-seen", JSON.stringify([ ...ids ].slice(-20)))
    } catch (_) { /* modo privado sem storage */ }
  }

  parse(json) {
    if (!json) return null
    try { return JSON.parse(json) } catch (_) { return null }
  }
}
