import { Controller } from "@hotwired/stimulus"

// Tela "Mudar senha" (app/views/password_changes/edit.html.erb): olho para mostrar a
// senha em cada campo e aviso antes de enviar quando as duas senhas novas não batem.
// O servidor confere tudo de novo (PasswordChangesController#update).
export default class extends Controller {
  static targets = ["input", "mismatch", "submit"]

  toggle(event) {
    const button = event.currentTarget
    const input = button.parentElement.querySelector("input")
    const show = input.type === "password"
    input.type = show ? "text" : "password"
    button.setAttribute("aria-pressed", String(show))
    button.setAttribute("aria-label", show ? "Esconder senha" : "Mostrar senha")
    button.classList.toggle("is-on", show)
  }

  submit(event) {
    const [, password, confirmation] = this.inputTargets
    const mismatch = password && confirmation && password.value !== confirmation.value
    this.mismatchTarget.hidden = !mismatch
    if (mismatch) {
      event.preventDefault()
      confirmation.focus()
      return
    }
    this.submitTarget.disabled = true
    this.submitTarget.textContent = "Salvando..."
  }
}
