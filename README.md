# libpslog

`libpslog` is a high-performance, zero-dependency structured logger for C.

![libpslog_demo](demo.gif)

`libpslog` is the C port of the Go [pkt.systems/pslog](https://github.com/sa6mwa/pslog) logger and aims to preserve the same overall product shape: console and JSON output, strong structured logging support, careful control over allocations, aggressive benchmarking, and output semantics that are close to the Go implementation. The Go variant is already one of the fastest loggers in that ecosystem; `libpslog` brings the same performance-first design to C while exposing a C-shaped API.

![libpslog elevator pitch](elevatorpitch.gif)

## What It Provides

- Console and JSON loggers from the same API surface.
- Colorized and non-colorized output selected from config, with adaptive tty-aware color by default.
- Structured fields through typed `pslog_field[]` arrays.
- Structured `kvfmt` logging through `tracef/debugf/infof/warnf/errorf`, where `infof` means `message + kvfmt`, not `printf`-formatting the message itself.
- Derived loggers through `with()`, `withf()`, `with_level()`, and `with_level_field()`.
- Environment-driven construction through `pslog_new_from_env()`.
- Explicit trusted-string fast paths for JSON emission.
- Thread-safe shared logging through the same logger tree.
- Zero-allocation hot-path emission for normal log lines, with chunked output for oversized lines instead of truncation.
- Unit tests, fuzzing, pure C benchmarks, and Go-vs-C comparison benchmarks.
- Optional Lua binding release artifacts shipped as `lua-pslog`.

## Release Targets

The release matrix follows [the target inventory](cmake/release-targets.txt). It ships one SDK for each of these targets.

- `x86_64-linux-gnu`
- `x86_64-linux-musl`
- `aarch64-linux-gnu`
- `aarch64-linux-musl`
- `armhf-linux-gnu`
- `armhf-linux-musl`
- `arm64-apple-darwin`

Each target has a CMake preset and ships one C SDK archive with its public
headers, static and shared libraries, and consumer metadata.

For Linux ARM targets, the test presets run under qemu. These are mandatory
release routes: `make release-matrix` and `make release` fail if `qemu-aarch64`
or `qemu-arm` is unavailable. The matrix requires local osxcross for the Darwin
SDK and verifies its Mach-O artifacts and downstream links on the Linux host.

## API Overview

Public symbols use the `pslog_` prefix. Preferred usage is through instance methods on `pslog_logger`.

The snippets below show function bodies or fragments. Include `pslog.h`
before defining the functions. Check constructor and derivation results
for `NULL` before using them.

### Core structured logging

```c
pslog_config config;
pslog_logger *log;
pslog_field fields[2];

pslog_default_config(&config);
config.mode = PSLOG_MODE_JSON;
config.color = PSLOG_COLOR_NEVER;
config.output = pslog_output_from_fp(stdout, 0);

log = pslog_new(&config);

fields[0] = pslog_str("service", "api");
fields[1] = pslog_i64("attempt", 3L);
log->info(log, "request handled", fields, 2u);

log->destroy(log);
```

For strings with a known byte length, use views for the message, field keys,
and string values. The input does not need a trailing NUL byte. There are view
constructors for every field type. For logging, each level has a receiver
method (`log->info_view(...)`) and a free function (`pslog_info_view(...)`);
generic calls use `log->log_view(...)` or `pslog_fields_view(...)`. The
`*f_view` forms accept a message view plus C-string `kvfmt` arguments. Views
are borrowed until the logging call returns; `with()` copies attached fields
into the child logger.

```c
static const char message[] = {'r', 'e', 'a', 'd', 'y'};
static const char key[] = {'i', 'd'};
static const char value[] = {'a', '\0', 'b'};
static const pslog_string_view msg = {message, sizeof(message)};
static const pslog_string_view name = {key, sizeof(key)};
static const pslog_string_view data = {value, sizeof(value)};
pslog_field field = pslog_str_view(name, data);

log->info_view(log, msg, &field, 1u);
/* Equivalent free-function call */
pslog_info_view(log, msg, &field, 1u);
```

Embedded NUL bytes are escaped as `\u0000` in JSON and `\x00` in console
output. Existing C-string calls remain available. `kvfmt` and its `%s`
arguments continue to use NUL-terminated C strings.

Derived logger path:

```c
pslog_config config;
pslog_field base[1];
pslog_logger *log;
pslog_logger *child;
pslog_logger *next;

pslog_default_config(&config);
config.output = pslog_output_from_fp(stdout, 0);
log = pslog_new(&config);

base[0] = pslog_str("subsystem", "worker");
child = log->with(log, base, 1u);
log->destroy(log);
next = child->with_level_field(child);
child->destroy(child);
child = next;
child->warn(child, "retrying", NULL, 0u);
child->destroy(child);
```

Derived logger from `kvfmt`:

```c
child = log->withf(log, "service=%s subsystem=%s", "api", "worker");
child->info(child, "request handled", NULL, 0u);
child->destroy(child);
```

`kvfmt` path:

```c
log->infof(log, "request handled", "user=%s code=%d ok=%b ms=%f",
           "alice", 200, 1, 12.34);
```

Direct built-in palette selection:

```c
pslog_default_config(&config);
config.mode = PSLOG_MODE_CONSOLE;
config.color = PSLOG_COLOR_ALWAYS;
config.palette = &pslog_builtin_palette_nord;
```

Additional typed fields include:

- `pslog_bool`
- `pslog_bytes_field`
- `pslog_duration_field`
- `pslog_f64`
- `pslog_i64`
- `pslog_null`
- `pslog_ptr`
- `pslog_time_field`
- `pslog_trusted_str`
- `pslog_u64`

Relevant behavioral notes:

- `PSLOG_LEVEL_NOLEVEL` emits `---` in console mode and `"nolevel"` in JSON mode.
- `log->fatal(...)` and `log->fatalf(...)` log and then exit with failure status.
- `log->panic(...)` and `log->panicf(...)` log and then abort.
- The free-function `pslog_fatal(...)` / `pslog_fatalf(...)` wrappers also terminate.
- The free-function `pslog_panic(...)` / `pslog_panicf(...)` wrappers also abort.
- `with()` returns a derived logger and does not mutate the receiver.
- `close()` closes only owned outputs.
- `pslog_new_from_env()` overlays `LOG_*` settings on top of a seed config.

The public header in [include/pslog.h](include/pslog.h) contains the full API contract and doc comments.

## Examples

The main example is [examples/example.c](examples/example.c). It demonstrates:

- console and JSON loggers
- `log()` and level-specific methods
- `with()`, `with_level()`, and `with_level_field()`
- `withf()` for static `kvfmt`-derived fields
- typed fields
- `infof`/`kvfmt`
- `pslog_new_from_env()`
- palette iteration
- adaptive color behavior

Run both the library and single-header examples from the checkout root with
the configured host toolchain.

```sh
make build-host
ctest --preset host -R '^example_integration_test$' --no-tests=error
```

See the [example build instructions](examples/README.md) to compile and run
either variant yourself.

For an extracted binary SDK, point pkg-config at that SDK and use the compiler
selected for that target. For a released SDK, compile the bundled example with

```sh
sdk="/path/to/libpslog-<version>-<target>"
: "${CC:?Set CC to the matching compiler path}"
export PKG_CONFIG_PATH="$sdk/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
"$CC" $(pkg-config --cflags 'pslog >= 0.1.0') -o example \
  "$sdk/share/doc/libpslog/example.c" $(pkg-config --libs 'pslog >= 0.1.0')
```

For an existing CMake target named `example`, use

```cmake
set(CMAKE_PREFIX_PATH "/path/to/libpslog-<version>-<target>")
find_package(pslog 0.1.0 CONFIG REQUIRED)
target_link_libraries(example PRIVATE pslog::pslog)
```

The default CMake target links the shared library. Use `pslog::pslog_static`
when a static link is preferred.

For versioned CMake discovery, request the oldest SDK your source needs.
Released SDKs support requests from `0.1.0` through their own version, across
major and minor releases. There is no major-version cap. The shared library
uses ABI version 0. For a development SDK at `0.0.0`, use an unversioned
lookup or build a candidate with an explicit version before testing the floor.
The [SDK guide](cmake/README.sdk.md) ships as `share/doc/libpslog/README.md`.

After a normal build, `cmake --install build/host --prefix /path/to/sdk`
installs the public libraries, headers, CMake/pkg-config metadata and notices.
Target archives stage through those same install rules.

For the generated header alone, run `make build-host` followed by
`cmake --build build/host --target single-header`.

Define `PSLOG_IMPLEMENTATION` before including the header in exactly one C
translation unit. Include it normally in other translation units.

The release single-header artifact is written to `dist/pslog-<version>.h.gz`.
The uncompressed generated header remains in the build tree at
`build/host/generated/include/pslog_single_header.h` for local compile smoke
tests. The generated header contains the public API, the `PSLOG_IMPLEMENTATION`
section, the embedded license text, and the single-header usage notes at the top
of the file.

## Lua Binding

`libpslog` ships an optional Lua binding as the `lua-pslog` rock package. The
Lua module itself is required as `pslog`:

```lua
local pslog = require("pslog")

local log = pslog.new_json("/tmp/app.log", {
  no_color = true,
  disable_timestamp = true,
}):with("service", "checkout")

log:info("ready", "port", 8080, "ok", true)
```

The Lua binding keeps the same logger product shape as C and Go, but the API is
written for Lua instead of mirroring the C surface literally:

- ordinary Lua scalars are inferred automatically
- structured logging through key/value pairs is the primary call shape
- a single-table field form exists as convenience
- explicit wrappers exist for semantic types Lua does not natively represent
  such as bytes, time, duration, errno, trusted strings, and `u64`
- constructors support stdout/stderr, file handles, file paths, and callback
  sinks

Examples:

```lua
log:info("typed fields",
  "payload", pslog.bytes(string.char(0, 1, 2, 255)),
  "started_at", pslog.time { sec = 1711737600, nsec = 0, offset = 0 },
  "elapsed", pslog.duration_ms(125),
  "errno", pslog.errno(2)
)
```

Local Lua development helpers:

```sh
make lua-rock
make lua-test
```

`make lua-rock` first installs the selected-compiler public C SDK into the
repo-local `build/lua-sdk/` prefix. The Lua module, C interop checks, and Go
Lua benchmark bridge all consume that installed SDK rather than source-tree
headers or libraries. Lua 5.5.1 is built from a checksum-pinned source archive
with the selected compiler; its headers and static library are staged in
`build/lua-host/`, and `build/lua-runtime/pslog_lua` loads local modules with
the selected runtime. LuaRocks remains a host tool.

Run the Lua examples from the repository root:

```sh
make lua-rock
eval "$(make lua-env)"
build/lua-runtime/pslog_lua lua/examples/example.lua
build/lua-runtime/pslog_lua lua/examples/basic.lua
build/lua-runtime/pslog_lua lua/examples/from_env.lua
build/lua-runtime/pslog_lua lua/examples/callback.lua
```

Example entry points live under [`lua/examples/`](lua/examples/):

- [`lua/examples/example.lua`](lua/examples/example.lua)
- [`lua/examples/basic.lua`](lua/examples/basic.lua)
- [`lua/examples/callback.lua`](lua/examples/callback.lua)
- [`lua/examples/from_env.lua`](lua/examples/from_env.lua)

The full Lua API reference lives in [`lua/README.md`](lua/README.md).

`make release` also emits:

- `dist/lua-pslog-<version>.tar.gz`
- `dist/lua-pslog-<version>-1.rockspec`
- `dist/lua-pslog-<version>-1.src.rock`

Release packaging uses GNU tar and GNU gzip. Lua source-rock packaging also requires
the host `zip` and LuaRocks tools. Tar entries have sorted names, epoch timestamps,
numeric root ownership and normalized permissions that preserve executable bits.
Gzip omits input names and timestamps. Source rocks use fixed ZIP timestamps and
permissions without host ownership or extra timestamp fields. Unchanged payloads
produce identical bytes across input mtimes, umask and timezone changes.

## Build And Test

The core and single-header suites use default worker-thread stacks, including
musl's smaller worker stack. Large capture fixtures use test-owned heap storage.
Native Linux glibc Debug tests set a 128 KiB worker default in the test
applications, including with the developer compiler override. CTest requests
that glibc disable its stack cache on versions supporting that tunable. The regression checks nested
and re-executed workers, explicitly sized stacks, and guard-page faults.

Run Make from the checkout root with Bash 4.4 or newer on `PATH`, CMake
3.21 or newer, and Ninja. Use `make help` for the target list. Run one
operation at a time. Build jobs default to two.

| Command | Scope |
| --- | --- |
| `make test` | Build and test the native Debug preset. |
| `make test-host` | Build and test the optimized host preset. |
| `make lua-test` | Install the local rock and test native interop and the installed Lua facade. |
| `make cross-test` | Build and test the four ARM Linux presets under QEMU. |
| `make test-all` | Run Debug, Valgrind, fuzz smoke, ARM Linux tests and the performance gate. Run `make lua-test` separately for the Lua CTest suite. |
| `make coverage` | Build coverage prerequisites, run CTest and generate the report. |
| `make format-check` | Check formatting without editing files. |
| `make clangd` | Check editor discovery against the Debug compilation database. |

The **Native macOS** GitHub Actions workflow runs on every branch push.
Tag pushes skip this workflow. It builds the host preset on Apple Silicon
and runs `ctest --preset native-release` on macOS 15.
The Linux release matrix cross-links Darwin consumers without
executing them.

Standard debug build:

```sh
./scripts/configure_cmake.sh --preset debug
cmake --build --preset debug
ctest --preset debug
```

Native Valgrind check:

```sh
make valgrind
```

Fuzzing:

```sh
make fuzz
```

## Release Matrix

Run the release workflows from a clean, committed Linux checkout. Source
archives use Git `HEAD` and reject uncommitted changes. The Lua source
package also reads its manifest and files from `HEAD`.

| Command | Scope |
| --- | --- |
| `make build-release` | Build every release preset in the inventory. |
| `make release-matrix` | Incrementally build, package and verify all SDKs, source distributions, the single header and Lua artifacts. Generate checksums and verify privacy. |
| `make prerelease` | Run formatting checks, Debug tests, Valgrind, fuzz smoke, Lua tests, the performance gate and the release matrix. |
| `make prerelease-hardening` | Run prerelease followed by the long AFL++ fuzz tier. |
| `make release` | Verify final release identity, clean generated state and run the same pipeline as prerelease. |

Run coverage separately with `make coverage`. The performance gate needs a
registered [host baseline](performance-logs/README.md). Release workflows
reject the developer compiler override.

Before cleanup, `make release` requires a clean worktree on the resolved
default branch, a verified commit signature, exactly one lightweight
`vX.Y.Z` tag at or above `v0.1.0` on `HEAD`, and no candidate override.
Run `make lifecycle-version-contract` to check final release identity and
Make/CMake version agreement without cleaning, tagging or building.

To rehearse a specific version, use three numeric components without leading
zeros, prerelease suffixes or build metadata. Keep the same override across
all steps of that rehearsal.

```sh
PSLOG_VERSION_OVERRIDE=1.2.3 make print-release-version
PSLOG_VERSION_OVERRIDE=1.2.3 make prerelease
```

Version `0.0.0` is reserved for development builds and rehearsals.
Other versions below `0.1.0` are rejected. An untagged checkout defaults to
`0.0.0` unless `PSLOG_VERSION_OVERRIDE` selects a candidate.

Make applies that selection to every configure, including when a previous raw
CMake invocation cached a different override.
Direct CMake configuration uses the environment to initialize the cache.
An explicit `-DPSLOG_VERSION_OVERRIDE=X.Y.Z` takes precedence. Pass
`-DPSLOG_VERSION_OVERRIDE=` to clear it. Regeneration retains the cached selection.
Source snapshots without Git or release metadata accept the same validated
override and otherwise default to `0.0.0`. A release archive requires both
`VERSION` and `RELEASE_MANIFEST`. Its version takes precedence over overrides.
Use `make clean-dist` to clear stale release files before a rehearsal that
changes versions. Release preparation reuses the configured tool caches.

The release matrix owns cross-target testing. Its presets select runtime,
package, symbol and example checks as supported by each target.

`make release` writes a tab-separated phase timing report to
`build/release-timings.tsv`; it records the clean and local pipeline and the
matrix's configure, build, archive, runtime, source, Lua and final-byte phases.

Inspect the latest completed report with:

```sh
column -t -s $'\t' build/release-timings.tsv
```

The matrix runs Darwin first. Its CMake packaging target rediscovers the
configured compiler, linker and SDK and runs the compile/link smoke check
before invalidating checksums or staging files. Direct Darwin archive builds
run the same check. A nonempty CMake cache entry for `CPKT_OSXCROSS_HOST`
takes precedence over the environment. Use `-UCPKT_OSXCROSS_HOST` to clear it.

The matrix builds each SDK with its target release preset and tests the
extracted archive. The native glibc SDK uses the `x86_64-linux-gnu-release`
preset. Keep developer flags in the separate `host` preset. Linux tests
run natively or under QEMU. Darwin verification inspects arm64 Mach-O and links
installed consumers through the selected osxcross tools.

The matrix also reconstructs the C source archive, compresses the generated
single header, and builds and installs the Lua source rock against the extracted
native SDK. It verifies the complete checksum inventory and scans the final bytes
for private paths and non-relocatable runtime metadata. `make package` builds
the host SDK, source archive, single header and Lua artifacts in the same
`dist/` directory. Run the matrix again after host packaging to restore the
release SDKs. Rebuilding artifacts in `dist/` invalidates that version's
checksum manifest before publication. Once all producers have finished, run
`make package-checksums` as a separate step. This requires all seven SDKs and five other artifacts for exactly one version.
Extra files fail the inventory check. The matrix performs this step automatically.
Use `make verify-release-privacy` to recheck the existing manifest and files
with the release build directories available.
`make package-verify` checks the host SDK in build scratch
and reconstructs the source archive.

Toolchain expectations:

- The outer `scripts/configure_cmake.sh` entrypoint prepares the checksum-pinned Bootlin stable-2026.08-1 collection through `scripts/cpkt-toolchains.sh`. CMake toolchain files and compiler probes only discover prepared tools; raw CMake invocation requires prior preparation. The CMake cache variable `CPKT_LIFECYCLE_SCRIPTS_DIR` selects the resolver for toolchain discovery, compiler probes and SDK consumer checks. It defaults to the vendored `scripts/` directory. The outer configure script always prepares tools through the vendored resolver. The published Bootlin compilers require an x86-64 Linux host. `PSLOG_ALLOW_HOST_COMPILER=1` remains an explicit developer-only escape hatch for host-target presets; it leaves compiler selection to CMake and disables the private Bootlin runtime. Final `make release` forbids this override. Explicit cross/release target presets retain their selected toolchains. On macOS, local development uses Apple tools while the Darwin release preset uses its configured osxcross collection.
- The override applies to its complete host workflow, including CTest, package-consumer verification, Go and Lua consumers, and coverage. Invoke it for each command, for example `PSLOG_ALLOW_HOST_COMPILER=1 make test` or `PSLOG_ALLOW_HOST_COMPILER=1 make coverage`. Coverage resolves `gcov` from the selected host compiler.
- Unless `PSLOG_ALLOW_HOST_COMPILER=1` is active, every non-shipped native Linux executable pins the selected Bootlin ELF interpreter and a private DT_RPATH at link time, so CTest, Valgrind, examples, benchmarks, fuzzing, and generated local consumers run directly with the selected runtime. Native memory checking still uses host Valgrind against a focused Bootlin-built facade test; native x86_64 fuzzing uses the cached AFL++ GCC-plugin wrapper from `scripts/cpkt-aflpp.sh`, which delegates to the same Bootlin collection. Cross-target tests continue to use QEMU with their matching sysroot.
- `clang-format` and `clangd` are host development tools only. Run `make build` to prepare native dependencies, generated headers and `build/debug/compile_commands.json`. `.clangd` discovers that database and retains each owning target's language, defines and includes. `make clangd` checks a public consumer, public header and implementation through ordinary discovery, without database/driver overrides. Its check mode limits optional refactoring actions to macro expansion so missing editor-index definitions do not mask parser results. Public declarations use Doxygen comments for hover documentation. clangd is not a compiler, ABI verifier or release dependency. `make format-check` validates all owned C/C++ sources, including the Lua binding, without editing them.
- Release privacy verification inspects every ELF payload by magic, including extensionless files and nested archives. It rejects private interpreters, bundled libc loaders, absolute dependency paths, and every non-relative runtime search-path entry; missing inspection tools fail the gate. Local runtime flags never enter installed SDK metadata.
- The shared toolchain cache is `${CPKT_TOOLCHAIN_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/cpkt/toolchains}`. Its Bootlin and AFL++ provisioners serialize each collection with a bounded `CPKT_TOOLCHAIN_LOCK_TIMEOUT` (600 seconds by default). External dependency archives use `${CPKT_DEPENDENCY_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/cpkt/deps}`. Both survive `make clean`; disposable extracted dependency source state is kept under the active CMake build tree. The lifecycle helpers in `scripts/` are vendored from `pkt-systems-cmake-lifecycle`; keep the toolchain, AFL++, AFL runtime, archive cache and Bash prerequisite helpers together when updating. Discovery and environment queries never provision tools; the outer configure entrypoint prepares them explicitly. Host Bash 4.4 or newer is required. Existing build caches are reconfigured when the selected compiler changes.
- Cross test execution requires `qemu-aarch64` and `qemu-arm`; each uses the matching Bootlin sysroot.
- `arm64-apple-darwin` expects osxcross under `OSXCROSS_ROOT` or `$HOME/.local/cross/osxcross`. It selects the newest complete Darwin 25.x prefix (including minor versions such as `25.4`); set `CPKT_OSXCROSS_HOST` to pin an exact installed prefix.
- Darwin readiness requires a local macOS SDK and the pinned Linux-host MIG helper. Set `OSXCROSS_SDKROOT` to an absolute, versioned SDK path to override the compiler wrapper's default. An invalid override stops discovery. The release matrix compiles, links, and inspects an arm64 Mach-O executable before packaging any SDK. `scripts/cpkt-toolchains.sh ensure arm64-apple-darwin` prepares MIG with Bootlin. Cold preparation requires host `bison` and `flex`. The Darwin preset defaults to macOS 15.0. Set the CMake cache variable `PSLOG_MACOS_DEPLOYMENT_TARGET` to change it. The preflight, examples and SDK consumers use the selected sysroot and deployment target.
- Run one lifecycle operation per checkout. CMake builds default to two jobs in the Make entrypoints. Set `CMAKE_BUILD_PARALLEL_LEVEL` for the workstation. Cancel the whole job through its terminal or runner.

Single-target examples:

```sh
./scripts/configure_cmake.sh --preset aarch64-linux-gnu-release
cmake --build --preset aarch64-linux-gnu-release
ctest --preset aarch64-linux-gnu-release

cmake --build build/aarch64-linux-gnu-release --target package-archive
```

Each target archive in `dist/` now contains the public headers, the shared
library, and the static library for that target variant.

After the full matrix runs, `dist/` also contains `libpslog-<version>-CHECKSUMS`
with `sha256sum` output for every shipped release file except the checksum file
itself. The listed filenames are bare archive names, not `dist/...` paths.

## Benchmarks

There are two benchmark layers:

- pure C benchmarks in [bench](bench)
- Go-vs-C comparison harness in [gobencher](gobencher)

Useful commands:

```sh
make benchmarks-c
make perf-gate
make bench-freeze-baseline
```

`make perf-gate` compares the fastest result from five pinned C samples for
each metric with this host's baseline. Set `PSLOG_PERF_C_SAMPLES` to change the
sample count when measuring on a controlled machine.

The benchmark suite covers:

- fixed synthetic workloads
- production-shaped workloads
- prebuilt field-array paths
- per-call field rebuild paths
- `with()`-based production shapes
- `kvfmt` convenience paths
- optional benchmark-only `liblogger` comparison on JSON
- optional benchmark-only `Quill` comparison on JSON

The external comparisons are intentionally scoped:

- `liblogger` is kept only as a simple JSON baseline. It emits JSON, but it is still not a full peer for modern container-style structured JSONL workloads: no `with()`-style persistent fields, no native boolean field type, and a narrower JSON surface than `libpslog`. It is also far slower on the production-shaped benchmark, so this is not just a feature gap.
- `Quill` is kept only as an opt-in negative comparison. Its `JsonSink` is not first-class structured JSON for modern container-style JSONL logging: it does not preserve typed structured fields, it stringifies named arguments internally, and it lacks persistent structured-field attachment. It is also far slower on the production-shaped benchmark once forced into this workload class. If you are evaluating JSON loggers for Kubernetes, serverless, or other container-first workloads, do not treat Quill's `JsonSink` as the same kind of JSON logging product as `libpslog`.

See [bench/README.md](bench/README.md) and [gobencher/README.md](gobencher/README.md) for naming and interpretation details.

## Environment Configuration

`pslog_new_from_env()` reads settings like:

- `LOG_MODE`
- `LOG_LEVEL`
- `LOG_DISABLE_TIMESTAMP`
- `LOG_VERBOSE_FIELDS`
- `LOG_NO_COLOR`
- `LOG_FORCE_COLOR`
- `LOG_PALETTE`
- `LOG_OUTPUT`
- `LOG_OUTPUT_FILE_MODE`
- `LOG_TIME_FORMAT`
- `LOG_UTC`

Example:

```c
pslog_config seed;
pslog_logger *log;

pslog_default_config(&seed);
seed.output = pslog_output_from_fp(stdout, 0);

log = pslog_new_from_env("LOG_", &seed);
log->infof(log, "hello", "key=%s", "value");
log->destroy(log);
```

## Operational Notes

- Shared logging through the same logger tree is thread-safe.
- `infof/debugf/...` do structured `kvfmt`; they are not `printf` message formatters.
- With the default 1 KiB chunk size, the C emitter makes no heap allocations, even for a new format or a line spanning multiple chunks. Formats that do not fit the cache are parsed per call.
- A root and all its live descendants share **16 KiB of heap space** for C core allocations. Shared state, including all caches, takes at most **12 KiB** of that total. The rest covers logger handles, the time format, native output adapters, encoded static fields and any larger line buffers. Allocator overhead, caller-owned sinks and language runtime allocations are separate. The [Lua binding](lua/README.md) retains no per-logger field array and uses temporary Lua storage for calls with more than 16 fields.
- Check every constructor and derivation for `NULL`. Destroying a logger frees its share of the budget. A large configured chunk that cannot fit falls back to the default chunk size.
- Long lines are streamed in chunks instead of truncated.
- Trusted strings are explicit. Untrusted strings are escaped normally.
- Each SDK includes public headers and both static and shared libraries (`.so` on Linux, `.dylib` on macOS).
