import assert from "node:assert/strict"
import { test } from "node:test"
import { scheduleTime } from "../../app/javascript/controllers/schedule_time.js"

test("all presets use the current JST date and time", () => {
  const now = new Date("2026-12-07T09:16:42Z")
  const expected = {
    one_hour: "2026-12-07T19:16",
    one_day: "2026-12-08T18:16",
    three_days: "2026-12-10T18:16",
    today_20: "2026-12-07T20:00",
    tomorrow_10: "2026-12-08T10:00",
    tomorrow_20: "2026-12-08T20:00"
  }

  for (const [preset, value] of Object.entries(expected)) {
    assert.equal(scheduleTime(preset, now), value)
  }
})

test("presets cross midnight, leap day, and year end", () => {
  const leapDay = new Date("2028-02-28T15:45:00Z")
  assert.equal(scheduleTime("today_20", leapDay), "2028-02-29T20:00")
  assert.equal(scheduleTime("tomorrow_10", leapDay), "2028-03-01T10:00")

  const yearEnd = new Date("2026-12-31T14:30:00Z")
  assert.equal(scheduleTime("one_hour", yearEnd), "2027-01-01T00:30")
  assert.equal(scheduleTime("three_days", yearEnd), "2027-01-03T23:30")
  assert.equal(scheduleTime("today_20", yearEnd), "2026-12-31T20:00")
  assert.equal(scheduleTime("tomorrow_20", yearEnd), "2027-01-01T20:00")
})