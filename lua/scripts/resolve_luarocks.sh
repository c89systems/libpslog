#!/usr/bin/env bash
set -euo pipefail

# Resolve from the checkout before LuaRocks runs in staging or unpack directories.
CDPATH= cd -- "$(dirname -- "$0")/../.."
command_name=${1:-luarocks}
rocks=$(type -P -- "$command_name") || {
    printf 'LuaRocks executable unavailable: %s\n' "$command_name" >&2
    exit 1
}
[[ "$rocks" == /* ]] || rocks="$PWD/$rocks"
printf '%s\n' "$rocks"
