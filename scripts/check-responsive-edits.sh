#!/usr/bin/env bash
#
# check-responsive-edits.sh: no view waits on the model before the screen
# changes.
#
#   scripts/check-responsive-edits.sh              check App/ and AlarmsWidget/
#   scripts/check-responsive-edits.sh --self-test  prove the check can fail
#
# Every edit shows on the tap, and abera.tech hears of it after. The model
# lays the change over the state at once and takes it back off when
# abera.tech refuses it (App/AppModel.swift, `edit` and `tap`). A view that
# awaits the model before it closes a sheet or shows a result makes the
# person wait on a network round trip. On 2026-12-14 an event's Save, Add,
# and Delete each waited on abera.tech, and Neb could see it.
#
# In the views (every file but App/AppModel.swift) this fails on:
#
#   - `if await model.`, `guard await model.`, or `if let x = await model.`:
#     the view branches on the answer.
#   - `dismiss()` or `done()` after `await model.` inside one `Task { }`:
#     the sheet closes only after the answer.
#   - `.disabled(` naming `model.busy`: the control waits on every request.
#
# A line that waits on the phone itself, such as AlarmKit or a photo read,
# carries `// waits:` and the reason, on the line or the line above.

set -euo pipefail
cd "$(dirname "$0")/.."

# check_file <file>: print each offending line; exit 1 if any.
check_file() {
  awk '
    function report(why) { printf "%s:%d: %s\n  %s\n", FILENAME, FNR, why, $0; bad = 1 }
    {
      allowed = ($0 ~ /\/\/ waits:/) || (prev ~ /\/\/ waits:/)
      line = $0
      sub(/\/\/.*$/, "", line)
      if (!allowed && line ~ /(if|guard)[[:space:]]+(let[[:space:]]+[A-Za-z_]+[[:space:]]*=[[:space:]]*)?await[[:space:]]+model\./)
        report("the view branches on the model'"'"'s answer")
      if (!allowed && line ~ /\.disabled\(.*model\.busy/)
        report("a control waits on every request")
      if (intask) {
        if (line ~ /await[[:space:]]+model\./) awaited = 1
        if (awaited && !allowed && line ~ /(dismiss|done)\(\)/)
          report("the sheet closes only after the model answers")
      }
      if (!intask && line ~ /Task[[:space:]]*\{/) { intask = 1; depth = 0; awaited = 0 }
      if (intask) {
        opens = gsub(/\{/, "{", line); closes = gsub(/\}/, "}", line)
        depth += opens - closes
        if (depth <= 0) intask = 0
      }
      prev = $0
    }
    END { exit bad }
  ' "$1"
}

check() { # check <root>
  local status=0 file
  while IFS= read -r file; do
    case "$file" in */App/AppModel.swift) continue ;; esac
    check_file "$file" || status=1
  done < <(find "$1/App" "$1/AlarmsWidget" -name '*.swift' 2>/dev/null | LC_ALL=C sort)
  if [ "$status" -ne 0 ]; then
    echo "error: an edit waits on abera.tech before the screen changes. Show it on the tap: see scripts/check-responsive-edits.sh." >&2
  fi
  return "$status"
}

self_test() {
  local plant failures=0
  plant="$(mktemp -d)"
  trap 'rm -rf "$plant"' RETURN
  mkdir -p "$plant/App"

  expect() { # expect <status> <description> <swift>
    printf '%s\n' "$3" >"$plant/App/View.swift"
    local got=0
    check "$plant" >/dev/null 2>&1 || got=$?
    if [ "$got" -ne "$1" ]; then
      echo "self-test FAIL: $2 (exit $got, wanted $1)" >&2
      failures=$((failures + 1))
    else
      echo "self-test ok: $2"
    fi
  }

  expect 1 "a Save that closes on the answer fails" '
Button("Save") {
    Task {
        if await model.updateEvent(edit) { dismiss() }
    }
}'
  expect 1 "a guard on the answer fails" '
Task {
    guard await model.saveRoutine(id: id, draft) else { return }
}'
  expect 1 "a dismiss after the await in the same Task fails" '
Button("Save") {
    Task {
        await model.savePhoneSettings(settings)
        if model.settingsError == nil { dismiss() }
    }
}'
  expect 1 "a done() after the await fails" '
Task {
    await model.deleteEvent(alert, scope: scope)
    done()
}'
  expect 1 "a control disabled while busy fails" '
Button("Add") { }
    .disabled(!problems.isEmpty || model.busy)'
  expect 0 "a Save that closes on the tap passes" '
Button("Save") {
    Task { await model.updateEvent(edit) }
    dismiss()
}'
  expect 0 "a dismiss after the Task closes passes" '
Button("Save") {
    Task {
        await model.saveRoutine(id: id, draft)
        await model.deleteRoutine(alarm)
    }
    dismiss()
}'
  expect 0 "a marked wait on the phone passes" '
Task {
    // waits: AlarmKit answers on the phone.
    if await model.startTimer(length, label: label) { dismiss() }
}'
  expect 0 "a mention in a comment passes" '
// Never write: if await model.save() { dismiss() }
Button("Save") { }'

  printf '%s\n' 'Task { if await model.save() { dismiss() } }' >"$plant/App/AppModel.swift"
  expect 0 "the model itself is not a view" 'Button("Save") { }'

  if [ "$failures" -ne 0 ]; then
    echo "self-test: $failures case(s) failed" >&2
    return 1
  fi
  echo "self-test: all cases passed"
}

case "${1:-}" in
  --self-test) self_test ;;
  "") check . ;;
  *)
    echo "usage: $0 [--self-test]" >&2
    exit 2
    ;;
esac
