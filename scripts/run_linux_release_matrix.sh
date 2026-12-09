#!/usr/bin/env bash
set -euo pipefail

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
source "$repo_root/scripts/require-host-bash.sh"
bash "$repo_root/scripts/require-release-compiler.sh"
cd "$repo_root"
export CMAKE_BUILD_PARALLEL_LEVEL=${CMAKE_BUILD_PARALLEL_LEVEL:-2}
export LUA_ROCKS=${LUA_ROCKS:-luarocks}

for command in cmake ctest make "$LUA_ROCKS" qemu-aarch64 qemu-arm; do
    command -v "$command" >/dev/null || { printf 'release matrix requires %s\n' "$command" >&2; exit 1; }
done
./scripts/run_timed.sh arm64-apple-darwin:configure ./scripts/configure_cmake.sh --preset arm64-apple-darwin-release
# The configure entry point validates this checkout-owned build directory.
./scripts/run_timed.sh arm64-apple-darwin:smoke ./scripts/cpkt-toolchains.sh smoke arm64-apple-darwin \
    "$repo_root/build/arm64-apple-darwin-release"

native_build=build/x86_64-linux-gnu-release
while IFS= read -r target; do
    preset="$target-release"
    if [[ "$target" != arm64-apple-darwin ]]; then
        ./scripts/run_timed.sh "$target:configure" ./scripts/configure_cmake.sh --preset "$preset"
    fi
    build_dir="build/$preset"
    ./scripts/run_timed.sh "$target:build-and-package" cmake --build "$build_dir" --target pslog_ctest_prerequisites package-archive
    ./scripts/run_timed.sh "$target:test" env PSLOG_VERIFY_DIST_SDK=1 ctest --preset "$preset"
done < cmake/release-targets.txt

./scripts/run_timed.sh release-matrix:source-smoke make package-source-smoke
./scripts/run_timed.sh release-matrix:single-header cmake --build "$native_build" --target package-single-header
./scripts/run_timed.sh release-matrix:lua-artifacts make release-lua-artifacts verify-lua-artifacts
./scripts/run_timed.sh release-matrix:checksums cmake --build "$native_build" --target package-checksums
./scripts/run_timed.sh release-matrix:privacy make verify-release-privacy
