import { Controller } from "@hotwired/stimulus"
import {
  calculateAutoEndDatetime,
  isEndBeforeStart,
  parseDatetimeLocal
} from "controllers/event_schedule"

export default class extends Controller {
  static targets = [
    "startsAt",
    "endsAt",
    "warning",
    "autoNotice",
    "clearStartsAtButton",
    "clearEndsAtButton",
    "clearAllButton",
    "tentativeCheckbox",
    "tentativeBadge"
  ]

  static values = {
    i18n: Object
  }

  connect() {
    this.previousStartsAt = this.validValueOrNull(this.startsAtValue())
    this.updateState()
  }

  startsAtChanged() {
    const newStartsAt = this.startsAtValue()
    if (parseDatetimeLocal(newStartsAt) === null) {
      const isBadInput = this.hasStartsAtTarget && Boolean(this.startsAtTarget.validity?.badInput)
      if (newStartsAt.trim() === "" && !isBadInput) {
        this.previousStartsAt = null
      }
      this.clearAutoNotice()
      this.updateState()
      return
    }

    if (this.previousStartsAt === newStartsAt) {
      this.updateState()
      return
    }

    const result = calculateAutoEndDatetime({
      previousStartsAt: this.previousStartsAt,
      newStartsAt,
      currentEndsAt: this.endsAtValue()
    })

    this.previousStartsAt = newStartsAt

    if (result.mode === "offset" || result.mode === "default_duration") {
      if (this.hasEndsAtTarget) {
        this.endsAtTarget.value = result.endsAt
      }
      this.showAutoNotice(result.mode)
    } else {
      this.clearAutoNotice()
    }

    this.updateState()
  }

  endsAtChanged() {
    this.clearAutoNotice()
    this.updateState()
  }

  clearStartsAt() {
    if (!this.hasStartsAtTarget) return

    this.startsAtTarget.value = ""
    this.previousStartsAt = null
    this.clearAutoNotice()
    this.updateState()
    this.startsAtTarget.focus()
  }

  clearEndsAt() {
    if (!this.hasEndsAtTarget) return

    this.endsAtTarget.value = ""
    this.clearAutoNotice()
    this.updateState()
    this.endsAtTarget.focus()
  }

  clearAll() {
    if (this.hasStartsAtTarget) this.startsAtTarget.value = ""
    if (this.hasEndsAtTarget) this.endsAtTarget.value = ""
    this.previousStartsAt = null
    this.clearAutoNotice()
    this.updateState()
  }

  tentativeChanged() {
    this.syncTentativeBadge()
  }

  updateState() {
    const startsAt = this.startsAtValue()
    const endsAt = this.endsAtValue()
    const invalidOrder = isEndBeforeStart(startsAt, endsAt)

    if (this.hasWarningTarget) {
      this.warningTarget.hidden = !invalidOrder
    }

    if (this.hasEndsAtTarget) {
      if (invalidOrder) {
        this.endsAtTarget.setAttribute("aria-invalid", "true")
      } else {
        this.endsAtTarget.removeAttribute("aria-invalid")
      }
      this.endsAtTarget.classList.toggle("border-red-500", invalidOrder)
      this.endsAtTarget.classList.toggle("bg-red-50/40", invalidOrder)
      this.endsAtTarget.classList.toggle("bg-white", !invalidOrder)
    }

    if (this.hasClearStartsAtButtonTarget) {
      this.clearStartsAtButtonTarget.disabled = startsAt === ""
    }
    if (this.hasClearEndsAtButtonTarget) {
      this.clearEndsAtButtonTarget.disabled = endsAt === ""
    }
    if (this.hasClearAllButtonTarget) {
      this.clearAllButtonTarget.disabled = startsAt === "" && endsAt === ""
    }

    this.syncTentativeBadge()
  }

  syncTentativeBadge() {
    if (!this.hasTentativeBadgeTarget || !this.hasTentativeCheckboxTarget) return

    this.tentativeBadgeTarget.hidden = !this.tentativeCheckboxTarget.checked
  }

  showAutoNotice(mode) {
    if (!this.hasAutoNoticeTarget) return

    const message = mode === "offset"
      ? this.i18nValue.autoUpdatedOffset
      : this.i18nValue.autoUpdatedDefault
    if (!message) return

    this.autoNoticeTarget.textContent = message
    this.autoNoticeTarget.hidden = false
  }

  clearAutoNotice() {
    if (!this.hasAutoNoticeTarget) return

    this.autoNoticeTarget.textContent = ""
    this.autoNoticeTarget.hidden = true
  }

  startsAtValue() {
    return this.hasStartsAtTarget ? this.startsAtTarget.value : ""
  }

  endsAtValue() {
    return this.hasEndsAtTarget ? this.endsAtTarget.value : ""
  }

  validValueOrNull(value) {
    return parseDatetimeLocal(value) !== null ? value : null
  }
}
