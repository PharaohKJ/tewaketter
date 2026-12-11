import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "error"]

  validate() {
    const file = this.inputTarget.files[0]
    const message = file && file.size > 5 * 1024 * 1024 ? this.inputTarget.dataset.sizeError : ""
    this.errorTarget.textContent = message
    this.inputTarget.setCustomValidity(message)
  }
}