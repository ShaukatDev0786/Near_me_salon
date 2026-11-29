import { Controller } from "@hotwired/stimulus"

// Customer booking calendar: date -> time + staff.
// Talks to GET /salons/:id/availability (JSON). The server re-checks
// everything when the form is submitted, so this is only a convenience.
export default class extends Controller {
  static targets = [
    "grid", "monthLabel", "prevButton", "nextButton", "message",
    "slotsSection", "slotsHeading", "slots",
    "appointmentAt", "staffMemberId", "summary", "submit"
  ]

  static values = {
    url: String,
    serviceIds: Array,
    today: String,
    maxDate: String
  }

  connect() {
    const [year, month] = this.todayValue.split("-").map(Number)
    this.year = year
    this.month = month // 1-12
    this.statuses = {}
    this.requestId = 0
    this.resetSelection()
    this.loadMonth()
  }

  // ---- navigation -------------------------------------------------------

  previousMonth() { this.shiftMonth(-1) }
  nextMonth() { this.shiftMonth(1) }

  shiftMonth(delta) {
    const date = new Date(Date.UTC(this.year, this.month - 1 + delta, 1))
    this.year = date.getUTCFullYear()
    this.month = date.getUTCMonth() + 1
    this.resetSelection()
    this.loadMonth()
  }

  // ---- data loading -----------------------------------------------------

  async loadMonth() {
    const request = ++this.requestId
    this.clearMessage()
    this.monthLabelTarget.textContent = this.formatMonth(this.year, this.month)
    this.updateNavButtons()
    this.gridTarget.replaceChildren(this.textNode("Loading…", "col-span-7 py-6 text-center text-sm text-slate-400"))

    try {
      const month = `${this.year}-${String(this.month).padStart(2, "0")}`
      const data = await this.getJson({ month })
      if (request !== this.requestId) return
      this.statuses = data.days
      this.renderGrid()
    } catch (error) {
      if (request !== this.requestId) return
      this.gridTarget.replaceChildren()
      this.showMessage("Could not load availability. Please try again.")
    }
  }

  async selectDate(event) {
    const date = event.currentTarget.dataset.date
    this.resetSelection()
    this.selectedDate = date
    this.renderGrid()
    this.clearMessage()

    const request = ++this.requestId
    this.slotsSectionTarget.classList.remove("hidden")
    this.slotsHeadingTarget.textContent = this.formatDate(date)
    this.slotsTarget.replaceChildren(this.textNode("Loading times…", "text-sm text-slate-400"))

    try {
      const data = await this.getJson({ date })
      if (request !== this.requestId) return
      this.dayData = data
      this.renderTimes()
    } catch (error) {
      if (request !== this.requestId) return
      this.slotsTarget.replaceChildren()
      this.showMessage("Could not load time slots. Please try again.")
    }
  }

  // A time chip was clicked: it carries both the time and the staff choice
  // ("" = any available staff).
  selectOption(event) {
    const { start, label, staffId, staffName } = event.currentTarget.dataset
    this.selectedSlot = { start, label }
    this.selectedStaffId = staffId
    this.selectedStaffName = staffName
    this.updateHidden()
    this.renderTimes()
  }

  validate(event) {
    if (!this.appointmentAtTarget.value || this.selectedStaffId === null) {
      event.preventDefault()
      this.showMessage("Please choose a date, a time and a staff option.")
    }
  }

  // ---- rendering --------------------------------------------------------

  renderGrid() {
    const firstWeekday = new Date(Date.UTC(this.year, this.month - 1, 1)).getUTCDay()
    const daysInMonth = new Date(Date.UTC(this.year, this.month, 0)).getUTCDate()
    const cells = []

    for (let i = 0; i < firstWeekday; i++) cells.push(document.createElement("div"))

    for (let day = 1; day <= daysInMonth; day++) {
      const key = `${this.year}-${String(this.month).padStart(2, "0")}-${String(day).padStart(2, "0")}`
      cells.push(this.dayCell(day, key))
    }

    this.gridTarget.replaceChildren(...cells)
  }

  dayCell(day, key) {
    const info = this.statuses[key] // undefined => outside the booking window
    const status = info ? info.status : null
    const selected = key === this.selectedDate

    const button = document.createElement("button")
    button.type = "button"
    button.dataset.date = key

    const number = document.createElement("span")
    number.className = "text-sm font-bold"
    number.textContent = String(day)

    const note = document.createElement("span")
    note.className = "text-[10px] font-medium leading-none"

    const base = "flex h-14 flex-col items-center justify-center gap-1 rounded-lg border transition "

    if (selected) {
      button.className = base + "border-violet-600 bg-violet-600 text-white"
      note.textContent = info ? `${info.free} free slots` : ""
    } else if (status === "available") {
      button.className = base + "border-emerald-200 bg-emerald-50 text-emerald-800 hover:bg-emerald-100"
      note.textContent = `${info.free} free slots`
    } else if (status === "partial") {
      button.className = base + "border-amber-300 bg-amber-50 text-amber-800 hover:bg-amber-100"
      note.textContent = `${info.free} free slots`
    } else if (status === "full") {
      button.className = base + "cursor-not-allowed border-red-100 bg-red-50 text-red-400"
      note.textContent = "Full"
      button.title = "Fully booked"
    } else if (status === "closed") {
      button.className = base + "cursor-not-allowed border-slate-100 bg-slate-50 text-slate-300"
      note.textContent = "Closed"
      button.title = "Closed"
    } else {
      button.className = base + "cursor-not-allowed border-transparent text-slate-300"
      button.title = "Outside the booking window"
    }

    button.append(number, note)

    if (status === "available" || status === "partial") {
      button.dataset.action = "booking-calendar#selectDate"
    } else {
      button.disabled = true
    }

    return button
  }

