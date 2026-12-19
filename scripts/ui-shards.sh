#!/usr/bin/env bash
#
# ui-shards.sh: the UI tests run in shards, one CI job each, and every test
# runs in exactly one shard.
#
# A shard is a set of test classes in AppUITests, named in SHARDS below.
# The last shard skips the classes the others run, so a new test class
# lands in it with no list to edit, and a new test in an old class runs
# where its class runs. scripts/test-app.sh asks this script which tests to
# pass to xcodebuild, so the check and the run read one definition.
#
#   scripts/ui-shards.sh                        check the split
#   scripts/ui-shards.sh --self-test            prove the check can fail
#   scripts/ui-shards.sh --names                the shards, one per line
#   scripts/ui-shards.sh --args <shard>         xcodebuild's test selection
#   scripts/ui-shards.sh --tests <shard>        the tests, as Class/test
#   scripts/ui-shards.sh --verify <shard> <log>...
#   scripts/ui-shards.sh --timed-out <log>
#
# <shard> is a name from --names, or `all` for every test, or `warm-up`.
#
# The check fails when a test runs in no shard or in two, when a shard
# names a class that does not exist or runs more than MAX_TESTS tests, when
# a class with subclasses holds a test (XCTest runs it once in each
# subclass), and when a job matrix in the CI workflow lacks a shard.
#
# --verify reads xcodebuild's log after a run. It fails unless every test
# of the shard passed or was skipped there, and no other test ran. A
# selection that xcodebuild reads differently from this script fails the
# job.
#
# --timed-out prints the tests that ran out of time, for one more run.
# xcodebuild retries a failed test and not a timed-out one: it restarts the
# runner and goes on (CI, 2026-11-26 and 2026-11-30). A test that failed
# once and lost its runner before the retry is printed too. It prints
# nothing and exits 1 when a test failed twice, when more than MAX_RERUN
# tests need a run, or when none does.
#
# Bash 3.2 and BWK awk run this on the Mac runners.

set -euo pipefail
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$0")/.."

TARGET=AberaAlarmsUITests
# Runs alone before the tests (scripts/test-app.sh) and is in no shard.
WARM_UP=WarmUpUITests
# <shard> only <class>...   the shard runs these classes
# <shard> skip <class>...   the shard runs every other class
# The Xcode 27 steps shard ran 61 minutes of its 65 on 2026-12-14, with
# the Home Screen and Lock Screen tests in it. Those 4 tests took 8.5
# minutes, so they run in a shard of their own.
# The two delayed-ring tests wait out 4 to 7 minutes each (2026-12-19), so
# they run with the system shard's rings, out of the steps shard.
SHARDS="${UI_SHARDS:-screens only AlarmsUITests
system only LockScreenUITests WidgetUITests DayUITests DelayRingUITests TabLayoutUITests
steps skip AlarmsUITests LockScreenUITests WidgetUITests DayUITests DelayRingUITests TabLayoutUITests}"
# 60 tests took 30 minutes on the slowest run of 2026-11-30.
MAX_TESTS="${UI_SHARDS_MAX_TESTS:-80}"
MAX_RERUN=3
WORKFLOW=.github/workflows/ci.yml

# The test classes and tests under <root>/AppUITests:
#   class <name> <superclass>, extension <name>, test <class> <test>,
#   stray <file> <test> for a test this cannot place in a class.
parse() { # parse <root>
  local files
  files="$(find "$1/AppUITests" -name '*.swift' | LC_ALL=C sort)"
  [ -n "$files" ] || { echo "error: no Swift files in $1/AppUITests" >&2; return 1; }
  # shellcheck disable=SC2086 # one file per word: no path here has a space
  awk '
    FNR == 1 { cur = "" }
    /^(@[A-Za-z]+ )?(final )?class [A-Za-z0-9_]+: *[A-Za-z0-9_]+/ {
      line = $0; sub(/^(@[A-Za-z]+ )?(final )?class /, "", line)
      name = line; sub(/:.*/, "", name)
      super = line; sub(/^[^:]*: */, "", super); sub(/[^A-Za-z0-9_].*/, "", super)
      print "class", name, super; cur = name; next
    }
    /^(@[A-Za-z]+ )?extension [A-Za-z0-9_]+/ {
      name = $0; sub(/^(@[A-Za-z]+ )?extension /, "", name); sub(/[^A-Za-z0-9_].*/, "", name)
      print "extension", name; cur = name; next
    }
    /^}/ { cur = ""; next }
    /^ +(@[A-Za-z]+ )*(override )?func test[A-Za-z0-9_]*\(\)/ {
      indent = match($0, /[^ ]/) - 1
      name = $0; sub(/^.*func /, "", name); sub(/\(.*/, "", name)
      if (cur == "" || indent != 4) print "stray", FILENAME, name
      else print "test", cur, name
    }
  ' $files
}

