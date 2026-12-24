#!/usr/bin/env bash
#
# test-app.sh: build the app for the simulator and run the UI tests, on the
# newest iPhone simulator the selected Xcode has, then print the app
# target's line coverage.
#
#   scripts/test-app.sh            every UI test
#   scripts/test-app.sh <shard>    one shard of them, as a CI job runs it
#
# scripts/ui-shards.sh names the shards and the tests in each.

set -euo pipefail

# Spotlight skips a folder whose name ends in .noindex. On 2026-12-20, 16
# Spotlight workers ran beside a UI pass on the MacBook at a load near 300.
DERIVED=build/DerivedData.noindex
cd "$(dirname "$0")/.."

# The tests to run, as xcodebuild options. An unknown shard stops here.
shard="${1:-all}"
selected="$(scripts/ui-shards.sh --args "$shard")"
warm_up="$(scripts/ui-shards.sh --args warm-up)"
selection=()
while IFS= read -r option; do selection+=("$option"); done <<< "$selected"
echo "shard $shard: ${selection[*]}"

# The highest-numbered "iPhone N Pro" on the newest iOS that has one, among
# the simulators the selected Xcode can run, else the newest iPhone. The
# list goes to the log. The earlier pick read simctl. From
# 2026-10-26 it took an iPhone Duo on the Xcode 27 runner, and six list
# tests failed. On 2026-10-28 the same pick failed with "The iOS 27.1
# simulator runtime is not available". The last green run, on 2026-10-19,
# had used the iPhone 18 Pro.
# The whole answer is kept, so an empty list says why.
mkdir -p build
pick_device() {
  xcodebuild -showdestinations -project AberaAlarms.xcodeproj -scheme AberaAlarms > build/destinations.log 2>&1 || true
  device="$(python3 -c '
import re, sys
found = []
for line in sys.stdin:
    m = re.search(r"platform:iOS Simulator,.* id:([0-9A-F-]{36}), OS:([0-9.]+), name:(iPhone[^}]*?) \}", line)
    if m:
        found.append((tuple(int(p) for p in m.group(2).split(".")), m.group(3), m.group(1)))
for f in sorted(found):
    print(".".join(map(str, f[0])), f[1], f[2], file=sys.stderr)
pros = [(f[0], int(m.group(1)), f[2]) for f in found if (m := re.fullmatch(r"iPhone (\d+) Pro", f[1]))]
if pros:
    print(max(pros)[2])
elif found:
    print(max(found)[2])
' < build/destinations.log)"
}

# Some runners list no simulator SDK at first: the iOS runtime's disk image
# is not mounted yet. On 2026-11-19 and 2026-11-20 two Xcode 26.5 jobs, on
# images 20261102.0473.1 and 20261117.0516.1, failed here, and the first
# image passed in other runs the same day.
# Wait up to 5 minutes, and ask Xcode to fetch the platform halfway.
device=""
for attempt in $(seq 1 10); do
  pick_device
  [ -n "$device" ] && break
  echo "no iPhone simulator yet (attempt $attempt of 10)" >&2
  xcrun simctl list runtimes >&2 || true
  if [ "$attempt" -eq 5 ]; then xcodebuild -downloadPlatform iOS >&2 || true; fi
  sleep 30
done
[ -n "$device" ] || { echo "error: no iPhone simulator available. xcodebuild -showdestinations said:" >&2; tail -40 build/destinations.log >&2; exit 1; }
xcrun simctl list devices | grep "$device"

