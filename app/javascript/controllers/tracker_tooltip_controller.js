import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["trigger", "tooltip"]

  connect() {
    this.openedOnPointerFocus = false
  }

  preparePointerDown() {
    this.openedOnPointerFocus = document.activeElement !== this.triggerTarget
  }

  show() {
    this.tooltipTarget.hidden = false
  }

  toggle() {
    if (this.openedOnPointerFocus) {
      this.openedOnPointerFocus = false
      this.tooltipTarget.hidden = false
      return
    }

    this.tooltipTarget.hidden = !this.tooltipTarget.hidden
  }

  dismiss(event) {
    if (this.isActive() && !this.tooltipTarget.hidden) {
      this.tooltipTarget.hidden = true
      event.preventDefault()
    }
  }

  handleMouseLeave() {
    this.openedOnPointerFocus = false
    if (!this.hasFocus()) {
      this.tooltipTarget.hidden = false
    }
  }

  handleFocusOut(event) {
    if (!this.element.contains(event.relatedTarget)) {
      this.openedOnPointerFocus = false
      if (!this.isHovered()) {
        this.tooltipTarget.hidden = false
      }
    }
  }

  hasFocus() {
    return this.element.contains(document.activeElement)
  }

  isHovered() {
    return this.element.matches(":hover")
  }

  isActive() {
    return this.hasFocus() || this.isHovered()
  }
}
