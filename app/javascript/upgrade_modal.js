// Modal de planos (ex.: "Ver Gold" do modo oculto): busca /plans/modal, injeta no
// #upgrade-modal-container da página e liga os fechamentos
export async function openUpgradeModal(type = "invisible") {
  const container = document.getElementById("upgrade-modal-container")
  if (!container) return

  const response = await fetch(`/plans/modal?type=${encodeURIComponent(type)}`)
  container.innerHTML = await response.text()

  const backdrop = container.querySelector(".upgrade-modal-backdrop")
  const close = () => {
    if (!backdrop) return
    backdrop.style.opacity = "0"
    setTimeout(() => { container.innerHTML = "" }, 300)
  }
  container.querySelectorAll(".close-modal-btn").forEach((button) => {
    button.onclick = (event) => { event.preventDefault(); close() }
  })
  if (backdrop) backdrop.onclick = (event) => { if (event.target === backdrop) close() }
}

// O #upgrade-modal-container fica dentro do markup de cada página; no mapa ele cai
// dentro do .discover-fullscreen-container (position fixed + perspective = camada
// própria), então qualquer aviso renderizado nele ficava atrás da folha de perfil
// (.map-profile, levada para o <body> com z-index 1500 pelo map_3d.js). Levar o
// container para o fim do <body> deixa os avisos (limite de mensagens, ois, Gold)
// acima de tudo. O turbo_stream.update acha o container pelo id onde ele estiver.
export function liftUpgradeModalContainer() {
  const container = document.getElementById("upgrade-modal-container")
  if (!container || container.parentElement === document.body) return
  document.body.appendChild(container)
}

if (typeof document !== "undefined" && !window.__upgradeModalLiftBound) {
  window.__upgradeModalLiftBound = true
  document.addEventListener("turbo:load", liftUpgradeModalContainer)
  document.addEventListener("DOMContentLoaded", liftUpgradeModalContainer)
  // Garante a posição mesmo se a página trocar o container depois do load
  document.addEventListener("turbo:before-stream-render", (event) => {
    if (event.target?.getAttribute("target") === "upgrade-modal-container") liftUpgradeModalContainer()
  })
  // Não guarda aviso aberto no cache do Turbo (voltar não reabre o modal)
  document.addEventListener("turbo:before-cache", () => {
    const container = document.getElementById("upgrade-modal-container")
    if (container) container.innerHTML = ""
  })
}
