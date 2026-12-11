import { Controller } from "@hotwired/stimulus"
import { scheduleTime } from "controllers/schedule_time"

export default class extends Controller {
  static targets = ["input"]

  apply(event) {
    this.inputTarget.value = scheduleTime(event.currentTarget.dataset.preset)
    this.inputTarget.dispatchEvent(new Event("input", { bubbles: true }))
    this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }
}