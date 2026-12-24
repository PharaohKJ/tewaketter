const ISO_DATETIME_PATTERN = /^(\d{4})-(\d{2})-(\d{2})[Tt](\d{2}):(\d{2})(?::\d{2}(?:\.\d+)?)?(?:[Zz]|[+-]\d{2}:\d{2})?$/

const JA_WEEKDAYS = ["日", "月", "火", "水", "木", "金", "土"]
const EN_WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

export function formatEventValue(rawValue, locale = "ja") {
  if (typeof rawValue !== "string") return String(rawValue ?? "")

  const trimmed = rawValue.trim()
  const match = ISO_DATETIME_PATTERN.exec(trimmed)
  if (!match) return trimmed

  const year = Number(match[1])
  const month = Number(match[2])
  const day = Number(match[3])
  const hour = match[4]
  const minute = match[5]
  const wdayIndex = new Date(Date.UTC(year, month - 1, day)).getUTCDay()

  if (locale === "en") {
    return `${match[1]}-${match[2]}-${match[3]} (${EN_WEEKDAYS[wdayIndex]}) ${hour}:${minute}`
  }

  return `${match[1]}/${match[2]}/${match[3]}(${JA_WEEKDAYS[wdayIndex]}) ${hour}:${minute}`
}

function fieldLabel(fieldName, i18n) {
  const labels = (i18n && i18n.warningFieldLabels) || {}
  return labels[fieldName] || fieldName
}

function valueTypeLabel(valueType, i18n) {
  const labels = (i18n && i18n.warningValueTypeLabels) || {}
  return labels[valueType] || ""
}

function interpolateTemplate(template, replacements) {
  return template.replace(/%\{(\w+)\}/g, (match, key) => (
    Object.prototype.hasOwnProperty.call(replacements, key) ? replacements[key] : match
  ))
}

function formatExpectedPairs(eventField, eventValues, locale, i18n) {
  const fields = typeof eventField === "string"
    ? eventField.split(",").map((item) => item.trim()).filter(Boolean)
    : []
  const values = Array.isArray(eventValues) ? eventValues : []

  if (values.length === 0) {
    return fields.map((name) => fieldLabel(name, i18n)).join(" / ")
  }

  const seen = new Set()
  const parts = []

  values.forEach((raw, index) => {
    const formatted = formatEventValue(raw, locale)
    const field = fields[index]
    const entry = field && (values.length > 1 || fields.length > 1)
      ? `${fieldLabel(field, i18n)}: ${formatted}`
      : formatted
    if (!seen.has(entry)) {
      seen.add(entry)
      parts.push(entry)
    }
  })

  return parts.join(" / ")
}

export function formatAssistantWarning(warning, i18n = {}) {
  if (!warning) return ""

  const locale = i18n.locale || "ja"
  const consistency = warning.consistency

  if (warning.kind === "consistency" && consistency) {
    const expected = formatExpectedPairs(
      consistency.event_field,
      consistency.event_values,
      locale,
      i18n
    )

    if (consistency.kind === "mismatch" && consistency.matched_text && expected) {
      const typeLabel = valueTypeLabel(consistency.value_type, i18n)
      const template = typeLabel && i18n.consistencyMismatchWithType
        ? i18n.consistencyMismatchWithType
        : i18n.consistencyMismatch
      if (template) {
        return interpolateTemplate(template, {
          matched: consistency.matched_text,
          type: typeLabel,
          expected
        })
      }
    }

    if (consistency.kind === "missing") {
      const fieldText = fieldLabel(consistency.event_field || "", i18n)
      if (expected && i18n.consistencyMissingWithValue) {
        return interpolateTemplate(i18n.consistencyMissingWithValue, {
          field: fieldText,
          expected
        })
      }
      if (fieldText && i18n.consistencyMissing) {
        return interpolateTemplate(i18n.consistencyMissing, {
          field: fieldText
        })
      }
    }
  }

  const parts = [warning.kind, warning.message].filter(Boolean)
  if (consistency) {
    const detail = [consistency.kind, consistency.event_field].filter(Boolean).join(" / ")
    if (detail) parts.push(`(${detail})`)
  }
  return parts.join(": ")
}
