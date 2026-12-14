# The Linux toolchain for AlarmCore: the package's logic, tests and format
# check run here, in the same image in CI and on the dev box. The app itself
# needs Xcode and builds on the macOS runner (.github/workflows/ci.yml).
FROM swift:6.4.3-resolute@sha256:10df901a5bd38aaffcf9e321bf7370b7cba12dc1d7c4e878bc79f3b074b79ca7 AS toolchain

WORKDIR /src

# Prose rules (scripts/check-prose.sh) and workflow lint (make lint). Named
# stages, so Dependabot bumps them with the rest.
FROM jdkato/vale:v3.29.0@sha256:6cc1dc7b094ff1d93cee6af6a7ae7e46edf5a81fa4eb775e01e05bda0f2260a9 AS vale
FROM rhysd/actionlint:1.7.12@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667 AS actionlint
