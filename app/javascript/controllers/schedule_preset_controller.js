import { Controller } from "@hotwired/stimulus"
import { scheduleTime } from "controllers/schedule_time"

export default class extends Controller {
  static targets = ["input", "modeInput", "draftButton", "presetButton", "reviewCheckbox", "reviewHidden"]

  connect() {
    this.applyingPreset = false
    if (this.hasModeInputTarget) {
      this.syncMode(this.modeInputTarget.value === "scheduled")
    }
  }

  apply(event) {
    const button = event.currentTarget
    this.applyingPreset = true
    if (this.hasModeInputTarget) {
      this.setScheduledMode(true, { activePresetButton: button })
    }
    this.inputTarget.value = scheduleTime(button.dataset.preset)
    this.inputTarget.dispatchEvent(new Event("input", { bubbles: true }))
    this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.applyingPreset = false
  }

  selectDraft() {
    if (!this.hasModeInputTarget) return
    this.setScheduledMode(false)
  }

  enableSchedule() {
    if (!this.hasModeInputTarget) return
    this.setScheduledMode(true)
    this.inputTarget.focus()
  }

  inputChanged() {
    if (this.applyingPreset || !this.hasModeInputTarget) return
    this.clearPresetSelection()
  }

  setScheduledMode(scheduled, { activePresetButton = null } = {}) {
    this.modeInputTarget.value = scheduled ? "scheduled" : "draft"
    this.syncMode(scheduled, { activePresetButton })
  }

  syncMode(scheduled, { activePresetButton = null } = {}) {
    this.element.dataset.deliveryMode = scheduled ? "scheduled" : "draft"
    this.inputTarget.disabled = !scheduled

    if (this.hasReviewCheckboxTarget) {
      this.reviewCheckboxTarget.disabled = !scheduled
    }
    if (this.hasReviewHiddenTarget) {
      this.reviewHiddenTarget.disabled = !scheduled
    }
    if (this.hasDraftButtonTarget) {
      this.draftButtonTarget.setAttribute("aria-pressed", String(!scheduled))
    }

    this.presetButtonTargets.forEach((button) => {
      const active = scheduled && button === activePresetButton
      button.setAttribute("aria-pressed", String(active))
    })
  }

  clearPresetSelection() {
    this.presetButtonTargets.forEach((button) => {
      button.setAttribute("aria-pressed", "false")
    })
  }
}