# Boot, and wait, so the first test does not pay the cold start (51 s to
# launch the app on the xcode-27 runner) inside its two minutes. The boot
# runs beside the build. Run one after the other, on main's CI run of 22
# December 2026, the build began 2.2 to 6.9 minutes into the step.
boot_simulator() {
  xcrun simctl boot "$device" 2>/dev/null || true
  xcrun simctl bootstatus "$device" -b
  # On an Intel Mac, SpringBoard crashes in -[SBHRippleSimulation clear] as a
  # widget lands on the Home Screen, and the widget is never placed. Both
  # WidgetUITests failed that way on the MacBook's iOS 26.5 simulator, with
  # eleven such crash reports from 17 to 19 December 2026, a fresh simulator
  # included. The arm64 runners in CI do not crash. Add Widget always plays
  # the ripple. A drop skips it under Reduce Motion, so on x86_64
  # AppUITests/WidgetUITests.swift drags the widget and Reduce Motion is on.
  # SpringBoard reads it at start, so the simulator boots again the first time.
  if [ "$(uname -m)" = x86_64 ] &&
    [ "$(xcrun simctl spawn "$device" defaults read com.apple.Accessibility ReduceMotionEnabled 2>/dev/null)" != 1 ]; then
    xcrun simctl spawn "$device" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
    xcrun simctl shutdown "$device"
    xcrun simctl boot "$device"
    xcrun simctl bootstatus "$device" -b
  fi
  echo "timing: simulator ready at ${SECONDS} s"
  # The Photos picker still said Loading 113 s after it opened in the first
  # test to use it, on both tries, and the shard failed (Xcode 27 steps, main,
  # 2026-12-16). Photos opens here so the library loads while the app builds.
  xcrun simctl launch "$device" com.apple.mobileslideshow >/dev/null 2>&1 || true
}
boot_simulator > build/boot.log 2>&1 &
boot_pid=$!

mkdir -p build
rm -rf build/AberaAlarms.xcresult build/WarmUp.xcresult
# Signed ad hoc, which needs no team or profile on a simulator and embeds
# the entitlements. Unsigned, the app and the widget got no app group, and
# the widget on the Home Screen read nothing ("Open Alarms to load your
# alarms", CI on 2026-11-15).
signing=(CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=YES CODE_SIGNING_ALLOWED=YES DEVELOPMENT_TEAM=)
xcodebuild build-for-testing \
  -project AberaAlarms.xcodeproj \
  -scheme AberaAlarms \
  -destination "id=$device" \
  -derivedDataPath "$DERIVED" \
  "${signing[@]}" \
  > build/build-for-testing.log 2>&1 || { tail -80 build/build-for-testing.log >&2; exit 1; }
echo "timing: built at ${SECONDS} s"
wait "$boot_pid" || { cat build/boot.log >&2; echo "error: the simulator did not boot" >&2; exit 1; }
cat build/boot.log
xcrun simctl terminate "$device" com.apple.mobileslideshow >/dev/null 2>&1 || true

# The first launch under XCUITest on a fresh simulator can take minutes or
# fail (test0WarmUp in AppUITests says when). It runs alone and its result
# does not count. The tests then run warm without it.
set +e +o pipefail
# shellcheck disable=SC2086 # one option, with no space in it
xcodebuild test-without-building \
  -project AberaAlarms.xcodeproj \
  -scheme AberaAlarms \
  -destination "id=$device" \
  -resultBundlePath build/WarmUp.xcresult \
  -derivedDataPath "$DERIVED" \
  $warm_up \
  -test-timeouts-enabled YES \
  -default-test-execution-time-allowance 300 \
  -maximum-test-execution-time-allowance 300 \
  "${signing[@]}" \
  > build/warm-up.log 2>&1
echo "warm-up: xcodebuild exited $?"
echo "timing: warm at ${SECONDS} s"

# Streamed, so a hung test shows where it hung. Each test gets two minutes,
# unless it asks for more with executionTimeAllowance, up to five: a step
# alarm rings up to 2 minutes after its test launches the app.
# A test that fails runs once more: on 2026-11-09 the Xcode 27 simulator
# failed four runs in a row at launch, in a different test each time ("does
# not have a process ID", "Failed to terminate", 105 s to idle, no card in
# Notification Center), while Xcode 26.5 passed every test. A test that
# fails twice fails the job. Each retried test is named below.
xcodebuild test-without-building \
  -project AberaAlarms.xcodeproj \
  -scheme AberaAlarms \
  -destination "id=$device" \
  -resultBundlePath build/AberaAlarms.xcresult \
  -derivedDataPath "$DERIVED" \
  "${selection[@]}" \
  -retry-tests-on-failure -test-iterations 2 \
  -test-timeouts-enabled YES \
  -default-test-execution-time-allowance 120 \
  -maximum-test-execution-time-allowance 300 \
  "${signing[@]}" \
  2>&1 | tee build/xcodebuild.log \
  | grep --line-buffered -E '^(Test Case|Test Suite|\*\*)|error:|warning:|t = .*(Launch|Wait|Tap|Type|Find)'
