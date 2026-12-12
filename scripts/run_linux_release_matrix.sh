#!/usr/bin/env bash
set -euo pipefail

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
source "$repo_root/scripts/require-host-bash.sh"
bash "$repo_root/scripts/require-release-compiler.sh"
cd "$repo_root"
export CMAKE_BUILD_PARALLEL_LEVEL=${CMAKE_BUILD_PARALLEL_LEVEL:-2}
export LUA_ROCKS=${LUA_ROCKS:-luarocks}

mapfile -t targets < cmake/release-targets.txt
((${#targets[@]})) || { printf '%s\n' 'No release targets listed in cmake/release-targets.txt' >&2; exit 1; }

for command in cmake ctest make "$LUA_ROCKS" qemu-aarch64 qemu-arm; do
    command -v "$command" >/dev/null || { printf 'release matrix requires %s\n' "$command" >&2; exit 1; }
done
darwin_build="$repo_root/build/arm64-apple-darwin-release"
./scripts/run_timed.sh arm64-apple-darwin:configure ./scripts/configure_cmake.sh --preset arm64-apple-darwin-release

darwin_cache_value() {
    sed -n "s|^$1:[^=]*=||p" "$darwin_build/CMakeCache.txt"
}
darwin_resolver="$(darwin_cache_value CPKT_LIFECYCLE_SCRIPTS_DIR)/cpkt-toolchains.sh"
darwin_tools=$("$darwin_resolver" discover arm64-apple-darwin)
if ! grep -Fxq 'status=ready' <<<"$darwin_tools"; then
    printf 'Darwin preflight toolchain is unavailable:\n%s\n' "$darwin_tools" >&2
    exit 1
fi
sdk=$(sed -n 's/^sysroot=//p' <<<"$darwin_tools")
configured_sdk=$(darwin_cache_value CMAKE_OSX_SYSROOT)
if [[ ${sdk##*/} != "${configured_sdk##*/}" || ! ${sdk%/*} -ef ${configured_sdk%/*} ]]; then
    printf 'Darwin preflight SDK %s disagrees with configured SDK %s\n' "$sdk" "$configured_sdk" >&2
    exit 1
fi
for mapping in cc:CMAKE_C_COMPILER ld:CMAKE_LINKER otool:CPKT_OTOOL; do
    field=${mapping%%:*}
    cache_key=${mapping#*:}
    configured=$(darwin_cache_value "$cache_key")
    if [[ -z "$configured" ]] || ! grep -Fxq -- "$field=$configured" <<<"$darwin_tools"; then
        printf 'Darwin preflight resolver %s disagrees with configured %s=%s\n' \
            "$darwin_resolver" "$cache_key" "$configured" >&2
        exit 1
    fi
done
# The configure entry point validates this checkout-owned build directory.
printf 'Darwin preflight resolver: %s\n' "$darwin_resolver"
./scripts/run_timed.sh arm64-apple-darwin:smoke "$darwin_resolver" smoke arm64-apple-darwin \
    "$darwin_build" "$(darwin_cache_value CMAKE_OSX_DEPLOYMENT_TARGET)"

native_build=build/x86_64-linux-gnu-release
for target in "${targets[@]}"; do
    preset="$target-release"
    if [[ "$target" != arm64-apple-darwin ]]; then
        ./scripts/run_timed.sh "$target:configure" ./scripts/configure_cmake.sh --preset "$preset"
    fi
    build_dir="build/$preset"
    ./scripts/run_timed.sh "$target:build-and-package" cmake --build "$build_dir" --target pslog_ctest_prerequisites package-archive
    ./scripts/run_timed.sh "$target:test" env PSLOG_VERIFY_DIST_SDK=1 ctest --preset "$preset"
done

./scripts/run_timed.sh release-matrix:source-smoke make package-source-smoke
./scripts/run_timed.sh release-matrix:single-header cmake --build "$native_build" --target package-single-header
./scripts/run_timed.sh release-matrix:lua-artifacts make release-lua-artifacts verify-lua-artifacts
./scripts/run_timed.sh release-matrix:checksums cmake --build "$native_build" --target package-checksums
./scripts/run_timed.sh release-matrix:privacy make verify-release-privacy
