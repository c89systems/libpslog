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

# Local preparation and the stock host preset share the native Release producer.
./scripts/run_timed.sh host:configure ./scripts/configure_cmake.sh --preset host
while IFS= read -r target; do
    preset="$target-release"
    test_preset="$preset"
    if [[ "$target" == x86_64-linux-gnu ]]; then
        preset=host
        test_preset=native-release
    elif [[ "$target" != arm64-apple-darwin ]]; then
        ./scripts/run_timed.sh "$target:configure" ./scripts/configure_cmake.sh --preset "$preset"
    fi
    build_dir="build/$preset"
    ./scripts/run_timed.sh "$target:build-and-package" cmake --build "$build_dir" --target pslog_ctest_prerequisites package-archive
    ./scripts/run_timed.sh "$target:test" env PSLOG_VERIFY_DIST_SDK=1 ctest --preset "$test_preset"
done < cmake/release-targets.txt

./scripts/run_timed.sh release-matrix:source-smoke make package-source-smoke
./scripts/run_timed.sh release-matrix:single-header cmake --build build/host --target package-single-header
./scripts/run_timed.sh release-matrix:lua-artifacts make release-lua-artifacts verify-lua-artifacts
./scripts/run_timed.sh release-matrix:checksums cmake --build build/host --target package-checksums
./scripts/run_timed.sh release-matrix:privacy ./scripts/verify_release_privacy.sh --build-dir build/host --target-id x86_64-linux-gnu --darwin-build-dir build/arm64-apple-darwin-release
