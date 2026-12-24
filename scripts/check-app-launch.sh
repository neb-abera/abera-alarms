#!/usr/bin/env bash
#
# check-app-launch.sh: every UI test builds the app with aberaAlarms().
#
#   scripts/check-app-launch.sh              check AppUITests/*.swift
#   scripts/check-app-launch.sh --self-test  prove the check can fail
#
# aberaAlarms() in AppUITests/AlarmsUITestCase.swift launches the app with
# OS_ACTIVITY_DT_MODE=NO. Without it every os_log line XCTest writes inside
# the app goes to a pseudo-terminal that xcodebuild reads, and on a loaded
# CI runner the app's main thread waited on those writes: a tap took 16 s
# and a 10 s wait ran 78 s (CI run 50766887314, 2026-12-21). The check
# fails on any XCUIApplication() outside that function. Another app,
# XCUIApplication(bundleIdentifier:), is exempt.

set -euo pipefail

check() {
	python3 -I - "$@" <<'PY'
import re, sys
bad = 0
for path in sys.argv[1:]:
    inside = False
    for number, line in enumerate(open(path, encoding="utf-8"), 1):
        code = line.split("//", 1)[0]
        if re.search(r"\bfunc aberaAlarms\(\)", code):
            inside = True
        elif inside and code.startswith("}"):
            inside = False
        if "XCUIApplication()" in code and not inside:
            print(f"{path}:{number}: the app is built without aberaAlarms(). Use aberaAlarms().")
            print("    " + line.strip())
            bad += 1
sys.exit(1 if bad else 0)
PY
}

self_test() {
	local dir
	dir="$(mktemp -d)"
	trap 'rm -rf "$dir"' RETURN
	cat > "$dir/Good.swift" <<'SWIFT'
func aberaAlarms() -> XCUIApplication {
    let app = XCUIApplication()
    return app
}
let app = aberaAlarms()
let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
// XCUIApplication() in a comment
SWIFT
	cat > "$dir/Bad.swift" <<'SWIFT'
func helper() {
    let cleaner = XCUIApplication()
}
SWIFT
	check "$dir/Good.swift" > /dev/null || { echo "self-test: the factory, another app, or a comment was refused" >&2; exit 1; }
	if check "$dir/Bad.swift" > /dev/null; then echo "self-test: a bare XCUIApplication() passed" >&2; exit 1; fi
	echo "check-app-launch self-test: ok"
}

if [ "${1:-}" = --self-test ]; then self_test; exit; fi
check AppUITests/*.swift && echo "check-app-launch: every UI test builds the app with aberaAlarms()"
