export const DEFAULT_EVENT_DURATION_MINUTES = 8 * 60

const DATETIME_LOCAL_PATTERN = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?$/

export function parseDatetimeLocal(value) {
  if (typeof value !== "string") return null
  const trimmed = value.trim()
  const match = DATETIME_LOCAL_PATTERN.exec(trimmed)
  if (!match) return null

  const year = Number(match[1])
  const month = Number(match[2])
  const day = Number(match[3])
  const hour = Number(match[4])
  const minute = Number(match[5])

  if (month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59) {
    return null
  }

  const timestamp = Date.UTC(year, month - 1, day, hour, minute)
  const check = new Date(timestamp)
  if (
    check.getUTCFullYear() !== year ||
    check.getUTCMonth() !== month - 1 ||
    check.getUTCDate() !== day ||
    check.getUTCHours() !== hour ||
    check.getUTCMinutes() !== minute
  ) {
    return null
  }

  return timestamp
}

export function formatDatetimeLocal(timestamp) {
  if (!Number.isFinite(timestamp)) return ""

  const date = new Date(timestamp)
  const year = String(date.getUTCFullYear()).padStart(4, "0")
  const month = String(date.getUTCMonth() + 1).padStart(2, "0")
  const day = String(date.getUTCDate()).padStart(2, "0")
  const hour = String(date.getUTCHours()).padStart(2, "0")
  const minute = String(date.getUTCMinutes()).padStart(2, "0")

  return `${year}-${month}-${day}T${hour}:${minute}`
}

export function calculateAutoEndDatetime({
  previousStartsAt,
  newStartsAt,
  currentEndsAt,
  defaultDurationMinutes = DEFAULT_EVENT_DURATION_MINUTES
}) {
  const newStartMs = parseDatetimeLocal(newStartsAt)
  if (newStartMs === null) {
    return { endsAt: currentEndsAt || "", mode: "none", offsetMinutes: null }
  }

  const currentEndMs = parseDatetimeLocal(currentEndsAt)
  if (currentEndMs !== null) {
    const prevStartMs = parseDatetimeLocal(previousStartsAt)
    if (prevStartMs !== null) {
      const offsetMs = currentEndMs - prevStartMs
      return {
        endsAt: formatDatetimeLocal(newStartMs + offsetMs),
        mode: "offset",
        offsetMinutes: Math.round(offsetMs / 60000)
      }
    }

    return { endsAt: currentEndsAt, mode: "keep", offsetMinutes: null }
  }

  const durationMs = defaultDurationMinutes * 60 * 1000
  return {
    endsAt: formatDatetimeLocal(newStartMs + durationMs),
    mode: "default_duration",
    offsetMinutes: defaultDurationMinutes
  }
}

export function isEndBeforeStart(startsAt, endsAt) {
  const startMs = parseDatetimeLocal(startsAt)
  const endMs = parseDatetimeLocal(endsAt)
  if (startMs === null || endMs === null) return false

  return endMs < startMs
}
