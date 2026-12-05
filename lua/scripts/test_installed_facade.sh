#!/usr/bin/env bash
set -euo pipefail

TMPDIR=$(mktemp -d "$PWD/build/lua-facade-test.XXXXXXXX")
export TMPDIR
trap 'rm -rf -- "$TMPDIR"' EXIT
lua_env=$("${LUA_ROCKS:-luarocks}" path --tree "$PWD/build/luarocks")
eval "$lua_env"
./lua/scripts/check_binding_boundary.sh build/luarocks
./lua/scripts/run_interop_embedder_test.sh build/debug-lua "$(./lua/scripts/release_version.sh)"
env GLIBC_TUNABLES=glibc.pthread.stack_cache_size=0 \
    ./build/lua-runtime/pslog_lua lua/tests/test_pslog.lua
