import { Controller } from "@hotwired/stimulus"
import { siteBeacon } from "../site_beacon"

// Visitas do site (etapa 4 do painel do ADM 2). Só aparece nas páginas do site com a
// contagem ligada (shared/_site_stats). Conta, sem cookies e sem nome:
//   section — seções da página que a pessoa viu (data-screen-label ou id da <section>)
//   scroll  — até onde rolou: 25, 50, 75 e 100%
//   time    — segundos com a página visível (mandado ao sair ou esconder a aba)
//   click   — Baixar para iPhone/Android, criar conta, Plus e Gold (pelo endereço do link,
//             sem mexer nos botões; data-site-click="ios|android|signup|plus|gold" força)
//   video   — play e "viu até o fim" (95%) de qualquer <video> da página
export default class extends Controller {
  connect() {
    this.sent = new Set()
    this.visibleMs = 0
    this.shownAt = document.visibilityState === "visible" ? performance.now() : null

    this.onScroll = () => { if (!this.ticking) { this.ticking = true; requestAnimationFrame(() => { this.ticking = false; this.measureScroll() }) } }
    this.onVisibility = () => (document.visibilityState === "hidden" ? this.flushTime() : (this.shownAt = performance.now()))
    this.onPageHide = () => this.flushTime()
    this.onClick = (e) => this.trackClick(e)
    this.onPlay = (e) => this.trackVideo(e, "play")
    this.onTime = (e) => { const v = e.target; if (v.duration && v.currentTime / v.duration >= 0.95) this.trackVideo(e, "complete") }
    this.onEnded = (e) => this.trackVideo(e, "complete")

    window.addEventListener("scroll", this.onScroll, { passive: true })
    document.addEventListener("visibilitychange", this.onVisibility)
    window.addEventListener("pagehide", this.onPageHide)
    document.addEventListener("click", this.onClick, true)
    document.addEventListener("play", this.onPlay, true)
    document.addEventListener("timeupdate", this.onTime, true)
    document.addEventListener("ended", this.onEnded, true)

    if ("IntersectionObserver" in window) {
      this.observer = new IntersectionObserver((entries) => {
        entries.forEach((en) => {
          if (!en.isIntersecting) return
          const name = en.target.dataset.screenLabel || en.target.id
          this.once(`section:${name}`, () => siteBeacon("section", { section: name }))
          this.observer.unobserve(en.target)
        })
      }, { threshold: 0.35 })
      document.querySelectorAll("section[data-screen-label], section[id]").forEach((s) => this.observer.observe(s))
    }
    this.measureScroll()
  }

  disconnect() {
    this.flushTime()
    window.removeEventListener("scroll", this.onScroll)
    document.removeEventListener("visibilitychange", this.onVisibility)
    window.removeEventListener("pagehide", this.onPageHide)
    document.removeEventListener("click", this.onClick, true)
    document.removeEventListener("play", this.onPlay, true)
    document.removeEventListener("timeupdate", this.onTime, true)
    document.removeEventListener("ended", this.onEnded, true)
    this.observer?.disconnect()
  }

  once(key, fn) {
    if (this.sent.has(key)) return
    this.sent.add(key)
    fn()
  }

  measureScroll() {
    const doc = document.documentElement
    const max = doc.scrollHeight - window.innerHeight
    const pct = max <= 0 ? 100 : Math.round((window.scrollY / max) * 100)
    ;[25, 50, 75, 100].forEach((d) => { if (pct >= d - 1) this.once(`scroll:${d}`, () => siteBeacon("scroll", { depth: d })) })
  }

  flushTime() {
    if (this.shownAt !== null) { this.visibleMs += performance.now() - this.shownAt; this.shownAt = null }
    const seconds = Math.round(this.visibleMs / 1000)
    if (seconds >= 1) { this.visibleMs = 0; siteBeacon("time", { seconds: Math.min(seconds, 3600) }) }
  }

  trackClick(e) {
    const el = e.target.closest?.("a, button")
    if (!el) return
    const target = el.dataset.siteClick || this.classify(el.getAttribute("href") || "")
    if (target) siteBeacon("click", { target })
  }

  classify(href) {
    if (/apps\.apple\.com|testflight|\/instalar/i.test(href)) return "ios"
    if (/play\.google\.com|\.apk(\?|$)/i.test(href)) return "android"
    if (/\/users\/sign_up|\/cadastro|\/criar-conta/i.test(href)) return "signup"
    if (/plano-gold|[?&]plan=gold/i.test(href)) return "gold"
    if (/plano-plus|[?&]plan=plus/i.test(href)) return "plus"
    return null
  }

  trackVideo(e, act) {
    const v = e.target
    if (!(v instanceof HTMLVideoElement)) return
    const id = v.dataset.videoName || v.id || v.currentSrc.split("/").pop().split("?")[0].slice(0, 80)
    this.once(`video:${act}:${id}`, () => siteBeacon("video", { act, video: id }))
  }
}
