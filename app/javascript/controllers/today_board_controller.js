import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["clock", "date", "board", "next", "card", "pager", "page"]
  static values = { url: String, perPage: { type: Number, default: 6 } }

  connect() {
    this.current = 0
    this.turn = 0
    this.tick()
    this.fit = this.fit.bind(this)
    window.addEventListener("resize", this.fit)
    document.addEventListener("fullscreenchange", this.fit)
    this.fit()
    this.fillNext()
    this.paginate()
    this.clockTimer = setInterval(() => this.tick(), 1000)
    this.refreshTimer = setInterval(() => this.refresh(), 20000)
    this.flipTimer = setInterval(() => this.flipNext(), 1000)
  }

  disconnect() {
    clearInterval(this.clockTimer)
    clearInterval(this.refreshTimer)
    clearInterval(this.flipTimer)
    window.removeEventListener("resize", this.fit)
    document.removeEventListener("fullscreenchange", this.fit)
  }

  // Make the board exactly as tall as the space below your header,
  // so both bordered panels are fully visible without scrolling.
  fit() {
    if (window.innerWidth <= 900) { // phones: normal scrolling page
      this.element.style.height = ""
    } else if (document.fullscreenElement === this.element) {
      this.element.style.height = "100vh"
    } else {
      const top = this.element.getBoundingClientRect().top + window.scrollY
      this.element.style.height = `${Math.max(540, window.innerHeight - top)}px`
    }
  }

  tick() {
    const now = new Date()
    const zone = { timeZone: "Asia/Kolkata" }
    this.clockTarget.textContent = now.toLocaleTimeString("en-IN", { ...zone, hour: "2-digit", minute: "2-digit", second: "2-digit" })
    this.dateTarget.textContent = now.toLocaleDateString("en-IN", { ...zone, weekday: "long", day: "numeric", month: "short" })
  }

  async refresh() {
    let response
    try {
      response = await fetch(this.urlValue, { headers: { "X-Requested-With": "XMLHttpRequest" } })
    } catch { return } // offline: keep the last screen and try again later
    if (!response.ok || response.redirected) return

    const before = new Set(this.cardTargets.map(c => c.dataset.key))
    this.boardTarget.innerHTML = await response.text()
    this.fillNext()
    // Stimulus registers the new targets after a tick
    requestAnimationFrame(() => {
      this.paginate()
      this.flip(this.cardTargets.filter(c => !before.has(c.dataset.key)))
    })
  }

  fillNext() {
    const template = this.boardTarget.querySelector("template[data-next]")
    if (template) this.nextTarget.innerHTML = template.innerHTML
  }

  next() { this.go(1) }
  prev() { this.go(-1) }

  go(step) {
    this.current += step
    this.paginate()
    this.flip(this.cardTargets.filter(c => !c.hidden))
  }

  paginate() {
    const size = this.perPageValue
    const pages = Math.max(1, Math.ceil(this.cardTargets.length / size))
    this.current = (this.current + pages) % pages
    this.cardTargets.forEach((card, i) => card.hidden = Math.floor(i / size) !== this.current)
    this.pagerTarget.hidden = pages === 1
    this.pageTarget.textContent = `Page ${this.current + 1} of ${pages}`
  }

  // Every second the next card on the page flips.
  // The card under the mouse stays still so its button can be clicked.
  flipNext() {
    const cards = this.cardTargets.filter(c => !c.hidden)
    if (!cards.length) return

    const card = cards[this.turn++ % cards.length]
    if (!card.matches(":hover, :focus-within")) this.flip([card])
  }

  flip(cards) {
    cards.forEach(card => {
      card.classList.remove("is-flipping")
      void card.offsetWidth // restart the animation
      card.classList.add("is-flipping")
    })
  }

  fullscreen() {
    if (document.fullscreenElement) document.exitFullscreen()
    else this.element.requestFullscreen()
  }
}
