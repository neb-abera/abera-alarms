#!/usr/bin/env bash
#
# check-bare-date.sh: no new bare Date() in the app or the UI tests.
#
#   scripts/check-bare-date.sh              check App/ and AppUITests/
#   scripts/check-bare-date.sh --self-test  prove the check can fail
#
# The app reads the time from AppClock.now (AlarmCore), which a demo
# launch with -demo-now moves, and the UI tests from TestClock.now. A
# bare Date() reads the device's clock, so a UI test passes or fails by
# the hour and weekday CI runs it: five did in one week (CI, 2026-12-19
# to 2026-12-25).
#
# scripts/bare-date-allowed.tsv holds each file's allowed count. It may
# only go down: a file with more Date() than its line, a file with none
# listed, or a line above the file's count fails. Lower the line in the
# same change that removes a call. The lasting exceptions are the
# clocks themselves (TestClock.swift) and times recorded as when
# something happened on the device, each named in the file.

set -euo pipefail

check() {
	python3 -I - "$@" <<'PY'
import re, sys, pathlib

allowed_path, roots = sys.argv[1], sys.argv[2:]
allowed = {}
for line in open(allowed_path, encoding="utf-8"):
    line = line.split("#", 1)[0].strip()
    if line:
        path, count = line.split("\t")
        allowed[path] = int(count)

call = re.compile(r"(?<![\w.])Date\(\)")
counts = {}
for root in roots:
    for path in sorted(pathlib.Path(root).rglob("*.swift")):
        n = 0
        for raw in open(path, encoding="utf-8"):
            code = re.sub(r'"(?:[^"\\]|\\.)*"', '""', raw.split("//", 1)[0])
            n += len(call.findall(code))
        if n:
            counts[str(path)] = n

bad = 0
for path, n in sorted(counts.items()):
    limit = allowed.get(path, 0)
    if n > limit:
        print(f"{path}: {n} bare Date(), {limit} allowed. Use AppClock.now in the app, TestClock.now in UI tests.")
        bad += 1
for path, limit in sorted(allowed.items()):
    n = counts.get(path, 0)
    if n < limit:
        print(f"scripts/bare-date-allowed.tsv: {path} allows {limit}, the file has {n}. Lower the line to {n}.")
        bad += 1
sys.exit(1 if bad else 0)
PY
}

if [[ "${1:-}" == "--self-test" ]]; then
	dir=$(mktemp -d)
	trap 'rm -rf "$dir"' EXIT
	mkdir -p "$dir/App"
	printf 'let a = AppClock.now\n// Date() in a comment\nlet s = "Date()"\nlet b = Date()\n' >"$dir/App/One.swift"
	printf '%s\t1\n' "$dir/App/One.swift" >"$dir/allowed.tsv"
	check "$dir/allowed.tsv" "$dir/App" || { echo "self-test: an allowed count failed"; exit 1; }
	printf 'let c = Date()\n' >>"$dir/App/One.swift"
	if check "$dir/allowed.tsv" "$dir/App" >/dev/null; then echo "self-test: a new Date() passed"; exit 1; fi
	printf 'let d = Date()\n' >"$dir/App/Two.swift"
	printf '%s\t2\n' "$dir/App/One.swift" >"$dir/allowed.tsv"
	if check "$dir/allowed.tsv" "$dir/App" >/dev/null; then echo "self-test: an unlisted file passed"; exit 1; fi
	printf '%s\t3\n%s\t1\n' "$dir/App/One.swift" "$dir/App/Two.swift" >"$dir/allowed.tsv"
	if check "$dir/allowed.tsv" "$dir/App" >/dev/null; then echo "self-test: a stale count passed"; exit 1; fi
	printf 'let e = Foo.Date()\nlet f = myDate()\n' >"$dir/App/Three.swift"
	printf '%s\t2\n%s\t1\n' "$dir/App/One.swift" "$dir/App/Two.swift" >"$dir/allowed.tsv"
	check "$dir/allowed.tsv" "$dir/App" || { echo "self-test: a call that is not Date() failed"; exit 1; }
	echo "self-test: the check fails when it should"
	exit 0
fi

cd "$(dirname "$0")/.."
check scripts/bare-date-allowed.tsv App AppUITests
