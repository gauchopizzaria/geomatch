// Manda um evento das visitas do site para POST /site/evento (SiteEventsController) sem
// segurar a página: sendBeacon e, sem ele, fetch keepalive. Erro nunca chega à pessoa.
// O servidor descarta tudo enquanto a contagem estiver desligada na Central.
export function siteBeacon(name, props = {}) {
  try {
    const fd = new FormData()
    fd.append("name", name)
    fd.append("page", window.location.pathname)
    Object.entries(props).forEach(([k, v]) => { if (v !== undefined && v !== null) fd.append(k, v) })
    if (navigator.sendBeacon && navigator.sendBeacon("/site/evento", fd)) return
    fetch("/site/evento", { method: "POST", body: fd, keepalive: true, credentials: "same-origin" }).catch(() => {})
  } catch (_) { /* contagem nunca atrapalha o site */ }
}
