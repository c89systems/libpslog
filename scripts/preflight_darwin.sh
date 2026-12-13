#!/usr/bin/env bash
# Stage-only checks must rediscover the producer's tools, even in a new shell.
set -euo pipefail
repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
darwin_build=${1:?expected configured Darwin build directory}
[[ "$darwin_build" == "$repo_root"/build/* && "$(cd "$darwin_build" && pwd -P)" == "$darwin_build" ]] ||
    { echo "Invalid Darwin scratch directory: $darwin_build" >&2; exit 1; }

darwin_cache_value() {
    sed -n "s|^$1:[^=]*=||p" "$darwin_build/CMakeCache.txt"
}
darwin_resolver="$(darwin_cache_value CPKT_LIFECYCLE_SCRIPTS_DIR)/cpkt-toolchains.sh"
compiler=$(darwin_cache_value CMAKE_C_COMPILER)
configured_sdk=$(darwin_cache_value CMAKE_OSX_SYSROOT)
prefix=${compiler##*/}
export OSXCROSS_ROOT=${compiler%/bin/*} CPKT_OSXCROSS_HOST=${prefix%-clang} OSXCROSS_SDKROOT="$configured_sdk"
darwin_tools=$("$darwin_resolver" discover arm64-apple-darwin)
if ! grep -Fxq 'status=ready' <<<"$darwin_tools"; then
    printf 'Darwin preflight toolchain is unavailable:\n%s\n' "$darwin_tools" >&2
    exit 1
fi
sdk=$(sed -n 's/^sysroot=//p' <<<"$darwin_tools")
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
exec "$repo_root/scripts/run_timed.sh" arm64-apple-darwin:smoke "$darwin_resolver" smoke arm64-apple-darwin \
    "$darwin_build" "$(darwin_cache_value CMAKE_OSX_DEPLOYMENT_TARGET)"
