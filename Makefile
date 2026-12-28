# The Linux gates for AlarmCore and AberaCore, in the pinned Swift image. The app's build,
# unit and UI tests need Xcode: see README.md, "Build the app".
IMAGE := abera-alarms-$(notdir $(CURDIR)):toolchain
HOST_UID := $(shell id -u)
HOST_GID := $(shell id -g)
RUN := docker run --rm --user $(HOST_UID):$(HOST_GID) -e HOME=/tmp -v $(CURDIR):/src -w /src/Packages/AlarmCore $(IMAGE)
# abera.tech's package, moved in from the aberaTech app on 2026-12-25.
RUN_SITE := docker run --rm --user $(HOST_UID):$(HOST_GID) -e HOME=/tmp -v $(CURDIR):/src -w /src/Packages/AberaCore $(IMAGE)

.PHONY: image test coverage format lint gates check prose clean

# The lowest line coverage each package may report. Raise it when the number clears it.
COVERAGE_FLOOR := 96
SITE_COVERAGE_FLOOR := 96

image:
	docker build --target toolchain -t $(IMAGE) .

test: image
	$(RUN) swift test --enable-code-coverage
	$(RUN_SITE) swift test --enable-code-coverage

coverage: test
	$(RUN) ../../scripts/coverage.sh $(COVERAGE_FLOOR)
	$(RUN_SITE) ../../scripts/coverage.sh $(SITE_COVERAGE_FLOOR)

format: image
	$(RUN) swift format --in-place --recursive Sources Tests ../AberaCore/Sources ../AberaCore/Tests ../../App ../../AppUITests ../../AlarmsWidget

LINT_IMAGE = $(shell sed -n 's|^FROM \(rhysd/actionlint:[^ ]*\) AS actionlint$$|\1|p' Dockerfile)

lint: image
	$(RUN) swift format lint --strict --recursive Sources Tests ../AberaCore/Sources ../AberaCore/Tests ../../App ../../AppUITests ../../AlarmsWidget
	@test -n "$(LINT_IMAGE)" || { echo "error: no 'FROM rhysd/actionlint:... AS actionlint' stage in the Dockerfile" >&2; exit 1; }
	docker run --rm --user $(HOST_UID):$(HOST_GID) -v $(CURDIR):/repo:ro -w /repo --entrypoint actionlint $(LINT_IMAGE) -color
	docker run --rm --user $(HOST_UID):$(HOST_GID) -v $(CURDIR):/repo:ro -w /repo --entrypoint shellcheck $(LINT_IMAGE) scripts/*.sh

prose:
	scripts/check-prose.sh

gates:
	node scripts/asc-certificates.mjs --self-test
	node scripts/asc-capabilities.mjs --self-test
	node scripts/asc-app-name.mjs --self-test
	scripts/check-version.sh --self-test
	scripts/check-version.sh
	scripts/check-concurrency.sh --self-test
	scripts/check-concurrency.sh
	scripts/check-alarm-sound.sh --self-test
	scripts/check-alarm-sound.sh
	scripts/check-one-ring-path.sh --self-test
	scripts/check-one-ring-path.sh
	scripts/check-responsive-edits.sh --self-test
	scripts/check-responsive-edits.sh
	scripts/check-alarm-row.sh --self-test
	scripts/check-alarm-row.sh
	scripts/check-app-launch.sh --self-test
	scripts/check-app-launch.sh
	scripts/check-bare-date.sh --self-test
	scripts/check-bare-date.sh
	scripts/check-one-delete.sh --self-test
	scripts/check-one-delete.sh
	scripts/check-required-contexts.sh --self-test
	scripts/check-required-contexts.sh
	scripts/app-changed.sh --self-test
	scripts/ui-shards.sh --self-test
	scripts/ui-shards.sh
	scripts/check-prose.sh --self-test
	scripts/check-prose.sh
	scripts/rerun-capacity.sh --self-test
	scripts/check-row-taps.sh --self-test
	scripts/check-row-taps.sh
	scripts/check-app-launch.sh --self-test
	scripts/check-app-launch.sh

check: lint coverage gates

clean:
	docker image rm -f $(IMAGE)
