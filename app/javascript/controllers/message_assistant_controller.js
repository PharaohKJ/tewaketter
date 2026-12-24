import { Controller } from "@hotwired/stimulus"
import { formatAssistantWarning } from "controllers/assistant_warnings"

export default class extends Controller {
  static targets = [
    "body",
    "tabButton",
    "panel",
    "eventSelect",
    "eventDetails",
    "announcementInstruction",
    "bulletPoints",
    "bulletUseProjectInfo",
    "proofreadLevel",
    "proofreadUseProjectInfo",
    "stylePreset",
    "candidateCount",
    "candidateCountGroup",
    "hashtagMode",
    "hashtagModeGroup",
    "styleInstruction",
    "tone",
    "writingStyle",
    "length",
    "emojiAmount",
    "hashtagCount",
    "outputLanguage",
    "actionButton",
    "status",
    "error",
    "results"
  ]

  static values = {
    generateUrl: String,
    proofreadUrl: String,
    regenerateUrl: String,
    defaultTab: { type: String, default: "generate" },
    configured: { type: Boolean, default: true },
    i18n: Object
  }

  connect() {
    this.busy = false
    this.activateTab(this.defaultTabValue || "generate")
    this.syncSelectedEventDetails()
    this.syncHashtagMode()
  }

  selectEvent() {
    this.syncSelectedEventDetails()
  }

  hashtagModeChanged() {
    this.syncHashtagMode()
  }

  syncHashtagMode() {
    if (!this.hasHashtagCountTarget) return

    const mode = this.selectedHashtagMode()
    const enableCount = this.activeTab === "proofread" || mode === "ai"
    this.hashtagCountTarget.disabled = !enableCount
  }

  selectedHashtagMode() {
    return this.hasHashtagModeTarget ? this.hashtagModeTarget.value : "registered_only"
  }

  syncSelectedEventDetails() {
    const selectedId = this.selectedEventId()
    this.eventDetailsTargets.forEach((panel) => {
      panel.hidden = !selectedId || panel.dataset.eventId !== selectedId
    })
  }

  selectedEventId() {
    return this.hasEventSelectTarget ? this.eventSelectTarget.value : ""
  }

  preventFormSubmit(event) {
    event.preventDefault()
  }

  selectTab(event) {
    const tab = event.currentTarget.dataset.tab
    if (tab) this.activateTab(tab)
  }

  activateTab(tab) {
    this.activeTab = tab

    this.tabButtonTargets.forEach((button) => {
      const active = button.dataset.tab === tab
      button.setAttribute("aria-selected", active ? "true" : "false")
      button.classList.toggle("bg-indigo-600", active)
      button.classList.toggle("text-white", active)
      button.classList.toggle("border-indigo-600", active)
      button.classList.toggle("bg-white", !active)
      button.classList.toggle("text-gray-700", !active)
      button.classList.toggle("border-gray-300", !active)
      button.classList.toggle("hover:bg-gray-50", !active)
    })

    this.panelTargets.forEach((panel) => {
      panel.hidden = panel.dataset.tab !== tab
    })

    if (this.hasCandidateCountGroupTarget) {
      this.candidateCountGroupTarget.hidden = tab === "proofread"
    }
    if (this.hasHashtagModeGroupTarget) {
      this.hashtagModeGroupTarget.hidden = tab === "proofread"
    }
    this.syncHashtagMode()
  }

  async generateFromEvent() {
    if (!this.canExecute()) return

    const payload = {
      assistant: {
        generation_mode: "generate",
        event_id: this.selectedEventId(),
        announcement_instruction: this.hasAnnouncementInstructionTarget ? this.announcementInstructionTarget.value : "",
        hashtag_mode: this.selectedHashtagMode(),
        ...this.commonStylePayload(true)
      }
    }

    await this.performRequest(this.generateUrlValue, payload, this.i18nValue.generating)
  }

