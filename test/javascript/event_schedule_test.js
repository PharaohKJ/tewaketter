import assert from "node:assert/strict"
import { test } from "node:test"
import {
  calculateAutoEndDatetime,
  formatDatetimeLocal,
  isEndBeforeStart,
  parseDatetimeLocal
} from "../../app/javascript/controllers/event_schedule.js"

test("sets end datetime to start + 8 hours when end datetime is blank", () => {
  const sameDay = calculateAutoEndDatetime({
    previousStartsAt: null,
    newStartsAt: "2027-01-09T10:00",
    currentEndsAt: ""
  })
  assert.equal(sameDay.mode, "default_duration")
  assert.equal(sameDay.endsAt, "2027-01-09T18:00")

  // Crosses midnight, leap day, and year end
  const crossMidnight = calculateAutoEndDatetime({
    previousStartsAt: null,
    newStartsAt: "2027-01-09T19:00",
    currentEndsAt: ""
  })
  assert.equal(crossMidnight.endsAt, "2027-01-10T03:00")

  const leapDay = calculateAutoEndDatetime({
    previousStartsAt: null,
    newStartsAt: "2028-02-28T20:00",
    currentEndsAt: ""
  })
  assert.equal(leapDay.endsAt, "2028-02-29T04:00")

  const yearEnd = calculateAutoEndDatetime({
    previousStartsAt: null,
    newStartsAt: "2026-12-31T21:30",
    currentEndsAt: ""
  })
  assert.equal(yearEnd.endsAt, "2027-01-01T05:30")
})

test("preserves offset between previous start datetime and current end datetime", () => {
  const shifted = calculateAutoEndDatetime({
    previousStartsAt: "2027-01-09T19:00",
    newStartsAt: "2027-01-10T10:30",
    currentEndsAt: "2027-01-09T21:00"
  })
  assert.equal(shifted.mode, "offset")
  assert.equal(shifted.offsetMinutes, 120)
  assert.equal(shifted.endsAt, "2027-01-10T12:30")

  // Multi-day event offset (27/01/08 10:00 - 27/01/09 18:00 = 32h)
  const multiDay = calculateAutoEndDatetime({
    previousStartsAt: "2027-01-08T10:00",
    newStartsAt: "2027-02-01T09:00",
    currentEndsAt: "2027-01-09T18:00"
  })
  assert.equal(multiDay.mode, "offset")
  assert.equal(multiDay.endsAt, "2027-02-02T17:00")
})

test("keeps existing end datetime when no previous start datetime exists", () => {
  const kept = calculateAutoEndDatetime({
    previousStartsAt: null,
    newStartsAt: "2027-01-09T19:00",
    currentEndsAt: "2027-01-09T21:00"
  })
  assert.equal(kept.mode, "keep")
  assert.equal(kept.endsAt, "2027-01-09T21:00")
})

test("detects when end datetime is earlier than start datetime", () => {
  assert.equal(isEndBeforeStart("2027-01-09T19:00", "2027-01-09T18:59"), true)
  assert.equal(isEndBeforeStart("2027-01-09T19:00", "2027-01-09T19:00"), false)
  assert.equal(isEndBeforeStart("2027-01-09T19:00", "2027-01-09T21:00"), false)
  assert.equal(isEndBeforeStart("2027-01-09T19:00", ""), false)
  assert.equal(isEndBeforeStart("", "2027-01-09T21:00"), false)
})

test("rejects invalid datetime-local strings and formats valid timestamps", () => {
  assert.equal(parseDatetimeLocal(""), null)
  assert.equal(parseDatetimeLocal("2027-02-30T10:00"), null)
  assert.equal(parseDatetimeLocal("2027-13-01T10:00"), null)
  assert.equal(parseDatetimeLocal("not-a-date"), null)

  const parsed = parseDatetimeLocal("2027-01-09T19:00")
  assert.equal(formatDatetimeLocal(parsed), "2027-01-09T19:00")
})
