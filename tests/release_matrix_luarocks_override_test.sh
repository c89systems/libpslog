#!/usr/bin/env bash
set -euo pipefail

repo_root=$1
work=$(mktemp -d "$repo_root/build/release-matrix-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/scripts" "$work/cmake" "$work/bin"
cp "$repo_root/scripts/"{run_linux_release_matrix,require-host-bash,require-release-compiler}.sh "$work/scripts/"
cp "$repo_root/cmake/release-targets.txt" "$work/cmake/"
printf '%s\n' '#!/bin/sh' 'shift; exec "$@"' >"$work/scripts/run_timed.sh"
printf '%s\n' '#!/bin/sh' 'printf "privacy %s\n" "$*" >>"$MATRIX_TRACE"' >"$work/scripts/verify_release_privacy.sh"
cat >"$work/scripts/configure_cmake.sh" <<'SH'
#!/bin/sh
if [ "$*" = "--preset arm64-apple-darwin-release" ] && [ "${DARWIN_READY:-0}" != 1 ]; then
    echo "failed to locate a usable osxcross macOS SDK" >&2
    exit 1
fi
printf 'configure %s\n' "$*" >>"$MATRIX_TRACE"
SH
printf '%s\n' '#!/bin/sh' 'printf "cmake %s\n" "$*" >>"$MATRIX_TRACE"' >"$work/bin/cmake"
printf '%s\n' '#!/bin/sh' 'test "$PSLOG_VERIFY_DIST_SDK" = 1 && printf "ctest %s\n" "$*" >>"$MATRIX_TRACE"' >"$work/bin/ctest"
printf '%s\n' '#!/bin/sh' 'test "$LUA_ROCKS" = "$EXPECTED_LUA_ROCKS" && printf "make %s\n" "$*" >>"$MATRIX_TRACE"' >"$work/bin/make"
for command in qemu-aarch64 qemu-arm custom-luarocks; do
    printf '%s\n' '#!/bin/sh' 'exit 0' >"$work/bin/$command"
done
chmod +x "$work/scripts/"*.sh "$work/bin/"*
export MATRIX_TRACE="$work/trace" EXPECTED_LUA_ROCKS="$work/bin/custom-luarocks"
export LUA_ROCKS="$EXPECTED_LUA_ROCKS" PATH="$work/bin:$PATH"
unset PSLOG_ALLOW_HOST_COMPILER

if DARWIN_READY=1 PSLOG_ALLOW_HOST_COMPILER=ON "$work/scripts/run_linux_release_matrix.sh" >"$work/output" 2>&1 ||
    [[ -e "$MATRIX_TRACE" ]]; then
    printf 'developer compiler override reached a release matrix producer\n' >&2
    exit 1
fi
grep -Fq 'forbid the developer host compiler override' "$work/output"

if "$work/scripts/run_linux_release_matrix.sh" >"$work/output" 2>&1 || [[ -e "$MATRIX_TRACE" ]]; then
    printf 'missing Darwin prerequisites did not stop the matrix before producers\n' >&2
    exit 1
fi
grep -Fq 'failed to locate a usable osxcross macOS SDK' "$work/output"

DARWIN_READY=1 "$work/scripts/run_linux_release_matrix.sh"
[[ "$(head -n 1 "$MATRIX_TRACE")" == 'configure --preset arm64-apple-darwin-release' ]]
[[ "$(grep -c '^configure --preset arm64-apple-darwin-release$' "$MATRIX_TRACE")" == 1 ]]
[[ "$(grep -c '^ctest ' "$MATRIX_TRACE")" == 7 ]]
[[ "$(grep -c -- '--target pslog_ctest_prerequisites package-archive' "$MATRIX_TRACE")" == 7 ]]
grep -Fxq 'ctest --preset native-release' "$MATRIX_TRACE"
grep -Fxq 'ctest --preset arm64-apple-darwin-release' "$MATRIX_TRACE"
grep -Fxq 'make package-source-smoke' "$MATRIX_TRACE"
grep -Fxq 'make release-lua-artifacts verify-lua-artifacts' "$MATRIX_TRACE"
grep -Fxq 'cmake --build build/host --target package-checksums' "$MATRIX_TRACE"
tail -n 1 "$MATRIX_TRACE" | grep -Fxq 'privacy --build-dir build/host --target-id x86_64-linux-gnu --darwin-build-dir build/arm64-apple-darwin-release'