# What each shard runs, and what is wrong with the split:
#   run <shard> <class>/<test>, count <shard> <tests>, error <message>
model() { # model <root>
  parse "$1" | awk -v shards="$(printf '%s' "$SHARDS" | tr '\n' ';')" -v warm="$WARM_UP" -v max="$MAX_TESTS" '
    $1 == "class" {
      if ($2 in declared) problem("the class " $2 " is declared twice")
      declared[$2] = 1; parent[$2] = $3
    }
    $1 == "extension" { extended[$2] = 1 }
    $1 == "stray" { problem("the test " $3 " in " $2 " is outside a test class, or not indented by 4 spaces") }
    $1 == "test" { tests[++n] = $2 "/" $3; class_of[n] = $2; has_tests[$2] = 1 }
    function problem(message) { print "error", message; bad = 1 }
    END {
      for (c in extended) if (!(c in declared)) problem("the extension of " c " adds to a class that AppUITests does not declare")
      for (c in parent) if (parent[c] in has_tests)
        problem("the class " parent[c] " holds a test and has the subclass " c ": XCTest runs the test once in each")
      if (!(warm in has_tests)) problem("the warm-up class " warm " has no test")

      shard_count = split(shards, lines, ";")
      for (s = 1; s <= shard_count; s++) {
        fields = split(lines[s], f, " ")
        name[s] = f[1]; mode[s] = f[2]
        if (fields < 3 || (mode[s] != "only" && mode[s] != "skip")) { problem("cannot read the shard line: " lines[s]); continue }
        for (i = 3; i <= fields; i++) {
          named[s, f[i]] = 1
          if (!(f[i] in has_tests)) problem("the shard " name[s] " names " f[i] ", which is not a test class in AppUITests")
          if (f[i] == warm) problem("the shard " name[s] " names the warm-up class " warm)
        }
      }
      for (t = 1; t <= n; t++) {
        c = class_of[t]
        if (c == warm) { print "run warm-up", tests[t]; continue }
        print "run all", tests[t]
        hits = 0
        for (s = 1; s <= shard_count; s++) {
          inside = ((s, c) in named)
          if ((mode[s] == "only" && inside) || (mode[s] == "skip" && !inside)) {
            print "run", name[s], tests[t]; total[s]++; hits++
          }
        }
        if (hits == 0) problem("the test " tests[t] " runs in no shard")
        if (hits > 1) problem("the test " tests[t] " runs in " hits " shards")
      }
      for (s = 1; s <= shard_count; s++) {
        print "count", name[s], total[s] + 0
        if (total[s] + 0 == 0) problem("the shard " name[s] " runs no test")
        if (total[s] + 0 > max) problem("the shard " name[s] " runs " total[s] " tests, more than " max ": move a class to another shard, or add a shard")
      }
    }
  '
}

names() { printf '%s\n' "$SHARDS" | awk '{ print $1 }'; }

known() { # known <shard>
  [ "$1" = all ] || [ "$1" = warm-up ] || grep -qFx -- "$1" < <(names) \
    || { echo "error: no shard '$1'. The shards: all, $(names | tr '\n' ' ')" >&2; return 2; }
}

