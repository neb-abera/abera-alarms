#!/usr/bin/env bash
#
# check-alarm-row.sh: one view draws an alarm, on the Agenda and on the
# Alarms tab.
#
#   scripts/check-alarm-row.sh              check App/ and AlarmsWidget/
#   scripts/check-alarm-row.sh --self-test  prove the check can fail
#
# On 2026-12-19 at 20:20 Neb said the same alarm had different actions on
# the Day view and the Alarms tab, and only one of them could collapse its
# steps. Four views drew an alarm then, and no two offered the same set of
# actions. He chose one shared row on 2026-12-21: App/AlarmRow.swift.
#
# This fails when:
#
#   - a view outside App/AlarmRow.swift marks a ring Done or Skipped, takes
#     the mark back, checks off a step, or opens and closes steps
#     (`model.mark(`, `model.unmark(`, `model.completeStep(`,
#     `model.undoStep(`, `model.toggleSteps(`). Those taps are the row's.
#     The allowed views below each do one job the row opens:
#       ConflictBox      a clash's own fix, drawn inside the row
#       ChecklistView    Steps, This Time and Next, a page of its own
#       CompletionSheet  a step's note, photo, and check-off sheet
#   - a view delays a ring or a reminder itself (`model.delay(`). The Delay
#     sheet does, through DelaySubject in App/RingButtons.swift, and so does
#     ConflictBox. A reminder had a menu of 5 to 60 minutes until 2027-01-02.
#   - a retired alarm-row view comes back by name: DayRingRow, DayStepRow,
#     RoutineRow, RingControlRow, StepsToggleRow, StepRows, or the
#     reminders' own buttons, GoOffButtons and GoOffMark.
#   - the Agenda (App/DayView.swift) or the Alarms tab
#     (App/RoutinesView.swift) does not draw its alarms with `AlarmRow(`.
#   - either of those two files holds a `TimelineView(`. The rows tick each
#     second in one of their own, and one around the list drew the whole
#     list with them: the Agenda froze for about 0.75 s at a time
#     (simulator, 2026-12-29). The list reads the minute from its own state.

set -euo pipefail
cd "$(dirname "$0")/.."

ALLOWED="ConflictBox ChecklistView CompletionSheet"
RETIRED="DayRingRow DayStepRow RoutineRow RingControlRow StepsToggleRow StepRows GoOffButtons GoOffMark"

