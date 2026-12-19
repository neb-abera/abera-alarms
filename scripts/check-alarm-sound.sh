#!/usr/bin/env bash
#
# check-alarm-sound.sh: every AlarmKit alarm plays a bundled sound.
#
#   scripts/check-alarm-sound.sh              check App/ and AlarmsWidget/
#   scripts/check-alarm-sound.sh --self-test  prove the check can fail
#
# On 2026-12-16 two alarms that played AlarmKit's `.default` made no sound
# Neb heard in his car. A Clock alarm rang there the same day. Each
# `AlarmConfiguration` must pass `sound:` through `AlarmKitScheduler.sound`
# (`Self.sound` inside it), which never returns `.default`. An
# `AlarmConfiguration` with no `sound:` also plays `.default`, so each one
# is counted against its sound lines. The one `.default` allowed is the
# line marked `// simulator-only:` in `AlarmKitScheduler.sound`, compiled
# for the simulator alone: SpringBoard on the iOS 26 simulator aborts when
# an alarm plays a file (`AlarmSound.playsFile`).

set -euo pipefail
cd "$(dirname "$0")/.."

# check_file <file>: print what is wrong; exit 1 if anything is.
check_file() {
  local file=$1 configs sounds bad=0
  if grep -nE '(AlertSound\.default|sound:[[:space:]]*\.default|\?[[:space:]]*\.default[[:space:]]*:|return[[:space:]]+\.default)' "$file" | grep -v '// simulator-only:'; then
    echo "$file: an alarm plays AlarmKit's .default"
    bad=1
  fi
  configs=$(grep -cE 'AlarmConfiguration(<[^>]*>)?\(' "$file" || true)
  sounds=$(grep -cE 'sound:[[:space:]]*(AlarmKitScheduler|Self)\.sound\(' "$file" || true)
  if [ "$configs" -gt "$sounds" ]; then
    echo "$file: $configs AlarmConfiguration, $sounds through AlarmKitScheduler.sound"
    bad=1
  fi
  return $bad
}

check() { # check <root>...
  local status=0 file
  while IFS= read -r file; do
    check_file "$file" || status=1
  done < <(grep -rlE 'AlarmConfiguration|AlertSound' "$@" --include='*.swift' || true)
  return $status
}

if [ "${1:-}" = "--self-test" ]; then
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' EXIT
  printf 'let c = AlarmManager.AlarmConfiguration<A>(\n  schedule: nil,\n  sound: .default)\n' >"$dir/a.swift"
  printf 'let c = AlarmManager.AlarmConfiguration<A>(\n  schedule: nil)\n' >"$dir/b.swift"
  printf 'let c = AlarmManager.AlarmConfiguration<A>(\n  sound: AlarmKitScheduler.sound(name))\n' >"$dir/c.swift"
  printf 'let s: AlertSound\nfunc f() -> AlertSound { return .default }\n' >"$dir/d.swift"
  printf 'let s: AlertSound\nfunc f() -> AlertSound { return .default // simulator-only: why\n}\n' >"$dir/e.swift"
  check "$dir/a.swift" >/dev/null && { echo "self-test: .default passed"; exit 1; }
  check "$dir/b.swift" >/dev/null && { echo "self-test: a missing sound passed"; exit 1; }
  check "$dir/c.swift" >/dev/null || { echo "self-test: a bundled sound failed"; exit 1; }
  check "$dir/d.swift" >/dev/null && { echo "self-test: return .default passed"; exit 1; }
  check "$dir/e.swift" >/dev/null || { echo "self-test: the marked simulator line failed"; exit 1; }
  echo "self-test: ok"
  exit 0
fi

check App AlarmsWidget
