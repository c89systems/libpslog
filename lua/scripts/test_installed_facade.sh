#!/usr/bin/env bash
set -euo pipefail

sdk_build_dir=${1:?SDK CMake build directory required}
version=${2:?configured version required}

TMPDIR=$(mktemp -d "$PWD/build/lua-facade-test.XXXXXXXX")
export TMPDIR
trap 'rm -rf -- "$TMPDIR"' EXIT
lua_env=$("${LUA_ROCKS:-luarocks}" path --tree "$PWD/build/luarocks")
eval "$lua_env"
./lua/scripts/check_binding_boundary.sh "$sdk_build_dir" build/luarocks build/lua-sdk/include/pslog.h
./lua/scripts/run_interop_embedder_test.sh "$sdk_build_dir" "$version"
if [[ -n ${PSLOG_TEST_STACK_SOURCE:-} ]]; then
    GLIBC_TUNABLES=glibc.pthread.stack_cache_size=0 \
        ./build/lua-runtime/pslog_lua_stack_test lua/tests/test_pslog.lua
else
    ./build/lua-runtime/pslog_lua lua/tests/test_pslog.lua
fi