  async generateFromBullets() {
    if (!this.canExecute()) return

    const bulletText = this.hasBulletPointsTarget ? this.bulletPointsTarget.value.trim() : ""
    if (!bulletText) {
      this.showError(this.i18nValue.bulletPointsRequired)
      if (this.hasBulletPointsTarget) this.bulletPointsTarget.focus()
      return
    }

    const payload = {
      assistant: {
        generation_mode: "from_bullets",
        event_id: this.selectedEventId(),
        hashtag_mode: this.selectedHashtagMode(),
        bullet_points: this.bulletPointsTarget.value,
        use_project_event_info: this.hasBulletUseProjectInfoTarget && this.bulletUseProjectInfoTarget.checked ? "1" : "0",
        ...this.commonStylePayload(true)
      }
    }

    await this.performRequest(this.generateUrlValue, payload, this.i18nValue.generating)
  }

  async proofreadDraft() {
    if (!this.canExecute()) return

    const draftMessage = this.hasBodyTarget ? this.bodyTarget.value.trim() : ""
    if (!draftMessage) {
      this.showError(this.i18nValue.draftMessageRequired)
      if (this.hasBodyTarget) this.bodyTarget.focus()
      return
    }

    const payload = {
      assistant: {
        draft_message: this.bodyTarget.value,
        proofread_level: this.hasProofreadLevelTarget ? this.proofreadLevelTarget.value : "standard",
        event_id: this.selectedEventId(),
        use_project_event_info: this.hasProofreadUseProjectInfoTarget && this.proofreadUseProjectInfoTarget.checked ? "1" : "0",
        ...this.commonStylePayload(false)
      }
    }

    await this.performRequest(this.proofreadUrlValue, payload, this.i18nValue.proofreading)
  }

  async regenerateCandidate(jobId, candidateId, instructionInput, generationMode, context = {}) {
    if (!this.canExecute()) return

    const instruction = instructionInput.value.trim()
    if (!instruction) {
      this.showError(this.i18nValue.additionalInstructionRequired)
      instructionInput.focus()
      return
    }

    const payload = {
      assistant: {
        job_id: jobId,
        candidate_id: candidateId,
        generation_mode: generationMode || "",
        event_id: context.eventId ?? "",
        use_project_event_info: context.useProjectEventInfo === false ? "0" : "1",
        hashtag_mode: generationMode === "proofread" ? "" : this.selectedHashtagMode(),
        source_hashtag_mode: generationMode === "proofread" ? "" : (context.hashtagMode || ""),
        style_preset_id: context.stylePresetId || "",
        additional_instruction: instruction,
        candidate_count: this.hasCandidateCountTarget ? this.candidateCountTarget.value : "2",
        style_parameters: this.styleParametersPayload()
      }
    }

    await this.performRequest(this.regenerateUrlValue, payload, this.i18nValue.regenerating)
  }

  applyCandidate(bodyText) {
    if (!this.hasBodyTarget) return

    this.bodyTarget.value = bodyText
    this.bodyTarget.dispatchEvent(new Event("input", { bubbles: true }))
    this.bodyTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.bodyTarget.focus()
    this.clearError()
    this.showStatus(this.i18nValue.applied, "success")
  }

  canExecute() {
    if (!this.configuredValue) {
      this.showError(this.i18nValue.notConfigured)
      return false
    }
    return !this.busy
  }

  commonStylePayload(includeCandidateCount) {
    const data = {
      style_preset_id: this.hasStylePresetTarget ? this.stylePresetTarget.value : "",
      style_instruction: this.hasStyleInstructionTarget ? this.styleInstructionTarget.value : "",
      style_parameters: this.styleParametersPayload()
    }
    if (includeCandidateCount && this.hasCandidateCountTarget) {
      data.candidate_count = this.candidateCountTarget.value
    }
    return data
  }

