#!/usr/bin/env bash
#
# check-one-ring-path.sh: every alarm reaches AlarmKit through Ringer.
#
#   scripts/check-one-ring-path.sh              check App/ and AlarmsWidget/
#   scripts/check-one-ring-path.sh --self-test  prove the check can fail
#
# On 2026-12-19 five places built AlarmKit alarms, and the rest timer had
# drifted to the default sound and its own color. Neb asked for one design
# that cannot drift. Every kind of ring is a `Ring` (AlarmCore), and
# `App/Ringer.swift` alone builds its configuration, presentation, and
# sound and schedules it. This fails when any other file schedules an
# AlarmKit alarm or builds one of those types. Cancel, stop, and reading
# alarms stay open to any file.

set -euo pipefail
cd "$(dirname "$0")/.."

allowed="App/Ringer.swift"
pattern='AlarmManager\.shared\.schedule\(|AlarmConfiguration(<[^>]*>)?\(|AlarmPresentation(\.[A-Za-z]+)?\(|AlertSound|AlarmButton\('

check() { # check <root>...
  local hits
  hits=$(grep -rnE "$pattern" "$@" --include='*.swift' | grep -v "^$allowed:" || true)
  if [ -n "$hits" ]; then
    echo "$hits"
    echo "An alarm is built outside $allowed. Make it a Ring and call Ringer.schedule."
    return 1
  fi
}

if [ "${1:-}" = "--self-test" ]; then
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' EXIT
  mkdir -p "$dir/App"
  printf '_ = try await AlarmManager.shared.schedule(id: id, configuration: c)\n' >"$dir/App/a.swift"
  printf 'let c = AlarmManager.AlarmConfiguration<A>(schedule: nil)\n' >"$dir/App/b.swift"
  printf 'let a = AlarmPresentation.Alert(title: "x")\n' >"$dir/App/c.swift"
  printf 'try? AlarmManager.shared.cancel(id: id)\ntry await Ringer.schedule(ring)\n' >"$dir/App/d.swift"
  check "$dir/App/a.swift" >/dev/null && { echo "self-test: a schedule call passed"; exit 1; }
  check "$dir/App/b.swift" >/dev/null && { echo "self-test: a configuration passed"; exit 1; }
  check "$dir/App/c.swift" >/dev/null && { echo "self-test: a presentation passed"; exit 1; }
  check "$dir/App/d.swift" >/dev/null || { echo "self-test: cancel and Ringer failed"; exit 1; }
  echo "self-test: ok"
  exit 0
fi

check App AlarmsWidget
