# examples

`examples/example.c` is the main usage walkthrough for `libpslog`.

It is intentionally direct: each section creates and uses the public API without wrapping logger creation behind helper functions.

Run each block from the checkout root in Bash 4.4 or newer. To verify both
variants automatically, run `make build-host` and then
`ctest --preset host -R '^example_integration_test$' --no-tests=error`.
Cross builds use the target test preset. The Linux-hosted Darwin check
compiles and links both variants with the configured macOS SDK and deployment
target without running them.

Build it in normal library mode:

```sh
./scripts/configure_cmake.sh --preset host
cmake --build --preset host
mapfile -t link_options < build/host/pslog-local-link-options
"$(sed -n 's/^CMAKE_C_COMPILER:[^=]*=//p' build/host/CMakeCache.txt)" -Ibuild/host/generated/include -Iinclude \
  -o build/host/example examples/example.c build/host/libpslog.a -pthread \
  "${link_options[@]}"
./build/host/example
```

The compiler path above comes from the configured host CMake cache. Use that
compiler for source-tree examples so the example matches the configured host
build. For extracted cross-target SDKs, use the compiler selected for that SDK
target. See the [SDK guide](../cmake/README.sdk.md) for installed consumers.

Build it in single-header mode:

```sh
./scripts/configure_cmake.sh --preset host
cmake --build build/host --target single-header
mapfile -t link_options < build/host/pslog-local-link-options
"$(sed -n 's/^CMAKE_C_COMPILER:[^=]*=//p' build/host/CMakeCache.txt)" -DPSLOG_EXAMPLE_SINGLE_HEADER=1 \
  -Ibuild/host/generated/include -o build/host/example-single examples/example.c -pthread \
  "${link_options[@]}"
./build/host/example-single
```

It demonstrates:

- console and JSON loggers
- `log()` and level-specific methods
- `with()`
- `withf()`
- `with_level()` and `with_level_field()`
- typed fields
- `infof` / `kvfmt`
- `pslog_new_from_env()`
- palette iteration
- adaptive color by default: ANSI is emitted only when stdout is a tty unless forced