  // One row per staff option. Free times are clickable; booked times are
  // shown crossed out so the customer can see who is busy when.
  renderTimes() {
    const data = this.dayData

    if (!data || data.slots.length === 0) {
      this.slotsTarget.replaceChildren(
        this.textNode("No time slots are available on this date.", "text-sm text-slate-500")
      )
      return
    }

    const anyChips = data.slots.map((slot) => ({ start: slot.start, label: slot.label, free: true }))
    const rows = [this.staffRow("", "Any available staff", `${anyChips.length} General free slots`, anyChips, true)]

    data.staff.forEach((member) => {
      const freeCount = member.slots.filter((slot) => slot.free).length
      const caption = freeCount === 0 ? "Fully booked" : `${freeCount} free slots`
      rows.push(this.staffRow(String(member.id), member.name, caption, member.slots, false))
    })

    this.slotsTarget.replaceChildren(...rows)
  }

  staffRow(staffId, name, caption, chips, recommended) {
    const wrapper = document.createElement("div")
    wrapper.className = "rounded-xl border border-slate-200 bg-white p-3"

    const header = document.createElement("div")
    header.className = "flex flex-wrap items-center justify-between gap-2"

    const title = document.createElement("p")
    title.className = "font-semibold text-slate-900"
    title.textContent = name // textContent: staff names are user-entered

    const badge = document.createElement("span")
    badge.className = "rounded-full px-2.5 py-0.5 text-xs font-semibold " +
      (recommended ? "bg-violet-100 text-violet-700" : "bg-slate-100 text-slate-600")
    badge.textContent = caption

    header.append(title, badge)

    const list = document.createElement("div")
    list.className = "mt-3 flex flex-wrap gap-1.5"

    chips.forEach((chip) => list.append(this.timeChip(chip, staffId, name)))

    wrapper.append(header, list)
    return wrapper
  }

  timeChip(chip, staffId, staffName) {
    const button = document.createElement("button")
    button.type = "button"
    button.textContent = chip.label.replace(/^0/, "")

    const selected = this.selectedSlot && this.selectedSlot.start === chip.start && this.selectedStaffId === staffId
    const base = "rounded-lg border px-2.5 py-1.5 text-xs font-semibold transition "

    if (selected) {
      button.className = base + "border-violet-600 bg-violet-600 text-white"
    } else if (chip.free) {
      button.className = base + "border-emerald-200 bg-emerald-50 text-emerald-800 hover:bg-emerald-100"
    } else {
      button.className = base + "cursor-not-allowed border-slate-100 bg-slate-50 text-slate-400 line-through"
      button.title = "Already booked"
    }

    if (chip.free) {
      button.dataset.action = "booking-calendar#selectOption"
      button.dataset.start = chip.start
      button.dataset.label = chip.label
      button.dataset.staffId = staffId
      button.dataset.staffName = staffName
    } else {
      button.disabled = true
    }

    return button
  }

  updateHidden() {
    this.appointmentAtTarget.value = this.selectedSlot ? this.selectedSlot.start : ""
    this.staffMemberIdTarget.value = this.selectedStaffId || ""

    const ready = this.selectedSlot && this.selectedStaffId !== null
    this.submitTarget.disabled = !ready

    if (ready) {
      const who = this.selectedStaffId === "" ? "any available staff" : this.selectedStaffName
      this.summaryTarget.textContent =
        `${this.formatDate(this.selectedDate)} at ${this.selectedSlot.label} with ${who}`
      this.summaryTarget.classList.remove("hidden")
    } else {
      this.summaryTarget.classList.add("hidden")
    }
  }

  // ---- helpers ----------------------------------------------------------

  resetSelection() {
    this.selectedDate = null
    this.selectedSlot = null
    this.selectedStaffId = null
    this.selectedStaffName = null
    this.dayData = null
    this.slotsSectionTarget.classList.add("hidden")
    this.appointmentAtTarget.value = ""
    this.staffMemberIdTarget.value = ""
    this.submitTarget.disabled = true
    this.summaryTarget.classList.add("hidden")
  }

  updateNavButtons() {
    const [todayYear, todayMonth] = this.todayValue.split("-").map(Number)
    const [maxYear, maxMonth] = this.maxDateValue.split("-").map(Number)
    this.prevButtonTarget.disabled = this.year * 12 + this.month <= todayYear * 12 + todayMonth
    this.nextButtonTarget.disabled = this.year * 12 + this.month >= maxYear * 12 + maxMonth
  }

  async getJson(extra) {
    const params = new URLSearchParams()
    this.serviceIdsValue.forEach((id) => params.append("service_ids[]", id))
    Object.entries(extra).forEach(([key, value]) => params.set(key, value))

    const response = await fetch(`${this.urlValue}?${params}`, {
      headers: { Accept: "application/json" },
      credentials: "same-origin"
    })
    if (!response.ok) throw new Error(`Request failed: ${response.status}`)
    return response.json()
  }

  formatMonth(year, month) {
    return new Date(Date.UTC(year, month - 1, 1))
      .toLocaleDateString("en-IN", { month: "long", year: "numeric", timeZone: "UTC" })
  }

  formatDate(key) {
    const [year, month, day] = key.split("-").map(Number)
    return new Date(Date.UTC(year, month - 1, day))
      .toLocaleDateString("en-IN", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "UTC" })
  }

  textNode(text, classes) {
    const element = document.createElement("p")
    element.className = classes
    element.textContent = text
    return element
  }

  showMessage(text) {
    this.messageTarget.textContent = text
    this.messageTarget.classList.remove("hidden")
  }

  clearMessage() {
    this.messageTarget.classList.add("hidden")
  }
}
