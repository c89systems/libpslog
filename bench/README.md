# Benchmarks

Run from the checkout root. `make benchmarks-c` measures the C logger.
`make benchmarks-gobencher` compares Go, C and embedded Lua. Both use
[the production dataset](bench_production_dataset.c). The build generates
the Go fixture from the C dataset. The runners discard recorded timestamps
and use the real clock during measurement.

## Performance gate

`make perf-gate` prepares the host build and local Lua rock, runs the Go
tests, and compares C and Lua timings with the selected host baseline.
Go-relative timings are informational. The gate uses the configured host
compilers and requires both optional comparison adapters to be off.
To reset those options after an optional benchmark, run

```sh
./scripts/configure_cmake.sh --preset host -- \
  -DPSLOG_BENCHMARK_WITH_LIBLOGGER=OFF -DPSLOG_BENCHMARK_WITH_QUILL=OFF
```

The C gate takes the fastest sample for each required workload. The Lua
gate checks `c_ns/op` for fixed and production JSON logging with both
key/value pairs and tables. Each required row has its own limit. A tolerance
of `0.50` permits up to 50% more time per operation than the baseline.

| Variable | Default | Effect |
| --- | --- | --- |
| `PSLOG_PERF_C_ITERS` | `200000` | Iterations per C workload |
| `PSLOG_PERF_C_SAMPLES` | `5` | C samples per workload |
| `PSLOG_PERF_CPU` | `0` | CPU for C runs when `taskset` is available. Set to an empty string to disable pinning. |
| `PSLOG_PERF_GO_BENCHTIME` | `200ms` | Go benchmark duration, including embedded Lua |
| `PSLOG_PERF_C_TOLERANCE` | `0.50` | C regression tolerance |
| `PSLOG_PERF_LUA_TOLERANCE` | `0.50` | Lua regression tolerance |

## Host baselines

Only host baselines belong in `performance-logs/`. The gate uses temporary
files under `build/` and removes them on exit. Source archives omit the
baselines, so run the gate from a Git checkout.

Each `performance-logs/baselines/<id>/` contains `pure-c-baseline.txt`,
`lua-baseline.txt` and an `identity` file. Each identity alias occupies one
line and uses 32 lowercase hexadecimal digits.

```text
fingerprint-md5 <hash>
nodename-md5 <hash>
```

The gate searches all detailed fingerprints first. If none match, it
tries the node name. Missing, ambiguous or incomplete matches fail.
The node-name hash uses `uname -n` without its trailing newline. The detailed
hash uses MD5 of the following text with LF endings and a final newline.

```text
v1
host=<uname -n>
os=<uname -s>
arch=<uname -m>
cpu=<CPU model>
logical_cpus=<online logical CPU count>
```

[Host detection](host_baseline.sh) reads the CPU model and count from
`/proc/cpuinfo` and `getconf` on Linux, and from `sysctl` on macOS. Kernel
and compiler updates leave the identity unchanged. Node-name aliases also
allow hardware changes under the same name.

Use `make bench-freeze-baseline` to capture a reference after Go tests and
host CTest pass. It refreshes a matching detailed baseline while preserving
its aliases. If only a node-name alias matches, capture creates a separate
detailed baseline. The files record the commit, worktree state, UTC time,
compiler, preset and measurement settings. Normal gate runs leave them unchanged.

## Pure C Benchmarks

Run the whole matrix:

```sh
make benchmarks-c
```

Representative focused run:

```sh
./build/host/pslog_bench 200000 \
  console_prod_with_log_fields \
  console_prod_with_level_fields_build \
  console_prod_with_levelf_kvfmt \
  json_prod_with_log_fields \
  json_prod_with_level_fields_build \
  json_prod_with_levelf_kvfmt
```

Naming:

- `*_api`: fixed synthetic dataset with field constructors on every call
- `*_prepared`: fixed synthetic dataset with reused `pslog_field[]`
- `*_api_view`: the same fixed dataset through view field constructors and the receiver's `info_view` method
- `*_prepared_view`: the same reused fields through `info_view`, with message length prepared before timing
- `*_prod_log_fields`: production dataset with prebuilt `pslog_field[]` passed to `log(...)`
- `*_prod_with_log_fields`: same, but static fields are attached once via `with()`
- `*_prod_log_fields_build`: production dataset where `pslog_field[]` is rebuilt each call and passed to `log(...)`
- `*_prod_with_log_fields_build`: same, with static fields attached once via `with()`
- `*_prod_level_fields_build`: production dataset where `pslog_field[]` is rebuilt each call and dispatched through `trace/debug/info/warn/error`
- `*_prod_with_level_fields_build`: same, with static fields attached once via `with()`
- `*_prod_levelf_kvfmt`: production dataset through `tracef/debugf/infof/warnf/errorf`
- `*_prod_with_levelf_kvfmt`: same, with static fields attached once via `with()`

Interpretation:

- `*_prod_with_*` is the closest production-style shape for long-lived subsystem loggers with static fields attached once.
- Compare each `*_api_view` row with `*_api`, and each `*_prepared_view` row with `*_prepared` on the same host. The matching pairs emit the same bytes and isolate the view API cost at field construction and log dispatch.
- `*_prod_log_fields` and `*_prod_with_log_fields` are the closest logger-core measurements because the `pslog_field[]` data is prebuilt before timing.
- `*_build` names measure the cost of rebuilding `pslog_field[]` on every log call.
- `*_levelf_kvfmt` names measure the convenience `kvfmt` path.

## Go-vs-C Compare

See the [Go harness guide](../gobencher/README.md#benchmark-naming) for
workload names, which measurements include cgo overhead, and the live chart.

## Optional liblogger Compare

`liblogger` is benchmark-only. To enable it:

```sh
./scripts/configure_cmake.sh --preset host -- -DPSLOG_BENCHMARK_WITH_LIBLOGGER=ON
cmake --build --preset host
./build/host/pslog_bench 200000 liblogger_json liblogger_json_prod
```

The host build stages liblogger and its Jansson dependency. The
[adapter](bench_liblogger.c) passes all fields on each event and converts
booleans to the strings `"true"` and `"false"`. The comparison uses plain
JSON. With the adapter enabled, `gobencher` includes `jsonLiblogger`.

## Optional Quill Compare

`Quill` is benchmark-only. To enable it:

```sh
./scripts/configure_cmake.sh --preset host -- -DPSLOG_BENCHMARK_WITH_QUILL=ON
cmake --build --preset host
```

The [Quill adapter](bench_quill.cpp) sends static fields on every event
and reconstructs typed JSON values from the formatted named arguments.
The timed workload includes that conversion. Enabling the adapter adds
`jsonQuill` to `gobencher`. To include it in the live chart, run
`make elevatorpitch ELEVATORPITCH_ARGS='-include-quill'`.
