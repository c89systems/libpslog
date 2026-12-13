#!/usr/bin/env sh
set -eu

sdk_build_dir=${1:?SDK CMake build directory required}
tree=${2:?installed rock tree required}
public_header=${3:?SDK public header required}
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo_root=$(CDPATH= cd -- "${script_dir}/../.." && pwd)
lua_public_header="${tree}/share/lua/5.5/pslog_lua.h"
core_so="${tree}/lib/lua/5.5/pslog/core.so"
cache="${sdk_build_dir}/CMakeCache.txt"

die() { printf 'lua binding boundary check: %s\n' "$*" >&2; exit 1; }
cache_value() { sed -n "s/^$1:[^=]*=//p" "$cache" | tail -n 1; }
[ -f "$core_so" ] || die "missing $core_so"
[ -f "$public_header" ] || die "missing public header $public_header"
[ -f "$lua_public_header" ] || die "missing Lua interop header $lua_public_header"
nm_bin=$(cache_value CMAKE_NM)
[ -x "$nm_bin" ] || die "missing configured nm: $nm_bin"

case "$(uname -s)" in
    Linux)
        readelf_bin=$(cache_value CMAKE_READELF)
        [ -x "$readelf_bin" ] || die "missing configured readelf: $readelf_bin"
        dependencies=$(LC_ALL=C "$readelf_bin" -d "$core_so")
        dependency_pattern='Shared library: \[libpslog\.so(\.[0-9]+)*\]'
        exports=$("$nm_bin" -D --defined-only "$core_so")
        imports=$("$nm_bin" -D --undefined-only "$core_so")
        symbol_prefix=''
        ;;
    Darwin)
        otool_bin=$(xcrun --find otool)
        dependencies=$("$otool_bin" -L "$core_so")
        dependency_pattern='[[:space:]]@rpath/libpslog(\.[0-9]+)*\.dylib[[:space:]]'
        exports=$("$nm_bin" -gU "$core_so")
        imports=$("$nm_bin" -u "$core_so")
        symbol_prefix='_'
        ;;
    *) die 'unsupported host binary format' ;;
esac
printf '%s\n' "$dependencies" | grep -Eq "$dependency_pattern" ||
    die "$core_so is missing the shared libpslog dependency"
printf '%s\n' "$exports" | grep -Eq "[[:space:]]${symbol_prefix}luaopen_pslog_core$" ||
    die "$core_so is missing luaopen_pslog_core"
if printf '%s\n' "$exports" | awk '{ print $NF }' |
    grep -Ev "^${symbol_prefix}pslog_lua_" | grep -Eq "^${symbol_prefix}pslog(_|$)"; then
    die "$core_so defines libpslog symbols"
fi

scratch=$(mktemp -d "$repo_root/build/lua-symbols.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
{
    sed -nE 's/.*PSLOG_API[[:space:]].*[ *]((pslog|pslog_[A-Za-z0-9_]+))[[:space:]]*\(.*/\1/p' "$public_header"
    sed -nE 's/.*PSLOG_API[[:space:]]+extern[[:space:]].*[ *]((pslog|pslog_[A-Za-z0-9_]+))[[:space:]]*;.*/\1/p' "$public_header"
    sed -nE 's/.*PSLOG_API[[:space:]].*[ *]((pslog_lua_[A-Za-z0-9_]+))[[:space:]]*\(.*/\1/p' "$lua_public_header"
} | sort -u > "$scratch/public"
printf '%s\n' "$imports" | awk '{ print $NF }' | sed "s/^${symbol_prefix}//" |
    grep -E '^pslog(_|$)' | sort -u > "$scratch/imports"
if grep -Fvx -f "$scratch/public" "$scratch/imports"; then
    die "$core_so references private libpslog symbols"
fi