status="${PIPESTATUS[0]}"
echo "timing: tests done at ${SECONDS} s"

# A test that ran out of time is not retried by xcodebuild, which restarts
# the runner and goes on. In four of five runs to 2026-11-30 a slow
# simulator cost one job one test that way (a 70-second launch, queries of
# 2 to 7 seconds), a different test each time. Such a test runs once more
# here, as a failed test does above. scripts/ui-shards.sh says when: no
# test failed twice, and at most three ran out of time.
logs=(build/xcodebuild.log)
if [ "$status" -ne 0 ] && again="$(scripts/ui-shards.sh --timed-out build/xcodebuild.log)"; then
  rerun=()
  for t in $again; do
    rerun+=("-only-testing:AberaAlarmsUITests/$t")
    echo "::warning title=UI test runs once more::$t ran out of time or lost its retry, and runs once more"
  done
  rm -rf build/Rerun.xcresult
  xcodebuild test-without-building \
    -project AberaAlarms.xcodeproj \
    -scheme AberaAlarms \
    -destination "id=$device" \
    -resultBundlePath build/Rerun.xcresult \
    -derivedDataPath "$DERIVED" \
    "${rerun[@]}" \
    -test-timeouts-enabled YES \
    -default-test-execution-time-allowance 120 \
    -maximum-test-execution-time-allowance 300 \
    "${signing[@]}" \
    2>&1 | tee build/xcodebuild-rerun.log \
    | grep --line-buffered -E '^(Test Case|Test Suite|\*\*)|error:|warning:|t = .*(Launch|Wait|Tap|Type|Find)'
  status="${PIPESTATUS[0]}"
  logs+=(build/xcodebuild-rerun.log)
  echo "timing: rerun done at ${SECONDS} s"
fi
set -e -o pipefail

# xcodebuild ran the tests this shard holds, all of them and no others.
if [ "$status" -eq 0 ] && ! scripts/ui-shards.sh --verify "$shard" "${logs[@]}"; then
  echo "error: xcodebuild exited 0 and the tests it ran are not the shard's" >&2
  status=1
fi

# A test that failed and then passed: a warning on the run, so a flake
# stays in view.
retried=$(sed -nE "s/^Test Case '-\[[^ ]+ ([^]]+)\]' failed .*/\1/p" build/xcodebuild.log | sort -u)
for t in $retried; do
  if grep -qE "^Test Case '-\[[^ ]+ $t\]' passed" build/xcodebuild.log; then
    echo "::warning title=UI test passed on retry::$t failed once and passed on its retry"
  fi
done

if [ "$status" -ne 0 ]; then
  echo "error: the UI tests failed (exit $status). The last 80 lines of ${logs[${#logs[@]}-1]}:" >&2
  tail -80 "${logs[${#logs[@]}-1]}" >&2
fi
xcrun xccov view --report --only-targets build/AberaAlarms.xcresult 2>/dev/null || true
# The simulator booted inside this run, so its log is no older than the run.
window="$((SECONDS / 60 + 2))m"
# Each read gets 90 s at most. On 2026-12-16 the Xcode 27 screens shard
# finished its tests at 62.5 minutes, and the reads ran past the step's
# limit.
read_log() {
  perl -e 'alarm shift; exec @ARGV' 90 \
    xcrun simctl spawn "$device" log show --last "$window" --style compact --predicate "$1" \
    2>/dev/null | tail -"$2" || true
}
# Which process ran each Lock Screen button (App/Shared/WorkoutActivity.swift,
# IntentLog), and what iOS said about the intents around it.
echo "Lock Screen intents, from the simulator's log:"
read_log 'subsystem == "tech.abera.alarms" OR eventMessage CONTAINS[c] "NextSetIntent" OR eventMessage CONTAINS[c] "LiveActivityIntent"' 150
# Why iOS refused a timer, when it did (SystemDevice.log, category timer).
echo "Timer refusals, from the simulator's log:"
read_log 'subsystem == "tech.abera.alarms" AND category == "timer"' 40
exit "$status"