# xcodebuild's man page: -only-testing has precedence over -skip-testing.
# So no shard mixes them.
args() { # args <shard>
  known "$1" || return
  case "$1" in
    warm-up) echo "-only-testing:$TARGET/$WARM_UP" ;;
    all) echo "-skip-testing:$TARGET/$WARM_UP" ;;
    *)
      printf '%s\n' "$SHARDS" | awk -v shard="$1" -v target="$TARGET" -v warm="$WARM_UP" '
        $1 == shard {
          for (i = 3; i <= NF; i++) print "-" $2 "-testing:" target "/" $i
          if ($2 == "skip") print "-skip-testing:" target "/" warm
        }'
      ;;
  esac
}

tests() { # tests <root> <shard>
  known "$2" || return
  model "$1" | awk -v shard="$2" '$1 == "run" && $2 == shard { print $3 }'
}

# Each matrix entry of the workflow as "<xcode> <shard>".
workflow_shards() { # workflow_shards <root>
  awk '
    function flush() { if (xcode != "" || shard != "") print (xcode == "" ? "?" : xcode), (shard == "" ? "?" : shard); xcode = ""; shard = "" }
    function value(s) { sub(/^[^:]*: */, "", s); gsub(/["\047 ]/, "", s); return s }
    /^ +- / { flush() }
    /^ +(- )?xcode: / { xcode = value($0) }
    /^ +(- )?shard: / { shard = value($0) }
    /^    [a-z-]+:/ { flush() }
    END { flush() }
  ' "$1/$WORKFLOW"
}

check() ( # check <root>
  root="$1"
  out="$(model "$root")" || exit 1
  status=0
  if grep -q '^error ' <<<"$out"; then
    printf '%s\n' "$out" | sed -n 's/^error /error: /p' >&2
    status=1
  fi

  # The workflow runs every shard on every Xcode, and hands the shard on.
  [ -f "$root/$WORKFLOW" ] || { echo "error: $WORKFLOW not found" >&2; exit 1; }
  pairs="$(workflow_shards "$root")"
  xcodes="$(printf '%s\n' "$pairs" | awk '$2 != "?" { print $1 }' | sort -u)"
  [ -n "$xcodes" ] || { echo "error: $WORKFLOW has no matrix entry with a shard" >&2; status=1; }
  for xcode in $xcodes; do
    for shard in $(names); do
      found="$(printf '%s\n' "$pairs" | grep -cFx -- "$xcode $shard" || true)"
      if [ "$found" -ne 1 ]; then
        echo "error: $WORKFLOW runs the shard $shard on Xcode $xcode $found times, not once" >&2
        status=1
      fi
    done
  done
  unknown="$(printf '%s\n' "$pairs" | awk '$2 != "?" { print $2 }' | sort -u | grep -vFx -f <(names) || true)"
  if [ -n "$unknown" ]; then
    echo "error: $WORKFLOW names a shard this script does not define: $unknown" >&2
    status=1
  fi
  # shellcheck disable=SC2016 # literal workflow text
  for line in 'SHARD: ${{ matrix.shard }}' 'run: scripts/test-app.sh "$SHARD"'; do
    grep -qF -- "$line" "$root/$WORKFLOW" || { echo "error: $WORKFLOW lacks the line '$line'" >&2; status=1; }
  done

  if [ "$status" -eq 0 ]; then
    echo "every UI test runs in exactly one shard, and CI runs each shard on Xcode $(printf '%s' "$xcodes" | tr '\n' ' ' | sed 's/ / and /g'):"
    printf '%s\n' "$out" | awk '$1 == "count" { printf "  - %s: %d tests\n", $2, $3 }'
  fi
  exit "$status"
)

# The Class/test names of the log lines that end as <result>, a regex.
log_tests() { # log_tests <result> <log>...
  local result="$1"
  shift
  cat -- "$@" | sed -nE "s/^Test Case '-\[[A-Za-z0-9_]+\.([A-Za-z0-9_]+) ([A-Za-z0-9_]+)\]' ($result).*/\1\/\2/p" | sort -u
}

# The Class/test names that passed or were skipped. A pass printed right after
# the same test ran out of time is not one: Xcode 27 prints "exceeded
# execution time allowance" and then "passed" for one run of a test, and
# counts the test as failed. On 13 December 2026 (run 49046613979) that pass
# hid the timeout, no rerun ran, and main went red.
# Each log is read on its own, so the pass of a rerun counts.
log_passed() { # log_passed <log>...
  local f
  for f in "$@"; do
    sed -nE "s/^Test Case '-\[[A-Za-z0-9_]+\.([A-Za-z0-9_]+) ([A-Za-z0-9_]+)\]' (started|exceeded|passed|skipped).*/\1\/\2 \3/p" "$f" \
      | awk '$2 == "exceeded" { late[$1] = 1; next }
             $2 == "started" { late[$1] = 0; next }
             late[$1] { late[$1] = 0; next }
             { print $1 }'
  done | sort -u
}

verify() ( # verify <root> <shard> <log>...
  root="$1" shard="$2"
  shift 2
  expected="$(tests "$root" "$shard" | sort)" || exit 2
  done_tests="$(log_passed "$@")"
  ran="$(log_tests 'started|passed|failed|skipped|exceeded' "$@")"
  missing="$(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$done_tests"))"
  extra="$(comm -13 <(printf '%s\n' "$expected") <(printf '%s\n' "$ran") | grep -v '^$' || true)"
  status=0
  if [ -n "$missing" ]; then
    echo "error: tests of the shard $shard that did not pass, and were not skipped, in the log:" >&2
    printf '%s\n' "$missing" | sed 's/^/  - /' >&2
    status=1
  fi
  if [ -n "$extra" ]; then
    echo "error: tests in the log that the shard $shard does not hold:" >&2
    printf '%s\n' "$extra" | sed 's/^/  - /' >&2
    status=1
  fi
  [ "$status" -ne 0 ] || echo "the shard $shard: all $(printf '%s\n' "$expected" | wc -l | tr -d ' ') tests passed or were skipped"
  exit "$status"
)

timed_out() ( # timed_out <log>
  # A test that started and never finished hung too: XCTest restarted the
  # runner and skipped it with no "exceeded" line. On 14 December 2026
  # (abera-alarms#92, Xcode 27 steps) testACheckOffTakesAPhotoFromTheLibrary
  # did that, and no rerun ran.
  started="$(log_tests 'started' "$1")"
  finished="$(log_tests 'passed|failed|skipped|exceeded' "$1")"
  hung="$(comm -23 <(printf '%s\n' "$started") <(printf '%s\n' "$finished") | grep -v '^$' || true)"
  # grep finds no line when nothing timed out. Under set -e and pipefail
  # that ended this function with exit 1 and no message, before the checks
  # below ran (CI, 2026-12-15).
  timed="$( { log_tests 'exceeded execution time allowance' "$1"; printf '%s\n' "$hung"; } | { grep -v '^$' || true; } | sort -u)"
  passed="$(log_passed "$1")"
  # A test that failed once and never ran its second iteration lost its
  # retry: XCTest ended the runner with exit code 75 after the failure, and
  # xcodebuild went on to the next test in a new runner. On 15 December
  # 2026 (main after abera-alarms#103, Xcode 26.5 system) Springboard took
  # 3 minutes to open the widget gallery. The Countdown widget test failed
  # once that way, and no rerun ran.
  failures="$(cat -- "$1" | sed -nE "s/^Test Case '-\[[A-Za-z0-9_]+\.([A-Za-z0-9_]+) ([A-Za-z0-9_]+)\]' failed.*/\1\/\2/p" | sort | uniq -c)"
  failed_twice="$(printf '%s\n' "$failures" | awk '$1 >= 2 { print $2 }' | comm -23 - <(printf '%s\n' "$passed") | grep -v '^$' || true)"
  if [ -n "$failed_twice" ]; then
    echo "no rerun: these tests failed and did not pass on their retry: $(printf '%s' "$failed_twice" | tr '\n' ' ')" >&2
    exit 1
  fi
  lost_retry="$(printf '%s\n' "$failures" | awk '$1 == 1 { print $2 }')"
  again="$( { printf '%s\n' "$timed"; printf '%s\n' "$lost_retry"; } | grep -v '^$' | sort -u | comm -23 - <(printf '%s\n' "$passed") | grep -v '^$' || true)"
  [ -n "$again" ] || { echo "no rerun: no test ran out of time or lost its retry" >&2; exit 1; }
  count="$(printf '%s\n' "$again" | wc -l | tr -d ' ')"
  if [ "$count" -gt "$MAX_RERUN" ]; then
    echo "no rerun: $count tests ran out of time or lost their retry, more than $MAX_RERUN" >&2
    exit 1
  fi
  printf '%s\n' "$again"
)

# expect <exit> <fixed string> <label> <command...>: the command must exit
# with that code and print that text. A check that fails for another reason
# has not been proved.
SELF_TEST_FAILED=0
expect() {
  local want="$1" needle="$2" label="$3" code=0 out
  shift 3
  out="$("$@" 2>&1)" || code=$?
  if [ "$code" -eq "$want" ] && grep -qF -- "$needle" <<<"$out"; then
    echo "self-test: ok: $label (exit $code)"
  else
    echo "self-test FAILED: $label: wanted exit $want and '$needle', got exit $code:" >&2
    printf '%s\n' "$out" | sed 's/^/    /' >&2
    SELF_TEST_FAILED=1
  fi
}

self_test() {
  local dir plant first_class log
  dir="$(mktemp -d)"
  # shellcheck disable=SC2064 # expand now: the directory name is fixed
  trap "rm -rf '$dir'" EXIT

  # The real files, copied: whatever they say today is the healthy case.
  fresh() { # fresh <name>: a copy of the real tree's inputs
    mkdir -p "$dir/$1/$(dirname "$WORKFLOW")"
    cp -R AppUITests "$dir/$1/AppUITests"
    cp "$WORKFLOW" "$dir/$1/$WORKFLOW"
    plant="$dir/$1"
  }
  # Written to a new file and moved over: sed -i differs on GNU and BSD.
  edit() { # edit <file> <awk program>
    awk "$2" "$1" > "$1.planted" && mv "$1.planted" "$1"
  }
  first_class="$(printf '%s\n' "$SHARDS" | awk 'NR == 1 { print $3 }')"

  fresh healthy
  expect 0 "every UI test runs in exactly one shard" "the real files pass" check "$dir/healthy"

  fresh new-class
  printf 'import XCTest\n\nfinal class PlantedUITests: XCTestCase {\n    func testPlanted() {}\n}\n' > "$plant/AppUITests/PlantedUITests.swift"
  expect 0 "PlantedUITests/testPlanted" "a new test class lands in the last shard" tests "$plant" "$(names | tail -1)"
  expect 0 "every UI test runs in exactly one shard" "and the split still holds" check "$plant"

  fresh twice
  expect 1 "runs in 2 shards" "a class in two shards is reported" \
    env UI_SHARDS="a only $first_class
b only $first_class
c skip $first_class" "$0" --check-root "$plant"
  expect 1 "runs in no shard" "a class in no shard is reported" \
    env UI_SHARDS="a only $first_class" "$0" --check-root "$plant"

  fresh inherited
  edit "$plant/AppUITests/AlarmsUITestCase.swift" '{ print } /^class AlarmsUITestCase/ { print "    func testPlanted() {}"; print "" }'
  expect 1 "holds a test and has the subclass" "a test in the shared base class is reported" check "$plant"

  fresh renamed
  edit "$plant/AppUITests/$first_class.swift" '{ sub(/class '"$first_class"':/, "class RenamedUITests:"); print }'
  expect 1 "names $first_class, which is not a test class" "a shard whose class is gone is reported" check "$plant"

  fresh stray
  printf '\nextension XCTestCase {\n    func testPlanted() {}\n}\n' >> "$plant/AppUITests/WidgetUITests.swift"
  expect 1 "adds to a class that AppUITests does not declare" "a test in an extension of another class is reported" check "$plant"

  fresh nested
  printf '\nfinal class OuterUITests: XCTestCase {\n    final class Inner: XCTestCase {\n        func testPlanted() {}\n    }\n}\n' >> "$plant/AppUITests/WidgetUITests.swift"
  expect 1 "not indented by 4 spaces" "a test this cannot place is reported" check "$plant"

  fresh no-warm-up
  rm "$plant/AppUITests/$WARM_UP.swift"
  expect 1 "the warm-up class $WARM_UP has no test" "a missing warm-up is reported" check "$plant"

  fresh too-many
  expect 1 "more than 5" "a shard over the test limit is reported" env UI_SHARDS_MAX_TESTS=5 "$0" --check-root "$plant"

  fresh unsharded-job
  edit "$plant/$WORKFLOW" '/^ +shard: / && !done { done = 1; next } { print }'
  expect 1 "times, not once" "a matrix entry that lost its shard is reported" check "$plant"

  fresh unknown-shard
  edit "$plant/$WORKFLOW" '/^ +shard: / && !done { sub(/shard: .*/, "shard: planted"); done = 1 } { print }'
  expect 1 "names a shard this script does not define: planted" "a shard the workflow invents is reported" check "$plant"

  fresh no-argument
  # shellcheck disable=SC2016 # $SHARD is the workflow's text
  edit "$plant/$WORKFLOW" '{ sub(/scripts\/test-app.sh "\$SHARD"/, "scripts/test-app.sh"); print }'
  expect 1 "lacks the line" "a test step that drops the shard is reported" check "$plant"

  expect 2 "no shard 'planted'" "an unknown shard is refused" args planted
  expect 0 "-only-testing:$TARGET/$WARM_UP" "the warm-up selects its class" args warm-up

  # xcodebuild logs, in the words of the CI runs of 2026-11-30.
  # sed reads all its input. head left the writer to die of SIGPIPE under
  # pipefail, and make failed with Error 141 (CI run 50425472145).
  log="$dir/xcodebuild.log"
  line() { printf "Test Case '-[%s.%s %s]' %s\n" "$TARGET" "${1%%/*}" "${1##*/}" "$2"; }
  all_passed() { tests "$dir/healthy" "$1" | while IFS= read -r t; do line "$t" "started (Iteration 1 of 2)."; line "$t" "passed (12.345 seconds)."; done; }
  first="$(tests "$dir/healthy" "$(names | sed -n 1p)" | sed -n 1p)"
  second="$(tests "$dir/healthy" "$(names | sed -n 1p)" | sed -n 2p)"
  other="$(tests "$dir/healthy" "$(names | tail -1)" | sed -n 1p)"

  all_passed "$(names | sed -n 1p)" > "$log"
  expect 0 "tests passed or were skipped" "a log with every test of the shard passes" verify "$dir/healthy" "$(names | sed -n 1p)" "$log"
  expect 1 "  - $other" "a log from the wrong shard names what is missing" verify "$dir/healthy" "$(names | tail -1)" "$log"
  grep -vF -- "${first##*/}]' passed" "$log" > "$log.short"
  expect 1 "  - $first" "a test that did not finish is named" verify "$dir/healthy" "$(names | sed -n 1p)" "$log.short"
  { cat "$log"; line "$other" "passed (1.000 seconds)."; } > "$log.extra"
  expect 1 "does not hold" "a test from another shard in the log is reported" verify "$dir/healthy" "$(names | sed -n 1p)" "$log.extra"

  timeout="exceeded execution time allowance of 2 minutes. The test may have hung."
  { grep -vF -- "${first##*/}]' passed" "$log"; line "$first" "$timeout"; } > "$log.timeout"
  expect 0 "$first" "a test that ran out of time is offered for one more run" timed_out "$log.timeout"
  expect 1 "  - $first" "and the shard is not done without it" verify "$dir/healthy" "$(names | sed -n 1p)" "$log.timeout"
  line "$first" "passed (30.000 seconds)." > "$log.rerun"
  expect 0 "tests passed or were skipped" "the shard is done once the rerun passes" verify "$dir/healthy" "$(names | sed -n 1p)" "$log.timeout" "$log.rerun"
  { grep -vF -- "${first##*/}]' passed" "$log"; line "$first" "$timeout"; line "$first" "passed (124.501 seconds)."; } > "$log.late"
  expect 0 "$first" "a test Xcode marks passed right after it ran out of time is offered for one more run" timed_out "$log.late"
  expect 1 "  - $first" "and that pass does not finish the shard" verify "$dir/healthy" "$(names | sed -n 1p)" "$log.late"
  expect 0 "tests passed or were skipped" "its rerun's pass does" verify "$dir/healthy" "$(names | sed -n 1p)" "$log.late" "$log.rerun"
  { grep -vF -- "${second##*/}]' passed" "$log.timeout"; line "$second" "failed (40.000 seconds)."; line "$second" "failed (41.000 seconds)."; } > "$log.failed"
  expect 1 "failed and did not pass on their retry" "no rerun when a test failed twice" timed_out "$log.failed"
  { cat "$log.timeout"; line "$second" "failed (40.000 seconds)."; } > "$log.retried"
  expect 0 "$first" "a test that failed once and passed does not stop the rerun" timed_out "$log.retried"
  { grep -vF -- "${first##*/}]' passed" "$log"; line "$first" "started (Iteration 1 of 2)."; } > "$log.hung"
  expect 0 "$first" "a test that started and never finished is offered for one more run" timed_out "$log.hung"
  { grep -vF -- "${second##*/}]' passed" "$log"; line "$second" "failed (234.770 seconds)."; } > "$log.lost"
  # Through the script, as CI calls it: inside expect's || set -e is off,
  # and a set -e exit cannot show.
  expect 0 "$second" "a test that failed once and lost its retry with its runner is offered for one more run" bash "$SELF" --timed-out "$log.lost"
  expect 1 "  - $second" "and the shard is not done without it" verify "$dir/healthy" "$(names | sed -n 1p)" "$log.lost"
  line "$second" "passed (60.000 seconds)." > "$log.lost-rerun"
  expect 0 "tests passed or were skipped" "the shard is done once that rerun passes" verify "$dir/healthy" "$(names | sed -n 1p)" "$log.lost" "$log.lost-rerun"
  expect 1 "no test ran out of time" "no rerun without a timeout" timed_out "$log"
  # Every test finished here, so no test hung and none timed out.
  { grep -vF -- "${second##*/}]' passed" "$log"; line "$second" "failed (40.000 seconds)."; line "$second" "started (Iteration 2 of 2)."; line "$second" "failed (41.000 seconds)."; } > "$log.failed-only"
  expect 1 "failed and did not pass on their retry" "a test that failed twice is named when nothing timed out" bash "$SELF" --timed-out "$log.failed-only"
  { cat "$log"; tests "$dir/healthy" "$(names | sed -n 1p)" | sed -n 1,4p | while IFS= read -r t; do line "$t" "$timeout"; done; } \
    | grep -vF -- "]' passed" > "$log.many"
  expect 1 "more than $MAX_RERUN" "no rerun when the simulator times out again and again" timed_out "$log.many"

  if [ "$SELF_TEST_FAILED" -eq 0 ]; then
    echo "self-test: a test in two shards, in none, in the base class and outside a class, a lost class, a lost warm-up, a full shard and a workflow without a shard were caught; logs are read for what ran and what timed out"
  fi
  return "$SELF_TEST_FAILED"
}

case "${1:-}" in
  "") check . ;;
  --self-test) self_test ;;
  --check-root) check "${2:?}" ;;
  --names) names ;;
  --args) args "${2:?usage: $0 --args <shard>}" ;;
  --tests) tests . "${2:?usage: $0 --tests <shard>}" ;;
  --verify)
    [ "$#" -ge 3 ] || { echo "usage: $0 --verify <shard> <log>..." >&2; exit 2; }
    shard="$2"
    shift 2
    verify . "$shard" "$@"
    ;;
  --timed-out) timed_out "${2:?usage: $0 --timed-out <log>}" ;;
  *) echo "usage: $0 [--self-test | --names | --args <shard> | --tests <shard> | --verify <shard> <log>... | --timed-out <log>]" >&2; exit 2 ;;
esac
