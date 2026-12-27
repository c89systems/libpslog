# gobencher

`gobencher` is the Go-side comparison harness for upstream Go `pslog` versus
`libpslog`.

It exists for three jobs:

- compare the Go and C implementations on the same datasets
- compare the embedded Lua binding against the C implementation on the same
  datasets
- render the live elevator pitch chart that puts the Go, C, and embedded-Lua
  variants side by side where that comparison is meaningful

## What the comparison measures

The Go runner prepares `Entry.Keyvals` outside the timed loop. The primary
`*C` comparison uses prebuilt native `pslog_field` arrays and crosses the cgo
boundary once per benchmark case. Use the per-call variants below to measure
the cost of crossing that boundary on every event.

## Prerequisite

Use Go 1.25 or newer with cgo and a host LuaRocks installation. Run these
Make targets from the repository root to prepare the native libraries, local
rock and generated inputs.

```sh
make gobencher-tests
# or: make benchmarks-gobencher
```

The C comparisons link `build/host/libpslog.a` and use the checkout's
public headers with the host build's generated version header. The embedded
Lua comparison uses the installed C SDK in `build/lua-sdk`, the pinned Lua
runtime in `build/lua-host` and the local rock in `build/luarocks`.

## Useful Commands

```sh
make gobencher-tests
make benchmarks-gobencher
make elevatorpitch
make elevatorpitch ELEVATORPITCH_ARGS='-duration=3s -interval=100ms -limit=512'
make elevatorpitch ELEVATORPITCH_ARGS='-include-quill'
```

Run `make perf-gate` to check C and Lua against the registered
[host baseline](../bench/README.md#host-baselines). Go-relative timings
are informational.

The Make targets use `scripts/local-go.sh` to select the host compilers and
runtime. The wrapper reuses `build/go-cache` and `build/go-tmp` by default,
honoring `GOCACHE` and `GOTMPDIR` overrides. It adds a digest of native
libraries, headers and binding sources to the effective `CGO_CFLAGS`.
`make gobencher-tests` passes `-count=1` so tests run again even when Go can
reuse compiled objects.

The committed source of truth for the production benchmark dataset lives in
`../bench/bench_production_dataset.c`. The Go-side
`benchmark/production_data_generated.go` file is generated from that C fixture
for benchmark-oriented builds so the Go and C runners still use the same input
without carrying two committed copies in the repository.

The benchmark parsers strip source `ts` fields from that dataset. Both the Go
and C benchmark logger constructors then regenerate timestamps from the real
clock using the logger defaults, matching upstream `pslog` benchmark and
elevatorpitch behavior.

## Benchmark Naming

- `*Go`: native Go `pslog`.
- `*C`: primary apples-to-apples compare path using one cgo call per benchmark case and prebuilt native `pslog_field` data.
- `*Ckvfmt`: one cgo call per benchmark case using the real C `logf` public API through generated benchmark-only cgo wrappers. On production data, static fields still go through `with()` once and only the dynamic fields use `kvfmt`.
- `*Cffi`: Go calling into `libpslog` once per log call, so cgo boundary cost is included.
- `*Cprepared`: Go calling prepared native C field data once per log call.
- `*Craw`: one cgo call per benchmark case, with the hot loop and dynamic field rebuilding done inside C.
- `jsonLua`: embedded Lua 5.5 loading the locally installed `pslog` rock from
  `build/luarocks`, using the JSON logger with a callback sink inside the Lua
  VM.
- `jsonLiblogger`: optional JSON-only compare against `briandowns/liblogger`, available automatically when the benchmark helper library was built with `-DPSLOG_BENCHMARK_WITH_LIBLOGGER=ON`.
- `jsonQuill`: optional JSON-only compare against Quill, available automatically when the benchmark helper library was built with `-DPSLOG_BENCHMARK_WITH_QUILL=ON`.

## How To Read The Results

Use `*C` for prebuilt fields and `*Ckvfmt` for the formatted API. Compare
`*Cprepared` with `*C` to see the effect of a cgo call per event. Compare
`*Craw` with `*C` to measure the cost of constructing dynamic fields in C.
The `jsonLua` results include the embedded VM and callback sink.

The optional [liblogger](../bench/README.md#optional-liblogger-compare)
and [Quill](../bench/README.md#optional-quill-compare) comparisons include
the adapters' field conversions. Both send static fields on each event.

## Elevator Pitch

`make elevatorpitch` from the repository root renders the live comparison chart
after preparing the local C library, generated benchmark fixtures, and Lua rock.
The default bar set compares:

- `jsonGo` / `jsonC`
- `jsonLua`
- `coljsonGo` / `coljsonC`
- `consoleGo` / `consoleC`
- `colconGo` / `colconC`

If the optional `Quill` helper was built, `jsonQuill` is available only when `-include-quill` is passed.

`jsonLua` is the only Lua lane in the live chart. The embedded comparison is
intentionally limited to the shipped JSON logger path.