  styleParametersPayload() {
    const hashtagCount = this.hasHashtagCountTarget && !this.hashtagCountTarget.disabled
      ? this.hashtagCountTarget.value
      : ""
    return {
      tone: this.hasToneTarget ? this.toneTarget.value : "",
      writing_style: this.hasWritingStyleTarget ? this.writingStyleTarget.value : "",
      length: this.hasLengthTarget ? this.lengthTarget.value : "",
      emoji_amount: this.hasEmojiAmountTarget ? this.emojiAmountTarget.value : "",
      hashtag_count: hashtagCount,
      output_language: this.hasOutputLanguageTarget ? this.outputLanguageTarget.value : ""
    }
  }

  async performRequest(url, payload, loadingMessage) {
    this.setBusy(true, loadingMessage)
    this.clearError()

    try {
      const response = await fetch(url, {
        method: "POST",
        credentials: "same-origin",
        headers: {
          "Content-Type": "application/json",
          "Accept": "application/json",
          "X-CSRF-Token": this.csrfToken()
        },
        body: JSON.stringify(payload)
      })

      let data = null
      try {
        data = await response.json()
      } catch (_parseError) {
        data = null
      }

      if (!response.ok || !data || !data.ok) {
        const message = (data && data.error) || this.i18nValue.networkError
        this.showError(message)
        return
      }

      this.clearStatus()
      this.renderResult(data.result)
    } catch (_networkError) {
      this.showError(this.i18nValue.networkError)
    } finally {
      this.setBusy(false)
    }
  }

  setBusy(busy, message = "") {
    this.busy = busy
    this.actionButtonTargets.forEach((button) => {
      button.disabled = busy || !this.configuredValue
    })
    if (this.hasResultsTarget) {
      this.resultsTarget.querySelectorAll("button[data-assistant-dynamic-button]").forEach((button) => {
        button.disabled = busy || !this.configuredValue
      })
    }

    if (busy && message) {
      this.showStatus(message, "loading")
    } else if (!busy && this.hasStatusTarget && this.statusTarget.dataset.state === "loading") {
      this.clearStatus()
    }
  }

  showStatus(message, state) {
    if (!this.hasStatusTarget) return

    this.statusTarget.hidden = false
    this.statusTarget.dataset.state = state
    this.statusTarget.textContent = message
    this.statusTarget.className = state === "success"
      ? "rounded border border-green-200 bg-green-50 px-3 py-2 text-xs font-medium text-green-800"
      : "rounded border border-indigo-200 bg-indigo-50 px-3 py-2 text-xs font-medium text-indigo-800"
  }

  clearStatus() {
    if (!this.hasStatusTarget) return

    this.statusTarget.hidden = true
    this.statusTarget.dataset.state = ""
    this.statusTarget.textContent = ""
  }

  showError(message) {
    this.clearStatus()
    if (!this.hasErrorTarget) return

    this.errorTarget.hidden = false
    this.errorTarget.textContent = message
  }

  clearError() {
    if (!this.hasErrorTarget) return

    this.errorTarget.hidden = true
    this.errorTarget.textContent = ""
  }

  renderResult(result) {
    if (!this.hasResultsTarget) return

    this.resultsTarget.replaceChildren()
    this.resultsTarget.hidden = false

    const container = document.createElement("div")
    container.className = "space-y-3"

    const header = document.createElement("div")
    header.className = "flex flex-wrap items-center justify-between gap-2"
    const heading = document.createElement("h4")
    heading.className = "text-xs font-bold text-gray-800"
    const candidates = Array.isArray(result.candidates) ? result.candidates : []
    heading.textContent = result.generation_mode === "proofread"
      ? this.i18nValue.proofreadHeading
      : this.i18nValue.resultsHeading.replace("%{count}", String(candidates.length))
    header.appendChild(heading)
    container.appendChild(header)

    if (Array.isArray(result.warnings) && result.warnings.length > 0) {
      container.appendChild(this.buildWarningsBox(result.warnings))
    }

    candidates.forEach((candidate, index) => {
      container.appendChild(this.buildCandidateCard(result, candidate, index))
    })

    this.resultsTarget.appendChild(container)
  }

