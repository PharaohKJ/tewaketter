import assert from "node:assert/strict"
import { test } from "node:test"
import {
  formatAssistantWarning,
  formatEventValue
} from "../../app/javascript/controllers/assistant_warnings.js"

const JA_I18N = {
  locale: "ja",
  consistencyMismatch: "本文の「%{matched}」が設定値（%{expected}）と一致しません。",
  consistencyMismatchWithType: "本文の「%{matched}」が設定された%{type}（%{expected}）と一致しません。",
  consistencyMissing: "設定された%{field}が本文に記載されていません。",
  consistencyMissingWithValue: "設定された%{field}（%{expected}）が本文に記載されていません。",
  warningFieldLabels: {
    start_at: "開始日時",
    starts_at: "開始日時",
    end_at: "終了日時",
    ends_at: "終了日時",
    url: "URL"
  },
  warningValueTypeLabels: {
    date: "日付・曜日",
    time: "時刻",
    url: "URL"
  }
}

const EN_I18N = {
  locale: "en",
  consistencyMismatch: "Text \"%{matched}\" does not match configured value (%{expected}).",
  consistencyMismatchWithType: "Text \"%{matched}\" does not match configured %{type} (%{expected}).",
  consistencyMissing: "Configured %{field} is missing from the post body.",
  consistencyMissingWithValue: "Configured %{field} (%{expected}) is missing from the post body.",
  warningFieldLabels: {
    start_at: "Start time",
    starts_at: "Start time",
    end_at: "End time",
    ends_at: "End time",
    url: "URL"
  },
  warningValueTypeLabels: {
    date: "date/weekday",
    time: "time",
    url: "URL"
  }
}

test("formats ISO 8601 datetime values with accurate calendar weekday regardless of host timezone", () => {
  assert.equal(formatEventValue("2027-01-09T19:00:00+09:00", "ja"), "2027/01/09(土) 19:00")
  assert.equal(formatEventValue("2027-01-09T19:00:00+09:00", "en"), "2027-01-09 (Sat) 19:00")
  assert.equal(formatEventValue("https://connpass.com/event/413813/", "ja"), "https://connpass.com/event/413813/")
})

test("formats consistency mismatch warning with matched text and weekday-annotated expected datetimes", () => {
  const warning = {
    kind: "consistency",
    message: "本文の日付・時刻・URL が Event_Info と一致しません",
    consistency: {
      kind: "mismatch",
      event_field: "start_at,end_at",
      event_values: ["2027-01-09T19:00:00+09:00", "2027-01-09T21:00:00+09:00"],
      value_type: "date",
      matched_text: "1月9日(火)"
    }
  }

  assert.equal(
    formatAssistantWarning(warning, JA_I18N),
    "本文の「1月9日(火)」が設定された日付・曜日（開始日時: 2027/01/09(土) 19:00 / 終了日時: 2027/01/09(土) 21:00）と一致しません。"
  )
  assert.equal(
    formatAssistantWarning(warning, EN_I18N),
    "Text \"1月9日(火)\" does not match configured date/weekday (Start time: 2027-01-09 (Sat) 19:00 / End time: 2027-01-09 (Sat) 21:00)."
  )
})

test("formats consistency missing warning with field label and expected URL or datetime", () => {
  const urlMissing = {
    kind: "consistency",
    message: "Event_Info の日付・時刻・URL が本文に記載されていません",
    consistency: {
      kind: "missing",
      event_field: "url",
      event_values: ["https://connpass.com/event/413813/"],
      value_type: null,
      matched_text: null
    }
  }
  assert.equal(
    formatAssistantWarning(urlMissing, JA_I18N),
    "設定されたURL（https://connpass.com/event/413813/）が本文に記載されていません。"
  )

  const startMissing = {
    kind: "consistency",
    message: "Event_Info の日付・時刻・URL が本文に記載されていません",
    consistency: {
      kind: "missing",
      event_field: "start_at",
      event_values: ["2027-01-09T19:00:00+09:00"],
      value_type: null,
      matched_text: null
    }
  }
  assert.equal(
    formatAssistantWarning(startMissing, JA_I18N),
    "設定された開始日時（2027/01/09(土) 19:00）が本文に記載されていません。"
  )
})

test("falls back cleanly for non-consistency warnings", () => {
  const lengthWarning = {
    kind: "length_exceeded",
    message: "登録済みハッシュタグを付与した結果、X の文字数上限（280）を超えています（現在 290）。"
  }
  assert.equal(
    formatAssistantWarning(lengthWarning, JA_I18N),
    "length_exceeded: 登録済みハッシュタグを付与した結果、X の文字数上限（280）を超えています（現在 290）。"
  )
})

test("inserts literal placeholder-like and replacement-pattern characters without re-interpolating", () => {
  const mismatchWarning = {
    kind: "consistency",
    message: "mismatch",
    consistency: {
      kind: "mismatch",
      event_field: "url",
      event_values: ["https://example.com/?cost=$&"],
      value_type: "url",
      matched_text: "%{expected} $&"
    }
  }
  assert.equal(
    formatAssistantWarning(mismatchWarning, JA_I18N),
    "本文の「%{expected} $&」が設定されたURL（https://example.com/?cost=$&）と一致しません。"
  )

  const missingWithValueWarning = {
    kind: "consistency",
    message: "missing",
    consistency: {
      kind: "missing",
      event_field: "%{expected}",
      event_values: ["https://example.com/$&"],
      value_type: null,
      matched_text: null
    }
  }
  assert.equal(
    formatAssistantWarning(missingWithValueWarning, JA_I18N),
    "設定された%{expected}（https://example.com/$&）が本文に記載されていません。"
  )

  const missingFieldOnlyWarning = {
    kind: "consistency",
    message: "missing",
    consistency: {
      kind: "missing",
      event_field: "$& %{field}",
      event_values: [],
      value_type: null,
      matched_text: null
    }
  }
  const missingOnlyI18n = { ...JA_I18N, consistencyMissingWithValue: undefined }
  assert.equal(
    formatAssistantWarning(missingFieldOnlyWarning, missingOnlyI18n),
    "設定された$& %{field}が本文に記載されていません。"
  )
})
