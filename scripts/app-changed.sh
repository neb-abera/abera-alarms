#!/usr/bin/env bash
#
# app-changed.sh: does this pull request change anything the macOS jobs
# build or run?
#
#   scripts/app-changed.sh              print app=true or app=false
#   scripts/app-changed.sh --self-test  prove it can say both
#
# It reads EVENT_NAME, BASE_SHA and HEAD_SHA from the environment.
# The `paths` job in ci.yml, codeql.yml and testflight.yml appends its
# output to $GITHUB_OUTPUT. On app=false the Xcode jobs, CodeQL Swift and
# the Release archive run on Linux and skip their steps, so each required
# check still reports success.
#
# GitHub runs 5 macOS jobs at a time on this plan, and a pull request asks
# for 6. On 2026-12-21, 19 runs on 9 branches were queued and no Xcode 27
# job had started for two hours.
#
# A file is outside the app only when it matches a pattern below: docs,
# the Linux gates' own config, and Docker. Any other file, a new one
# included, counts as the app. Every workflow file and everything under
# scripts/ counts, because a bump to an action or a helper script can
# change what the macOS jobs run.
#
# Anything but a pull request (a push to main, a merge group, the weekly
# run, a manual run) prints app=true.

set -euo pipefail

# Files no macOS job reads. Bash glob patterns, matched against the whole
# path.
OUTSIDE=(
  '*.md'
  LICENSE
  NOTICE
  .editorconfig
  .gitattributes
  .dockerignore
  .swift-format
  .vale.ini
  '.vale/*'
  Dockerfile
  Makefile
  .github/dependabot.yml
  .github/actionlint.yaml
  .github/required-checks
)

# classify: reads changed paths on stdin, prints app=true|false.
classify() {
  local path pattern outside any=0 app=false
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    any=1
    outside=0
    for pattern in "${OUTSIDE[@]}"; do
      # shellcheck disable=SC2053 # the pattern is a glob on purpose
      if [[ $path == $pattern ]]; then outside=1; break; fi
    done
    [ "$outside" = 1 ] || app=true
  done
  [ "$any" = 1 ] || app=true
  echo "app=$app"
}

if [ "${1:-}" = --self-test ]; then
  fail=0
  expect() {
    local want=$1 got
    got=$(printf '%s\n' "${@:2}" | classify)
    if [ "$got" != "app=$want" ]; then
      echo "self-test: want app=$want, got $got for: ${*:2}" >&2
      fail=1
    fi
  }
  expect false README.md
  expect false docs/x.md .vale/styles/Abera/Dash.yml Makefile
  expect false Dockerfile .dockerignore
  expect true App/DayView.swift
  expect true README.md App/DayView.swift
  expect true Packages/AlarmCore/Package.resolved
  expect true project.yml
  expect true a-file-nobody-listed
  expect true scripts/test-app.sh
  expect true scripts/check-version.sh
  expect true scripts/app-changed.sh
  # A Dependabot bump to an action the Xcode jobs use runs them.
  expect true .github/workflows/ci.yml
  expect true .github/workflows/scorecard.yml
  expect true README.md .github/workflows/testflight.yml
  # An empty diff runs everything rather than skip on a fetch that failed.
  expect true
  if [ "$fail" = 0 ]; then echo "app-changed self-test: ok"; fi
  exit "$fail"
fi

if [ "${EVENT_NAME:-}" != pull_request ]; then
  echo "app=true"
  exit 0
fi

: "${BASE_SHA:?}" "${HEAD_SHA:?}"
files=$(git diff --name-only "$BASE_SHA...$HEAD_SHA")
if [ -z "$files" ]; then
  echo "app=true"
  exit 0
fi
printf '%s\n' "$files" | classify
