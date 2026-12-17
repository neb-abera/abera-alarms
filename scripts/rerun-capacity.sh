#!/usr/bin/env bash
#
# rerun-capacity.sh: rerun the jobs GitHub never started for lack of a
# hosted macOS runner.
#
#   scripts/rerun-capacity.sh <owner/repo> <run id> <attempt>
#   scripts/rerun-capacity.sh decide <attempt> <jobs.json>
#   scripts/rerun-capacity.sh --self-test
#
# From 23 Nov to 17 Dec 2026, 91 macOS jobs in abera-alarms and
# aberatech-app were cancelled with no step run and the annotation "The job
# was not acquired by Runner of type hosted even after multiple attempts".
# They waited 15 to 239 minutes first, 49 at the median. 58 runs lost at
# least one required check that way, and each needed a rerun by hand.
#
# The run is rerun only when all of these hold:
#   - at least one job was cancelled with no step and that annotation
#   - no other job was cancelled, since a newer push or a person did that
#   - no job failed, since a failure needs a fix and not a rerun
#   - the attempt is below MAX_ATTEMPTS
#
# `decide` reads a JSON array of jobs, each {name, conclusion, steps,
# annotations}, and prints `rerun` or `skip: <reason>`.

set -euo pipefail

MAX_ATTEMPTS=${MAX_ATTEMPTS:-3}
CAPACITY='was not acquired by Runner of type hosted'

decide() {
  local attempt=$1 jobs=$2
  jq -r --arg cap "$CAPACITY" --argjson attempt "$attempt" --argjson max "$MAX_ATTEMPTS" '
    def capacity: .conclusion == "cancelled" and .steps == 0
      and any(.annotations[]; contains($cap));
    [.[] | select(capacity)] as $cap_jobs
    | [.[] | select(.conclusion == "cancelled" and (capacity | not))] as $other
    | [.[] | select(.conclusion == "failure" or .conclusion == "timed_out")] as $failed
    | if ($cap_jobs | length) == 0 then "skip: no job lost to runner capacity"
      elif ($other | length) > 0 then "skip: \($other | length) job(s) cancelled for another reason: \([$other[].name] | join(", "))"
      elif ($failed | length) > 0 then "skip: \($failed | length) job(s) failed: \([$failed[].name] | join(", "))"
      elif $attempt >= $max then "skip: attempt \($attempt) of \($max)"
      else "rerun" end
  ' "$jobs"
}

# jobs <repo> <run> <attempt>: the attempt's jobs with their annotations.
jobs() {
  local repo=$1 run=$2 attempt=$3
  gh api --paginate "repos/$repo/actions/runs/$run/attempts/$attempt/jobs?per_page=100" \
    --jq '.jobs[] | {id, name, conclusion, steps: (.steps | length)}' |
    while IFS= read -r job; do
      local id annotations='[]'
      id=$(jq -r .id <<<"$job")
      if [ "$(jq -r '.conclusion == "cancelled" and .steps == 0' <<<"$job")" = true ]; then
        annotations=$(gh api "repos/$repo/check-runs/$id/annotations" --jq '[.[].message]')
      fi
      jq -c --argjson a "$annotations" '. + {annotations: $a}' <<<"$job"
    done | jq -s .
}

self_test() {
  local dir fails=0
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' RETURN
  local cap='{"name":"app (Xcode 27, steps)","conclusion":"cancelled","steps":0,"annotations":["The job was not acquired by Runner of type hosted even after multiple attempts"]}'
  local ok='{"name":"core","conclusion":"success","steps":7,"annotations":[]}'
  local push='{"name":"app (Xcode 27, screens)","conclusion":"cancelled","steps":0,"annotations":["Canceling since a higher priority waiting request for CI-refs/pull/106/merge exists"]}'
  local midrun='{"name":"app (Xcode 26.5, system)","conclusion":"cancelled","steps":5,"annotations":[]}'
  local failed='{"name":"app (Xcode 26.5, steps)","conclusion":"failure","steps":9,"annotations":[]}'

  expect() {
    local want=$1 why=$2 attempt=$3 json=$4 got
    printf '%s' "$json" > "$dir/jobs.json"
    got=$(decide "$attempt" "$dir/jobs.json")
    case "$got" in
      "$want"*) echo "ok: $why" ;;
      *) echo "FAIL: $why: wanted '$want', got '$got'" >&2; fails=$((fails + 1)) ;;
    esac
  }

  expect rerun "a job lost to capacity, the rest green" 1 "[$cap,$ok]"
  expect rerun "two jobs lost to capacity on attempt 2" 2 "[$cap,$cap,$ok]"
  expect skip "every job green" 1 "[$ok,$ok]"
  expect skip "a newer push cancelled a job" 1 "[$cap,$push]"
  expect skip "a job cancelled after it started" 1 "[$cap,$midrun]"
  expect skip "a job failed its tests" 1 "[$cap,$failed]"
  expect skip "attempt 3 is the last" 3 "[$cap,$ok]"
  expect skip "no step and cancelled, without the capacity note" 1 "[${cap/was not acquired/was acquired},$ok]"

  [ "$fails" -eq 0 ] || { echo "rerun-capacity self-test: $fails failed" >&2; return 1; }
  echo "rerun-capacity self-test: all passed"
}

case "${1:-}" in
  --self-test) self_test ;;
  decide) decide "$2" "$3" ;;
  */*)
    repo=$1 run=$2 attempt=$3
    # A person or a session may have rerun it already. Leave that attempt be.
    latest=$(gh api "repos/$repo/actions/runs/$run" --jq .run_attempt)
    if [ "$latest" -gt "$attempt" ]; then
      echo "run $run attempt $attempt: skip: attempt $latest already exists"
      exit 0
    fi
    jobs "$repo" "$run" "$attempt" > "${RUNNER_TEMP:-/tmp}/rerun-capacity-jobs.json"
    verdict=$(decide "$attempt" "${RUNNER_TEMP:-/tmp}/rerun-capacity-jobs.json")
    echo "run $run attempt $attempt: $verdict"
    if [ "$verdict" = rerun ] && [ -z "${DRY_RUN:-}" ]; then
      gh api -X POST "repos/$repo/actions/runs/$run/rerun-failed-jobs" >/dev/null
      echo "::notice::Reran run $run: GitHub had no hosted macOS runner for its cancelled jobs."
    fi
    ;;
  *) sed -n '3,9p' "$0" >&2; exit 2 ;;
esac
