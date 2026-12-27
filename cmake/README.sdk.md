# libpslog C SDK

Use a compiler and runtime matching the target in the archive name. The SDK
includes the [public C89 API](../include/pslog.h), [example](../examples/example.c),
[MIT license](../LICENSE), static library and shared library. Keep the directory
layout intact when relocating the SDK.

## CMake

Pass the extracted SDK root to CMake with `-DCMAKE_PREFIX_PATH=/path/to/sdk`.
For an existing executable target named `app`, use

```cmake
find_package(pslog 0.1.0 CONFIG REQUIRED)
target_link_libraries(app PRIVATE pslog::pslog)
```

`pslog::pslog` selects `pslog::pslog_shared`. Use `pslog::pslog_static` for the
static archive with its thread dependency.

## pkg-config

Add the SDK's `lib/pkgconfig` directory to `PKG_CONFIG_PATH`. Query the
compiler and linker flags with `pkg-config --cflags --libs 'pslog >= 0.1.0'`.
For a shared build, make the SDK's `lib` directory available to the target
runtime loader.

## Versions

Request the oldest SDK your application needs. Released SDKs accept CMake
minimum versions from `0.1.0` through the installed version, across minor and
major releases. The pkg-config expression above sets the same minimum without
an upper bound. For a local `0.0.0` development build use
`find_package(pslog CONFIG REQUIRED)` or `pkg-config --cflags --libs pslog`.

Including `pslog.h` provides `PSLOG_VERSION_MAJOR`, `PSLOG_VERSION_MINOR`,
`PSLOG_VERSION_PATCH` and `PSLOG_VERSION_STRING`. The shared library ABI
version is independently set to 0.
