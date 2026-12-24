#!/usr/bin/env bash
#
# check-row-taps.sh: every UI test taps a list row through tapRow.
#
#   scripts/check-row-taps.sh              check AppUITests/*.swift
#   scripts/check-row-taps.sh --self-test  prove the check can fail
#
# The tab view's hard scroll edge takes touches on what lies under it,
# while XCUITest still reads a row there as hittable. A direct tap on
# such a row opens nothing. CI tapped Commute (y 722 to 857) and Shower
# (y 767, bar at 791) that way on 2026-12-20 and 2026-12-21.
# AlarmsUITestCase.tapRow drags the row clear of the bar, checks its
# frame sits above the bar, and then taps it.
#
# A row is an element built by routine(, row(, countdown(, starting(,
# first(, or any( on app, any element reached through .cells, or a
# control on a row: ring-done-, ring-delay-, ring-undo-, ring-skip-,
# ring-mark-, ring-time-, day-ring-, day-change-, day-event-,
# steps-toggle-, routine-switch-, and countdown-row. The check fails on
# a line that calls .tap() on one, inline or through a name bound to one
# in the same function. The Home Screen (springboard) has no tab bar and
# is exempt.

set -euo pipefail

check() {
	python3 -I - "$@" <<'EOF'
import re, sys

source = re.compile(
    r"\b(?:routine|row|countdown|starting|first|any)\(\s*app\b|\.cells\b"
    r"|\.(?:buttons|switches|staticTexts|otherElements|descendants\(matching: \.any\))\[\"(?:ring-(?:done|delay|undo|skip|mark|time)-|day-ring-|day-change-"
    r"|day-event-|steps-toggle-|routine-switch-|countdown-row)")
bind = re.compile(r"\b(?:let|var)\s+(\w+)\s*=\s*(.*)")
bad = 0
for path in sys.argv[1:]:
    names = set()
    for number, line in enumerate(open(path, encoding="utf-8"), 1):
        code = line.split("//", 1)[0]
        bare = re.sub(r'"(?:[^"\\]|\\.)*"', '""', code)
        if re.search(r"\bfunc\s", code):
            names = set()
        m = bind.search(code)
        if m and source.search(m.group(2)) and "springboard" not in m.group(2):
            names.add(m.group(1))
        if ".tap()" not in code or "tapRow(" in code:
            continue
        hit = (source.search(code) and "springboard" not in code) or any(re.search(r"\b%s\b" % re.escape(n), bare) for n in names)
        if hit:
            print(f"{path}:{number}: a row is tapped directly. Use tapRow(row, in: app).\n    {line.strip()}")
            bad += 1
sys.exit(1 if bad else 0)
EOF
}

if [[ "${1:-}" == "--self-test" ]]; then
	dir=$(mktemp -d)
	trap 'rm -rf "$dir"' EXIT
	cat >"$dir/Bad.swift" <<'EOF'
func a() {
    let shower = starting(app, "day-step-Shower-")
    shower.tap()
}
func b() {
    routine(app, "Gym").tap()
}
func d() {
    app.buttons["ring-done-Gym"].tap()
}
func c() {
    let row = app.cells.staticTexts["More"].firstMatch
    row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25)).tap()
}
EOF
	cat >"$dir/Good.swift" <<'EOF'
func a() {
    let shower = starting(app, "day-step-Shower-")
    tapRow(shower, in: app)
}
func c() {
    let delay = app.buttons["ring-delay-Gym"]
    tapRow(delay, in: app)
    app.buttons["delay-save"].tap()
}
func b() {
    let shower = app.buttons["save-routine"]
    shower.tap()  // a different name in a different function
}
EOF
	out=$(check "$dir/Bad.swift" || true)
	[[ $(grep -c "tapped directly" <<<"$out") == 4 ]] || { echo "self-test: expected 4 findings in Bad.swift, got:" >&2; echo "$out" >&2; exit 1; }
	check "$dir/Good.swift" || { echo "self-test: Good.swift should pass" >&2; exit 1; }
	echo "check-row-taps self-test: ok"
	exit 0
fi

cd "$(dirname "$0")/.."
check AppUITests/*.swift && echo "check-row-taps: every row tap goes through tapRow"
