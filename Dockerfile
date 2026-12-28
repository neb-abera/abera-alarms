# The Linux toolchain for AlarmCore: the package's logic, tests and format
# check run here, in the same image in CI and on the dev box. The app itself
# needs Xcode and builds on the macOS runner (.github/workflows/ci.yml).
FROM swift:6.4.4-resolute@sha256:59c13ac6d7906b5e6ce9a8c2173c561ff8e21b9a0da3273a4953d880b3c89b1e AS toolchain

WORKDIR /src

# Prose rules (scripts/check-prose.sh) and workflow lint (make lint). Named
# stages, so Dependabot bumps them with the rest.
FROM jdkato/vale:v3.33.1@sha256:730cdabcecbf5f24705abd86daca6044a0a9ad6cdcb70b65351ffd44d9b23c12 AS vale
FROM rhysd/actionlint:1.7.12@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667 AS actionlint
