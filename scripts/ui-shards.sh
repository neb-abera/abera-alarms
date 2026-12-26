#!/usr/bin/env bash
#
# ui-shards.sh: the UI tests run in shards, one CI job each, and every test
# runs in exactly one shard.
#
# A shard is a set of test classes in AppUITests, named in SHARDS below.
# A class too long for one shard is cut in slices: AlarmsUITests:2/3 is
# its 2nd, 5th, 8th test and so on, in source order. The last shard skips
# what the others run, so a new test class lands in it with no list to
# edit, and a new test in an old class runs where its class or slice runs.
#
# Each shard has a time budget: 80% of the time limit of the CI step that
# runs it. The check adds the recorded time of each of its tests
# (scripts/ui-test-times.tsv, 60 seconds for a test not in it) to the
# job's own time before the first test, and fails when the sum passes the
# budget. --record reads CI logs and prints the times file anew. scripts/test-app.sh asks this script which tests to
# pass to xcodebuild, so the check and the run read one definition.
#
#   scripts/ui-shards.sh                        check the split
#   scripts/ui-shards.sh --self-test            prove the check can fail
#   scripts/ui-shards.sh --names                the shards, one per line
#   scripts/ui-shards.sh --args <shard>         xcodebuild's test selection
#   scripts/ui-shards.sh --tests <shard>        the tests, as Class/test
#   scripts/ui-shards.sh --verify <shard> <log>...
#   scripts/ui-shards.sh --timed-out <log>
#   scripts/ui-shards.sh --record <log>...      the times file, from CI logs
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
# minutes, so they run in a shard of their own. On 2026-12-21 the steps
# shard finished its tests at minute 68 of 70 (CI run 50756732576), so the
# tests were cut into four shards of about 50 minutes each, by time.
# The two delayed-ring tests wait out 4 to 7 minutes each (2026-12-19), so
# they run with the system shard's rings.
# HeardAtUITests waits out a real ring too (2026-12-25).
# On 2026-12-22 main's tests plus LeaveAtOnceUITests put steps at 56.4
# minutes, over its 56. One of LeaveAtOnce's three rings runs in system.
# The same day all four Xcode 27 shards sat within 1.5 minutes of their
# 56, so a fifth shard, alarms, took a share of each, by time: 46.6 to 48.0
# minutes each by the recorded times (abera-alarms #116).
# On 2026-12-25 the aberaTech app's 31 UI tests moved in as SiteUITests,
# about 12 minutes by their times on the aberaTech app's CI. A third went
# to each of three shards with room.
# On 2026-12-25 StepDragUITests put steps at 59.1 minutes. No shard had 5
# minutes free, so its 5 tests went in thirds to mixed, screens, and steps.
SHARDS="${UI_SHARDS:-screens only AlarmsUITests:1/2 EditorWidthUITests LargeTextUITests SiteUITests:1/3 StepDragUITests:2/3
mixed only AlarmsUITests:2/2 DecimalHoursUITests:1/2 SiteUITests:2/3 StepPlaceUITests StepDragUITests:1/3
system only DayUITests:1/2 LockScreenUITests DelayRingUITests TabLayoutUITests LeaveAtOnceUITests:1/3 DecimalHoursUITests:2/2 HeardAtUITests
alarms only DayUITests:2/2 StepsUITests:1/3 WidgetUITests SiteUITests:3/3
steps skip AlarmsUITests EditorWidthUITests LargeTextUITests DecimalHoursUITests DayUITests LockScreenUITests DelayRingUITests TabLayoutUITests LeaveAtOnceUITests:1/3 StepsUITests:1/3 WidgetUITests SiteUITests StepPlaceUITests HeardAtUITests StepDragUITests:1/3 StepDragUITests:2/3}"
# 60 tests took 30 minutes on the slowest run of 2026-11-30.
MAX_TESTS="${UI_SHARDS_MAX_TESTS:-80}"
MAX_RERUN=3
WORKFLOW=.github/workflows/ci.yml
# The CI step whose time limit sets the budget.
STEP_NAME="build, then run one shard of the UI tests in the simulator"
TIMES="${UI_TEST_TIMES:-scripts/ui-test-times.tsv}"
BUDGET_PERCENT=80
# Seconds from the start of the step to the end of the tests, less the
# tests' own times: boot, build, warm-up, and each test's launch. The
# most on 18 Xcode 27 shard runs of 20 and 21 December 2026 was 1033.
OVERHEAD="${UI_SHARDS_OVERHEAD:-1040}"
# Seconds for a test the times file does not list.
DEFAULT_TEST=60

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
    $1 == "test" { tests[++n] = $2 "/" $3; class_of[n] = $2; has_tests[$2] = 1; index_in[n] = ++seen[$2] }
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
        entries[s] = fields - 2
        for (i = 3; i <= fields; i++) {
          entry[s, i - 2] = f[i]; c = f[i]
          if (c ~ /:/) {
            if (c !~ /^[A-Za-z0-9_]+:[0-9]+\/[0-9]+$/) { problem("cannot read the slice " c " in the shard " name[s] ": write Class:k/n"); entry[s, i - 2] = ""; continue }
            split(c, part, /[:\/]/); c = part[1]
            if (part[2] + 0 < 1 || part[2] + 0 > part[3] + 0 || part[3] + 0 < 2) { problem("the slice " f[i] " in the shard " name[s] " needs 1 <= k <= n and n >= 2"); entry[s, i - 2] = "" }
          }
          if (!(c in has_tests)) problem("the shard " name[s] " names " c ", which is not a test class in AppUITests")
          if (c == warm) problem("the shard " name[s] " names the warm-up class " warm)
        }
      }
      for (t = 1; t <= n; t++) {
        c = class_of[t]
        if (c == warm) { print "run warm-up", tests[t]; continue }
        print "run all", tests[t]
        hits = 0
        for (s = 1; s <= shard_count; s++) {
          inside = 0
          for (i = 1; i <= entries[s]; i++) {
            e = entry[s, i]
            if (e == c) inside = 1
            else if (index(e, c ":") == 1) {
              split(e, part, /[:\/]/)
              if ((index_in[t] - 1) % part[3] == part[2] - 1) { inside = 1; print "pick", name[s], e, tests[t] }
            }
          }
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
      # A slice is named test by test.
      { model .; printf '%s\n' "$SHARDS" | sed 's/^/shard /'; } | awk -v shard="$1" -v target="$TARGET" -v warm="$WARM_UP" '
        $1 == "pick" && $2 == shard { picked[$3] = picked[$3] " " $4 }
        $1 == "shard" && $2 == shard {
          for (i = 4; i <= NF; i++) {
            if ($i !~ /:/) { print "-" $3 "-testing:" target "/" $i; continue }
            k = split(picked[$i], one, " ")
            for (j = 1; j <= k; j++) print "-" $3 "-testing:" target "/" one[j]
          }
          if ($3 == "skip") print "-skip-testing:" target "/" warm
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

# The timeout-minutes of the step that runs a shard.
step_limit() { # step_limit <root>
  awk -v step="$STEP_NAME" '
    index($0, "- name: " step) { inside = 1; next }
    inside && /^ +- / { exit }
    inside && /^ +timeout-minutes: *[0-9]+/ { sub(/^[^:]*: */, ""); print $1 + 0; exit }
  ' "$1/$WORKFLOW"
}

# The times file, from CI logs. Each class takes its times from the log
# where its tests took longest in all, so the file holds a real slow run
# of each class, not the slowest moment of each test from different runs.
# A test's retries in one log are added. A test that slowest log lacks
# takes its most from the other logs. Seconds are rounded up.
record() { # record <log>...
  local f
  echo "# Seconds each UI test took on CI, from scripts/ui-shards.sh --record."
  echo "# Refresh it from the Xcode 27 shard logs when a shard nears its budget."
  for f in "$@"; do
    sed -nE "s/^.*Test Case '-\\[[A-Za-z0-9_]+\\.([A-Za-z0-9_]+) ([A-Za-z0-9_]+)\\]' (passed|failed|skipped) \\(([0-9.]+) seconds\\).*/\\1 \\2 \\4/p" "$f" \
      | awk -v src="$f" -v warm="$WARM_UP" '$1 != warm { print src, $1, $2, $3 }'
  done | awk '
    { key = $1 SUBSEP $2 SUBSEP $3; if (!(key in sec)) { order[++n] = key }; sec[key] += $4; class_sum[$1, $2] += $4 }
    END {
      for (k in class_sum) { split(k, p, SUBSEP); if (!(p[2] in top) || class_sum[k] > top[p[2]]) { top[p[2]] = class_sum[k]; slow[p[2]] = p[1] } }
      for (i = 1; i <= n; i++) {
        split(order[i], p, SUBSEP); t = p[2] "/" p[3]
        if (p[1] == slow[p[2]]) chosen[t] = sec[order[i]]
        if (sec[order[i]] > most[t]) most[t] = sec[order[i]]
      }
      for (t in most) { v = (t in chosen) ? chosen[t] : most[t]; s = int(v); if (s < v) s++; printf "%s\t%d\n", t, s }
    }' | LC_ALL=C sort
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

  # Each shard's recorded time against its budget.
  limit="$(step_limit "$root")"
  if [ -z "$limit" ]; then
    echo "error: $WORKFLOW has no timeout-minutes on the step '$STEP_NAME'" >&2
    status=1
    limit=0
  fi
  [ -f "$root/$TIMES" ] || { echo "error: $TIMES not found" >&2; status=1; }
  budget=$((limit * 60 * BUDGET_PERCENT / 100))
  times="$( { [ -f "$root/$TIMES" ] && grep -v '^#' "$root/$TIMES" | sed 's/^/time /'; printf '%s\n' "$out"; } \
    | awk -v overhead="$OVERHEAD" -v fallback="$DEFAULT_TEST" -v budget="$budget" -v limit="$limit" '
      $1 == "time" { recorded[$2] = $3; next }
      $1 == "run" && $2 != "all" && $2 != "warm-up" { sum[$2] += ($3 in recorded) ? recorded[$3] : fallback; next }
      $1 == "count" { order[++n] = $2; tests[$2] = $3 }
      END {
        for (i = 1; i <= n; i++) {
          s = order[i]; total = overhead + sum[s]
          printf "  - %s: %d tests, %.1f of %d minutes\n", s, tests[s], total / 60, limit
          if (total > budget) printf "error the shard %s takes %.1f minutes by its recorded times, more than %d%% of the %d-minute limit: move a class or a slice to another shard, or add a shard\n", s, total / 60, budget * 100 / (limit * 60), limit
        }
      }')"
  if grep -q '^error ' <<<"$times"; then
    printf '%s\n' "$times" | sed -n 's/^error /error: /p' >&2
    status=1
  fi

  if [ "$status" -eq 0 ]; then
    echo "every UI test runs in exactly one shard, CI runs each shard on Xcode $(printf '%s' "$xcodes" | tr '\n' ' ' | sed 's/ / and /g'), and each fits $BUDGET_PERCENT% of its $limit-minute limit by its recorded times:"
    printf '%s\n' "$times"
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
    mkdir -p "$dir/$1/$(dirname "$TIMES")"
    cp "$TIMES" "$dir/$1/$TIMES"
    plant="$dir/$1"
  }
  # Written to a new file and moved over: sed -i differs on GNU and BSD.
  edit() { # edit <file> <awk program>
    awk "$2" "$1" > "$1.planted" && mv "$1.planted" "$1"
  }
  first_class="$(printf '%s\n' "$SHARDS" | awk 'NR == 1 { sub(/:.*/, "", $3); print $3 }')"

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

  fresh sliced
  expect 1 "runs in no shard" "a slice no shard runs is reported" \
    env UI_SHARDS="a only $first_class:1/2
b skip $first_class" "$0" --check-root "$plant"
  expect 1 "cannot read the slice" "a slice written wrong is reported" \
    env UI_SHARDS="a only $first_class:x
b skip $first_class:x" "$0" --check-root "$plant"
  expect 1 "needs 1 <= k <= n" "a slice past its count is reported" \
    env UI_SHARDS="a only $first_class:3/2
b skip $first_class:3/2" "$0" --check-root "$plant"
  expect 0 "-only-testing:$TARGET/$first_class/" "a slice is selected test by test" args "$(names | sed -n 1p)"

  fresh slow
  expect 1 "more than $BUDGET_PERCENT% of the" "a shard over its time budget is reported" \
    env UI_SHARDS_OVERHEAD=100000 "$0" --check-root "$plant"
  printf '%s/testNeverRecorded\t1\n' "$first_class" > "$plant/$TIMES"
  expect 1 "more than $BUDGET_PERCENT% of the" "an unrecorded test counts $DEFAULT_TEST seconds, so a budget holds them" \
    env UI_SHARDS_OVERHEAD=$(( $(step_limit .) * 60 * BUDGET_PERCENT / 100 - DEFAULT_TEST + 1 )) "$0" --check-root "$plant"
  awk -v step="$STEP_NAME" '{ if (index($0, "- name: " step)) skip = 1; if (skip && /timeout-minutes/) { skip = 0; next } print }' \
    "$plant/$WORKFLOW" > "$plant/$WORKFLOW.planted" && mv "$plant/$WORKFLOW.planted" "$plant/$WORKFLOW"
  expect 1 "no timeout-minutes on the step" "a test step without a time limit is reported" check "$plant"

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
  { line "$first" "passed (12.200 seconds)."; line "$second" "failed (40.000 seconds)."; line "$second" "passed (41.500 seconds)."; } > "$log.times"
  line "$first" "passed (20.100 seconds)." > "$log.times2"
  expect 0 "$(printf '%s\t13' "$first")" "--record takes each test from the log where its class took longest, rounded up" record "$log.times" "$log.times2"
  expect 0 "$(printf '%s\t82' "$second")" "and adds a test's retry to its first run" record "$log.times" "$log.times2"

  if [ "$SELF_TEST_FAILED" -eq 0 ]; then
    echo "self-test: a test in two shards, in none, in the base class and outside a class, a lost class, a lost warm-up, a full shard, a shard over its time budget, a wrong or missing slice and a workflow without a shard were caught; logs are read for what ran and what timed out"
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
  --record)
    shift
    [ "$#" -ge 1 ] || { echo "usage: $0 --record <log>..." >&2; exit 2; }
    record "$@"
    ;;
  *) echo "usage: $0 [--self-test | --names | --args <shard> | --tests <shard> | --verify <shard> <log>... | --timed-out <log> | --record <log>...]" >&2; exit 2 ;;
esac
