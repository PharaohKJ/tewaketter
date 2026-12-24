import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["list", "template", "row", "addButton"]
  static values = {
    maxCount: { type: Number, default: 20 }
  }

  connect() {
    this.sequence = 0
    this.rowTargets.forEach((row) => {
      if (row.hidden) this.disableRowInputs(row)
    })
    this.updateAddButtonState()
  }

  add() {
    if (this.visibleRows().length >= this.maxCountValue) return

    this.sequence += 1
    const key = `${Date.now()}${this.sequence}`
    const html = this.templateTarget.innerHTML.replaceAll("NEW_RECORD", key)
    this.listTarget.insertAdjacentHTML("beforeend", html)

    const addedRow = this.visibleRows().at(-1)
    const labelInput = addedRow?.querySelector("input[type='text']")
    if (labelInput) labelInput.focus()

    this.updateAddButtonState()
  }

  remove(event) {
    const row = event.currentTarget.closest("[data-related-urls-target='row']")
    if (!row) return

    const idInput = row.querySelector("input[name*='[id]']")
    const destroyInput = row.querySelector("input[name*='[_destroy]']")

    if (idInput && idInput.value && destroyInput) {
      destroyInput.value = "1"
      row.hidden = true
      this.disableRowInputs(row)
    } else {
      row.remove()
    }

    this.updateAddButtonState()
  }

  disableRowInputs(row) {
    row.querySelectorAll("input, select, textarea").forEach((field) => {
      if (field.type === "hidden") return
      field.disabled = true
    })
  }

  visibleRows() {
    return this.rowTargets.filter((row) => !row.hidden)
  }

  updateAddButtonState() {
    if (!this.hasAddButtonTarget) return

    this.addButtonTarget.disabled = this.visibleRows().length >= this.maxCountValue
  }
}
