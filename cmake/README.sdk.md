# libpslog C SDK

The SDK provides static and shared C89 libraries for the target in the archive
name. See the [public API](../../../include/pslog.h) and the [C example](example.c).

Add the extracted SDK to `CMAKE_PREFIX_PATH` and use the shared library with
`find_package(pslog CONFIG REQUIRED)` and `target_link_libraries(app PRIVATE
pslog::pslog)`. Use `pslog::pslog_static` for static linking.

CMake version requests must use a baseline in the same minor release line.
The shared library uses ABI version 1. Rebuild consumers linked against ABI 0.

For pkg-config, add the SDK's `lib/pkgconfig` directory to `PKG_CONFIG_PATH` and
use `pkg-config --cflags --libs pslog`. The [MIT license](LICENSE) is included.
