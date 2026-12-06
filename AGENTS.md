# Agent Context: xpool

This document provides an architectural overview, development workflows, and coding conventions for the `xpool` project, for any coding agent or contributor.

## Project Overview

`xpool` is a tiny, type-safe generic wrapper around the standard library's
[`sync.Pool`](https://pkg.go.dev/sync#Pool). It removes the `interface{}` /
`any` casting boilerplate of `sync.Pool` and adds first-class support for
resettable ("monadic") objects. It targets **Go 1.18+** (generics) and has no
production dependencies beyond `testify` (used only in tests).

The library is organized in two layers: a niladic **core** (`xpool`, repo root)
and a **monadic** layer (`monadic`) that composes it for objects whose reset
takes an argument.

### Core Package (`xpool`, repo root)

The foundation, in `pool.go`. It deals only with a generic type `T` and never
needs reflection.

- **`Pool[T]`:** the central interface — `Get() T` / `Put(T)`. For convenience,
  a `*sync.Pool` already satisfies `Pool[any]` (asserted near the top of `pool.go`).
- **`New`:** plain pool with no reset behavior. Every constructor (in both
  packages) panics if `ctor` is nil.
- **`NewWithResetter`:** constrains `T` to the `Resetter` interface (`Reset()`)
  and calls it before each `Put`.
- **`NewWithCustomResetter`:** takes an arbitrary `func(T)` reset callback (must
  be thread-safe; panics if nil). Useful for logging, tracing, or non-`Resetter`
  types.
- **`NewWithFallibleResetter`:** takes a `func(T) error` reset callback plus an
  optional `func(err error, object T)` error handler. If the reset fails on
  `Put`, the object is dropped (not pooled) and the handler is invoked. Panics
  if the resetter is nil.
- **Internals:** `simplePool[T]` wraps a `*sync.Pool`, storing values as `any`
  and type-asserting on `Get` with a `ctor()` fallback when the pool is empty.
  `resettablePool[T]` decorates another `Pool[T]`, running the reset callback
  before delegating `Put`. `fallibleResettablePool[T]` is the error-aware
  variant.

### Monadic Package (`monadic`)

For objects whose reset takes a value — e.g. `bytes.Reader.Reset(b)` or
`gzip.Writer.Reset(w)`. In `monadic/pool.go`.

- **`Pool[S, T]`:** `Get(state S) T` / `Put(T)`. `Get` resets the object **with**
  the state; `Put` resets it back to the **zero value of S** (the unit of
  delivery returns clean).
- **`New`:** constrains `T` to `Resetter[S]` (`Reset(state S)`).
- **`NewWithCustomResetter`:** takes a `func(object T, state S)` resetter,
  letting you adapt types whose reset signature differs (see the `flate.Resetter`
  example in `monadic/pool_test.go`). Panics if the resetter is nil.
- **`NewWithFallibleResetter`:** takes a `func(object T, state S) error` resetter
  plus an optional error handler. On `Get` failure the pooled object is discarded
  and rebuilt via `ctor` (best effort); on `Put` failure the object is dropped.
  Each failure is reported to the handler. Panics if the resetter is nil.
- **Internals:** built on top of `xpool.NewWithCustomResetter` — the monadic pool
  supplies the on-put resetter (zero value of `S`) to the core pool and applies
  the on-get resetter itself in `resettableMonadicPool.Get`. The fallible variant
  (`fallibleMonadicPool[S, T]`) layers on `xpool.NewWithFallibleResetter`.

Key design point: a resetter is **optional** in `xpool` but **mandatory** in
`monadic`. If you don't want a resetter, use a plain `xpool.Pool`.

## Building and Running

The project uses a `Makefile` for workflow automation (`make help` lists
every target).

| Command | Description |
| :--- | :--- |
| `make test` | Runs all tests with the race detector. |
| `make cover` | Runs tests with race + atomic coverage into `coverage.out`. |
| `make lint` | Runs `go vet` and `golangci-lint` with the project's configuration. |
| `make lint-fix` | Runs `go fix` and `golangci-lint run --fix`. |
| `make fmt` | Formats the codebase via `golangci-lint fmt` (`gofumpt`, `gci`). |
| `make tidy` | Runs `go mod tidy` and `go mod verify`. |
| `make mod-check` | Fails if `go.mod`/`go.sum` are not tidy. |
| `make ci` | Full pre-push gate: `mod-check` + `fmt-check` + `lint` + `cover`. |
| `make task` | Before a commit: `tidy` + `lint-fix` + `fmt`, then `ci` (edits files). |
| `make bench` | Runs the benchmarks, summarised by `benchstat`. |
| `make bench-compare` | Compares the benchmarks of `devel` with the working tree. |
| `make changelog` | Regenerates `CHANGELOG.md` using `git-cliff`. |
| `make changelog-unreleased` | Previews the next release's changelog section. |

### Prerequisites

- Go 1.18+ (CI tests the 1.18 floor plus the two latest releases, `oldstable` and `stable`)
- `make`
- `golangci-lint` v2 (CI pins `v2.15.0`; `make check-tools` checks it)
- `benchstat` (only for the benchmark targets; `make install-tools`)
- `git-cliff` (only for regenerating the changelog)

## Development Conventions

### Coding Style

- Follow standard Go idioms and effective Go practices.
- **Formatting:** Run `make fmt`. The project uses `gofumpt`, and `gci` for
  import ordering (Standard → Default → `github.com/peczenyj/xpool`).
- **Linting:** Enforced via `.golangci.yml` (golangci-lint v2 config). Always run
  `make lint` before submitting changes. The file is the lint profile shared
  with the other `peczenyj` repositories and is not edited here; it is the
  reference for which linters are enabled. A `//nolint` directive must name its
  linter and give a reason.
- **Go version floor:** Do not use language or stdlib features newer than Go
  1.18 — the CI matrix builds against it.

### Testing Practices

- Tests live alongside the source in `*_test.go` files; runnable examples
  (`Example*`) double as documentation and are verified by their `// Output:`.
- Use `testify` for assertions and `testing/quick` for property checks (see
  `monadic/pool_test.go`).
- Coverage is expected to stay at/near 100% (`.codecov.yml` sets a 90% floor).

### Releases & Changelog

- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org);
  `git-cliff` (`cliff.toml`) groups them into `CHANGELOG.md`. Run `make changelog`
  before tagging a release.
- Pushing a `vX.Y.Z` tag cut on `main` triggers `.github/workflows/release.yml`,
  which publishes a source archive with SHA256 checksums and SLSA build provenance.
