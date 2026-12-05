GO            ?= go
# Tools are installed by each developer, not pinned in go.mod (make check-tools
# tells you what is missing; make install-tools installs benchstat); CI pins
# the same golangci-lint version.
GOLANGCI_LINT ?= golangci-lint
GOLANGCI_LINT_MOD     := github.com/golangci/golangci-lint/v2
# Keep in sync with the golangci-lint-action version in .github/workflows/ci.yml.
GOLANGCI_LINT_VERSION := v2.15.0
GOLANGCI_LINT_INSTALL := https://golangci-lint.run/docs/welcome/install/
BENCHSTAT     ?= benchstat
BENCHSTAT_MOD     := golang.org/x/perf
BENCHSTAT_PKG     := $(BENCHSTAT_MOD)/cmd/benchstat
BENCHSTAT_VERSION := v0.0.0-20261117185222-4febdb082b2c
# install-tools installs these (TOOLS=benchstat to pick).
TOOLS         ?= benchstat
# git-cliff writes CHANGELOG.md from the git history (cliff.toml).
GIT_CLIFF     ?= git-cliff
COVERPROFILE  ?= coverage.out
# Benchmarks: BENCH filters by name; BENCH_COUNT repeats each one so that
# benchstat can report mean ± variation instead of a single noisy run.
# BENCH_PKG is the package pattern to benchmark (make bench only).
BENCH         ?= .
BENCH_COUNT   ?= 6
BENCH_PKG     ?= ./...
# bench-compare: the git ref to compare the working tree against.
BASE          ?= devel

.DEFAULT_GOAL := help
# Workflow targets (task, ci) chain their steps as prerequisites, which make
# runs left to right. .NOTPARALLEL keeps that order under make -j: go already
# builds and tests in parallel on its own.
.NOTPARALLEL:
.PHONY: help task ci check-tools check-golangci-lint check-benchstat install-tools test cover bench bench-compare lint lint-fix fmt fmt-check mod-check tidy changelog changelog-unreleased clean

help: ## Show available targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*## "}{printf "  %-20s %s\n",$$1,$$2}'

task: tidy lint-fix fmt ci ## Before a commit: tidy, fix, format, then run ci (edits files)

ci: mod-check fmt-check lint cover ## All checks, read-only: mod-check, fmt-check, lint, cover (same as CI)

check-tools: check-golangci-lint check-benchstat ## Check every tool: missing → error with how to install it; other version → warning

# Each target checks only the tools it runs.
check-golangci-lint:
	@bash scripts/check-tool.sh GOLANGCI_LINT $(GOLANGCI_LINT) $(GOLANGCI_LINT_MOD) $(GOLANGCI_LINT_VERSION) "$(GOLANGCI_LINT_INSTALL)"

check-benchstat:
	@bash scripts/check-tool.sh BENCHSTAT $(BENCHSTAT) $(BENCHSTAT_MOD) $(BENCHSTAT_VERSION) "make install-tools TOOLS=benchstat"

install-tools: ## go install the pinned benchstat (needs network)
	$(if $(filter-out benchstat,$(TOOLS)),$(error unknown TOOLS: $(filter-out benchstat,$(TOOLS)); known: benchstat))
	$(if $(filter benchstat,$(TOOLS)),$(GO) install $(BENCHSTAT_PKG)@$(BENCHSTAT_VERSION))

test: ## Run all tests with the race detector
	$(GO) test -race -count=1 ./...

cover: ## Run tests with a coverage summary
	$(GO) test -race -covermode=atomic -coverprofile=$(COVERPROFILE) ./...
	$(GO) tool cover -func=$(COVERPROFILE) | tail -1

bench: check-benchstat ## Benchmarks (time, B/op, allocs/op) x BENCH_COUNT into bench.out, summarised by benchstat
	$(GO) test -run='^$$' -bench='$(BENCH)' -benchmem -count=$(BENCH_COUNT) $(BENCH_PKG) > bench.out || { cat bench.out; exit 1; }
	$(BENCHSTAT) bench.out

bench-compare: check-benchstat ## Benchmarks of BASE (default devel) vs the working tree, compared by benchstat
	BENCH='$(BENCH)' BENCH_COUNT=$(BENCH_COUNT) BENCHSTAT='$(BENCHSTAT)' bash scripts/bench-compare.sh $(BASE)

lint: check-golangci-lint ## go vet + golangci-lint
	$(GO) vet ./...
	$(GOLANGCI_LINT) run ./...

lint-fix: check-golangci-lint ## go fix + golangci-lint --fix (edits files)
	$(GO) fix ./...
	$(GOLANGCI_LINT) run --fix ./...

fmt: check-golangci-lint ## Format the code (gofumpt + gci)
	$(GOLANGCI_LINT) fmt ./...

fmt-check: check-golangci-lint ## Fail if any file is not formatted
	$(GOLANGCI_LINT) fmt --diff ./...

mod-check: ## Fail if go.mod/go.sum need tidying (read-only, needs go 1.23+), then verify
	$(GO) mod tidy -diff
	$(GO) mod verify

tidy: ## go mod tidy + verify
	$(GO) mod tidy && $(GO) mod verify

changelog: ## Regenerate CHANGELOG.md from the git history (git-cliff)
	$(GIT_CLIFF) -o CHANGELOG.md

changelog-unreleased: ## Preview the next release's changelog section (git-cliff)
	$(GIT_CLIFF) --unreleased

print-%: # make print-COVERPROFILE: print a variable
	@echo '$($*)'

clean: ## Remove build artefacts
	rm -f coverage.out coverage.txt bench.out bench-base.out