  buildCandidateCard(result, candidate, index) {
    const card = document.createElement("div")
    card.className = "rounded border border-gray-200 bg-white p-3 space-y-2.5 shadow-xs"
    card.dataset.assistantCandidateCard = "true"

    const topRow = document.createElement("div")
    topRow.className = "flex flex-wrap items-center justify-between gap-2 border-b border-gray-100 pb-2"

    const meta = document.createElement("div")
    meta.className = "flex flex-wrap items-center gap-2"

    const title = document.createElement("span")
    title.className = "text-xs font-semibold text-gray-800"
    title.textContent = result.generation_mode === "proofread"
      ? this.i18nValue.proofreadHeading
      : this.i18nValue.optionLabel.replace("%{index}", String(index + 1))
    meta.appendChild(title)

    const lengthBadge = document.createElement("span")
    lengthBadge.className = "rounded bg-gray-100 px-2 py-0.5 text-xs text-gray-600"
    lengthBadge.textContent = this.i18nValue.lengthBadge.replace("%{length}", String(candidate.length ?? 0))
    meta.appendChild(lengthBadge)

    const applyButton = document.createElement("button")
    applyButton.type = "button"
    applyButton.dataset.assistantDynamicButton = "true"
    applyButton.className = "cursor-pointer rounded bg-green-700 px-3 py-1 text-xs font-semibold text-white hover:bg-green-800 disabled:opacity-50"
    applyButton.textContent = this.i18nValue.applyAction
    applyButton.addEventListener("click", () => this.applyCandidate(candidate.body || ""))

    topRow.appendChild(meta)
    topRow.appendChild(applyButton)
    card.appendChild(topRow)

    const bodyEl = document.createElement("p")
    bodyEl.className = "whitespace-pre-wrap text-sm text-gray-900"
    bodyEl.textContent = candidate.body || ""
    card.appendChild(bodyEl)

    if (Array.isArray(candidate.hashtags) && candidate.hashtags.length > 0) {
      const tagsRow = document.createElement("div")
      tagsRow.className = "flex flex-wrap gap-1"
      candidate.hashtags.forEach((tag) => {
        const chip = document.createElement("span")
        chip.className = "rounded bg-indigo-50 px-1.5 py-0.5 text-xs text-indigo-700"
        chip.textContent = tag
        tagsRow.appendChild(chip)
      })
      card.appendChild(tagsRow)
    }

    if (Array.isArray(candidate.warnings) && candidate.warnings.length > 0) {
      card.appendChild(this.buildWarningsBox(candidate.warnings))
    }

    if (Array.isArray(candidate.bullet_reflections) && candidate.bullet_reflections.length > 0) {
      card.appendChild(this.buildBulletReflectionsBox(candidate.bullet_reflections))
    }

    if (Array.isArray(candidate.changes)) {
      card.appendChild(this.buildChangesBox(candidate.changes))
    }

    if (result.job_id) {
      card.appendChild(this.buildRegenerateBox(result, candidate.candidate_id))
    }

    return card
  }

  buildWarningsBox(warnings) {
    const box = document.createElement("div")
    box.className = "rounded border border-amber-200 bg-amber-50 p-2 text-xs text-amber-900 space-y-1"

    const heading = document.createElement("p")
    heading.className = "font-semibold"
    heading.textContent = this.i18nValue.warningsHeading
    box.appendChild(heading)

    const list = document.createElement("ul")
    list.className = "list-disc pl-4 space-y-0.5"
    warnings.forEach((warning) => {
      const li = document.createElement("li")
      li.textContent = formatAssistantWarning(warning, this.i18nValue)
      list.appendChild(li)
    })
    box.appendChild(list)
    return box
  }

