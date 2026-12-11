import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["selection", "removal", "error"]

  connect() {
    this.beforeStreamRender = this.beforeStreamRender.bind(this)
    document.addEventListener("turbo:before-stream-render", this.beforeStreamRender)
    this.validate()
  }

  disconnect() {
    document.removeEventListener("turbo:before-stream-render", this.beforeStreamRender)
  }

  selectionTargetConnected() {
    queueMicrotask(() => this.validate())
  }

  beforeStreamRender(event) {
    const stream = event.target
    const target = document.getElementById(stream.getAttribute("target"))
    if (!target || !this.element.contains(target)) return

    const render = event.detail.render
    event.detail.render = (element) => {
      const selected = target.querySelector('[data-image-selection-target="selection"]:checked')
      if (stream.getAttribute("action") === "remove" && selected) {
        target.dataset.unavailable = "true"
      } else {
        render(element)
      }
      queueMicrotask(() => this.validate())
    }
  }

  validate() {
    if (!this.hasErrorTarget) return
    this.selectionTargets.forEach((checkbox) => {
      const item = checkbox.closest("label[id]")
      if (!checkbox.checked && item.dataset.unavailable === "true") {
        item.remove()
      } else if (!checkbox.checked) {
        const blobId = item.querySelector("[data-blob-id]")?.dataset.blobId
        if (blobId) checkbox.value = `${checkbox.value.split(":")[0]}:${blobId}`
      }
      checkbox.setCustomValidity("")
    })

    const selected = this.selectionTargets.filter((checkbox) => checkbox.checked)
    const remaining = this.removalTargets.filter((checkbox) => !checkbox.checked).length
    const errors = []
    if (remaining + selected.length > 4) errors.push(this.errorTarget.dataset.countError)
    if (selected.some((checkbox) => {
      const item = checkbox.closest("label[id]")
      const blobId = item.querySelector("[data-blob-id]")?.dataset.blobId
      return item.dataset.unavailable === "true" || checkbox.value.split(":")[1] !== blobId
    })) errors.push(this.errorTarget.dataset.changedError)

    const message = errors.join(" ")
    this.errorTarget.textContent = message
    if (selected.length) selected[0].setCustomValidity(message)
  }
}