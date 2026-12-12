import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["mobileMenu", "profileMenu"]

  connect() {
    this.clickOutsideHandler = this.clickOutside.bind(this)
    document.addEventListener("click", this.clickOutsideHandler)
  }

  disconnect() {
    document.removeEventListener("click", this.clickOutsideHandler)
  }

  toggleMobileMenu() {
    if (this.mobileMenuTarget.classList.contains("hidden")) {
      this.mobileMenuTarget.classList.remove("hidden")
      setTimeout(() => {
        this.mobileMenuTarget.classList.remove("opacity-0", "-translate-y-2")
        this.mobileMenuTarget.classList.add("opacity-100", "translate-y-0")
      }, 10)
    } else {
      this.mobileMenuTarget.classList.remove("opacity-100", "translate-y-0")
      this.mobileMenuTarget.classList.add("opacity-0", "-translate-y-2")
      setTimeout(() => {
        this.mobileMenuTarget.classList.add("hidden")
      }, 300)
    }
  }

  toggleProfileMenu() {
    this.profileMenuTarget.classList.toggle("hidden")
  }

  clickOutside(event) {
    if (this.hasProfileMenuTarget && !this.profileMenuTarget.contains(event.target) && !event.target.closest('[data-action*="toggleProfileMenu"]')) {
      this.profileMenuTarget.classList.add("hidden")
    }
  }
}