  buildBulletReflectionsBox(reflections) {
    const box = document.createElement("div")
    box.className = "rounded border border-gray-200 bg-gray-50 p-2 text-xs text-gray-700 space-y-1"

    const heading = document.createElement("p")
    heading.className = "font-semibold text-gray-800"
    heading.textContent = this.i18nValue.bulletsHeading
    box.appendChild(heading)

    const list = document.createElement("ul")
    list.className = "space-y-1"
    reflections.forEach((item) => {
      const li = document.createElement("li")
      li.className = "flex flex-wrap items-center gap-1.5"

      const badge = document.createElement("span")
      const reflected = item.status === "reflected"
      badge.className = reflected
        ? "rounded bg-green-100 px-1.5 py-0.5 font-medium text-green-800"
        : "rounded bg-amber-100 px-1.5 py-0.5 font-medium text-amber-800"
      badge.textContent = reflected ? this.i18nValue.bulletReflected : this.i18nValue.bulletNotReflected
      li.appendChild(badge)

      const text = document.createElement("span")
      text.textContent = item.text ? `${item.index}. ${item.text}` : `#${item.index}`
      li.appendChild(text)

      list.appendChild(li)
    })
    box.appendChild(list)
    return box
  }

  buildChangesBox(changes) {
    const box = document.createElement("div")
    box.className = "rounded border border-blue-100 bg-blue-50/50 p-2 text-xs text-gray-700 space-y-1"

    const heading = document.createElement("p")
    heading.className = "font-semibold text-gray-800"
    heading.textContent = this.i18nValue.changesHeading
    box.appendChild(heading)

    if (changes.length === 0) {
      const empty = document.createElement("p")
      empty.className = "text-gray-600"
      empty.textContent = this.i18nValue.noChanges
      box.appendChild(empty)
      return box
    }

    const list = document.createElement("ul")
    list.className = "space-y-1"
    changes.forEach((change) => {
      const li = document.createElement("li")
      const before = change.before ? `「${change.before}」` : this.i18nValue.emptyText
      const after = change.after ? `「${change.after}」` : this.i18nValue.emptyText
      const reason = change.reason ? ` — ${change.reason}` : ""
      li.textContent = `${before} → ${after}${reason}`
      list.appendChild(li)
    })
    box.appendChild(list)
    return box
  }

  buildRegenerateBox(result, candidateId) {
    const jobId = result.job_id
    const generationMode = result.generation_mode
    const context = {
      eventId: result.event_id != null ? String(result.event_id) : "",
      useProjectEventInfo: result.use_project_event_info !== false,
      hashtagMode: result.hashtag_mode || "",
      stylePresetId: result.style_preset_id || ""
    }

    const details = document.createElement("details")
    details.className = "border-t border-gray-100 pt-2"

    const summary = document.createElement("summary")
    summary.className = "cursor-pointer text-xs font-medium text-indigo-700 hover:underline"
    summary.textContent = this.i18nValue.regenerateToggle
    details.appendChild(summary)

    const row = document.createElement("div")
    row.className = "mt-2 flex flex-wrap items-center gap-2"

    const input = document.createElement("input")
    input.type = "text"
    input.maxLength = 500
    input.placeholder = this.i18nValue.regeneratePlaceholder
    input.className = "min-w-0 flex-1 rounded border border-gray-300 bg-white px-2.5 py-1.5 text-xs focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500"
    input.addEventListener("keydown", (event) => {
      if (event.key === "Enter") {
        event.preventDefault()
        this.regenerateCandidate(jobId, candidateId, input, generationMode, context)
      }
    })

    const button = document.createElement("button")
    button.type = "button"
    button.dataset.assistantDynamicButton = "true"
    button.className = "cursor-pointer rounded border border-indigo-600 bg-white px-3 py-1.5 text-xs font-semibold text-indigo-700 hover:bg-indigo-50 disabled:opacity-50"
    button.textContent = this.i18nValue.regenerateSubmit
    button.addEventListener("click", () => this.regenerateCandidate(jobId, candidateId, input, generationMode, context))

    row.appendChild(input)
    row.appendChild(button)
    details.appendChild(row)
    return details
  }

  csrfToken() {
    const meta = document.querySelector('meta[name="csrf-token"]')
    return meta ? meta.content : ""
  }
}
