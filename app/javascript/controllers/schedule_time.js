export function scheduleTime(preset, now = new Date()) {
  const time = new Date(now.getTime() + 9 * 60 * 60 * 1000)

  switch (preset) {
    case "one_hour":
      time.setUTCHours(time.getUTCHours() + 1)
      break
    case "one_day":
      time.setUTCDate(time.getUTCDate() + 1)
      break
    case "three_days":
      time.setUTCDate(time.getUTCDate() + 3)
      break
    case "today_20":
      time.setUTCHours(20, 0, 0, 0)
      break
    case "tomorrow_10":
    case "tomorrow_20":
      time.setUTCDate(time.getUTCDate() + 1)
      time.setUTCHours(preset === "tomorrow_10" ? 10 : 20, 0, 0, 0)
      break
  }

  return time.toISOString().slice(0, 16)
}