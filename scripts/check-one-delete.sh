#!/usr/bin/env bash
#
# check-one-delete.sh: every delete goes through AppModel.delete(_:), which
# takes one tap, asks nothing, and offers Undo.
#
#   scripts/check-one-delete.sh              check App/ and AlarmsWidget/
#   scripts/check-one-delete.sh --self-test  prove the check can fail
#
# Neb decided on 2026-12-21: one tap with Undo everywhere (abera-alarms
# #131). The build 470 pass found three ways to delete: a swipe with Undo,
# Delete Selected behind a dialog, and countdowns and events behind a
# dialog.
#
# This fails on a view (every file but App/AppModel.swift) that calls a
# model method named delete<Something>( instead of `model.delete(.kind)`.
# One deletes its own way:
#   deleteException  takes a change off an alarm, not a record. Its sheet
#                    shows it before the tap.

set -euo pipefail
cd "$(dirname "$0")/.."

PENDING="deleteException"

check_file() { # check_file <file>: print each offending line; exit 1 if any.
  awk -v pending=" $PENDING " '
    {
      line = $0
      sub(/\/\/.*$/, "", line)
      while (match(line, /model\.delete[A-Za-z]+\(/)) {
        name = substr(line, RSTART + 6, RLENGTH - 7)
        if (!index(pending, " " name " ")) {
          printf "%s:%d: %s deletes outside model.delete(_:), with no Undo\n  %s\n", FILENAME, FNR, name, $0
          bad = 1
        }
        line = substr(line, RSTART + RLENGTH)
      }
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
    echo "error: a delete skips the shared path. Call model.delete(.kind), which offers Undo. See scripts/check-one-delete.sh." >&2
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
      echo "self-test failed: $2 (exit $got, expected $1)" >&2
      failures=$((failures + 1))
    fi
  }

  expect 0 "the shared path passes" 'Button("Delete") { Task { await model.delete(.routines([routine])) } }'
  expect 1 "a delete of its own is caught" 'Button("Delete") { Task { await model.deleteRoutine(routine) } }'
  expect 1 "a step deleted its own way is caught" 'Task { await model.deleteStep(step, from: routine) }'
  expect 1 "a countdown deleted its own way is caught" 'Task { await model.deleteCountdown(target) }'
  expect 0 "a change taken off an alarm passes" 'Task { await model.deleteException(routine, id: id) }'
  expect 0 "a comment passes" '// model.deleteRoutine( went away'
  expect 1 "the second call on a line is caught" 'Task { await model.deleteEvent(a, scope: s); await model.deleteAll() }'

  if [ "$failures" -ne 0 ]; then
    return 1
  fi
  echo "check-one-delete self-test: 7 cases behaved"
}

case "${1:-}" in
  --self-test) self_test ;;
  "") check . && echo "Every delete goes through model.delete(_:), with Undo." ;;
  *)
    echo "usage: scripts/check-one-delete.sh [--self-test]" >&2
    exit 2
    ;;
esac