# check_file <file>: print each offending line; exit 1 if any.
check_file() {
  awk -v allowed=" $ALLOWED " -v retired=" $RETIRED " '
    function report(why) { printf "%s:%d: %s\n  %s\n", FILENAME, FNR, why, $0; bad = 1 }
    {
      line = $0
      sub(/\/\/.*$/, "", line)
      if (match(line, /^(private |fileprivate )?struct [A-Za-z_]+/)) {
        name = substr(line, RSTART, RLENGTH)
        sub(/^.*struct /, "", name)
        current = name
        if (index(retired, " " name " ")) report("a retired alarm-row view is back: draw the alarm with AlarmRow")
      }
      if (line ~ /model\.(mark|unmark|completeStep|undoStep|toggleSteps)\(/ && !index(allowed, " " current " "))
        report("a view outside AlarmRow acts on a ring or its steps: draw the alarm with AlarmRow")
      if (line ~ /model\.delay\(/ && !index(" ConflictBox DelaySubject ", " " current " "))
        report("a view delays a ring itself: open DelaySheet with a DelaySubject")
    }
    END { exit bad }
  ' "$1"
}

check() { # check <root>
  local status=0 file host
  while IFS= read -r file; do
    case "$file" in */App/AlarmRow.swift | */App/AppModel.swift) continue ;; esac
    check_file "$file" || status=1
  done < <(find "$1/App" "$1/AlarmsWidget" -name '*.swift' 2>/dev/null | LC_ALL=C sort)
  for host in DayView RoutinesView; do
    if ! grep -q 'AlarmRow(' "$1/App/$host.swift" 2>/dev/null; then
      echo "$1/App/$host.swift: draws its alarms without AlarmRow" >&2
      status=1
    fi
    # awk reads to the end: grep -q stops at the first match, sed then dies
    # of SIGPIPE on a long file, and pipefail reads that as no match.
    if awk '{ sub(/\/\/.*$/, "") } /TimelineView\(/ { found = 1 } END { exit !found }' \
      "$1/App/$host.swift" 2>/dev/null; then
      echo "$1/App/$host.swift: a TimelineView around the rows draws the whole list each second" >&2
      status=1
    fi
  done
  if [ "$status" -ne 0 ]; then
    echo "error: an alarm is drawn outside the one shared row. See scripts/check-alarm-row.sh." >&2
  fi
  return "$status"
}

self_test() {
  local plant failures=0
  plant="$(mktemp -d)"
  trap 'rm -rf "$plant"' RETURN
  mkdir -p "$plant/App"
  printf 'AlarmRow(model: model)\n' >"$plant/App/DayView.swift"
  printf 'AlarmRow(model: model)\n' >"$plant/App/RoutinesView.swift"

  expect() { # expect <status> <description> <swift>
    printf '%s\n' "$3" >"$plant/App/View.swift"
    local got=0
    check "$plant" >/dev/null 2>&1 || got=$?
    if [ "$got" -ne "$1" ]; then
      echo "self-test failed: $2 (exit $got, expected $1)" >&2
      failures=$((failures + 1))
    fi
  }

  expect 0 "a view that only opens the row passes" 'struct Agenda: View {
    var body: some View { AlarmRow(model: model) }
}'
  expect 1 "a second view that marks a ring Done is caught" 'struct DayCard: View {
    var body: some View { Button("Done") { Task { await model.mark(routine, cycle: cycle, .done) } } }
}'
  expect 1 "a second view that checks off a step is caught" 'struct StepLine: View {
    func tap() { Task { await model.completeStep(routine, cycle: cycle, step: step) } }
}'
  expect 1 "a second view that opens steps is caught" 'struct Toggle2: View {
    func tap() { model.toggleSteps(routine, at: Date()) }
}'
  expect 1 "a retired view name is caught" 'struct RoutineRow: View {
    var body: some View { Text("Wake") }
}'
  expect 1 "a view with a Delay menu of its own is caught" 'struct NoteRow: View {
    var body: some View { Button("10 min") { Task { await model.delay(note, of: event, minutes: 10) } } }
}'
  expect 0 "the Delay sheet's subject passes" 'struct DelaySubject {
    func save() { Task { await model.delay(note, of: event, minutes: 10) } }
}'
  expect 0 "the allowed sheet passes" 'struct CompletionSheet: View {
    func save() { Task { await model.completeStep(routine, cycle: cycle, step: step) } }
}'
  expect 0 "a comment that names the call passes" 'struct Notes: View {
    // model.mark( is the row'"'"'s
}'
  printf 'TimelineView(.everyMinute) { context in\nAlarmRow(model: model)\n}\n' >"$plant/App/DayView.swift"
  expect 1 "a TimelineView around the list is caught" 'struct Agenda: View {}'
  awk 'BEGIN { for (n = 0; n < 5000; n++) print "    Text(\"The rest of the file\")" }' >>"$plant/App/DayView.swift"
  expect 1 "a TimelineView at the top of a long file is caught" 'struct Agenda: View {}'
  printf '/// A TimelineView( did this.\nAlarmRow(model: model)\n' >"$plant/App/DayView.swift"
  expect 0 "a comment that names TimelineView passes" 'struct Agenda: View {}'
  printf 'List {}\n' >"$plant/App/RoutinesView.swift"
  expect 1 "a tab that stops using AlarmRow is caught" 'struct Agenda: View {}'

  if [ "$failures" -ne 0 ]; then
    return 1
  fi
  echo "check-alarm-row self-test: 13 cases behaved"
}

case "${1:-}" in
  --self-test) self_test ;;
  "") check . && echo "One view draws every alarm: App/AlarmRow.swift." ;;
  *)
    echo "usage: scripts/check-alarm-row.sh [--self-test]" >&2
    exit 2
    ;;
esac
