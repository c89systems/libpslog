#!/usr/bin/env bash
set -euo pipefail

rockspec=$2
archive=$3
rock=$4
repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
rocks=$(bash "$repo_root/lua/scripts/resolve_luarocks.sh" "$1")
if [[ -L "${rock%/*}" || -L "$rock" || -d "$rock" ]]; then
    printf 'refusing redirected source-rock output: %s\n' "$rock" >&2
    exit 1
fi
work=$(mktemp -d "$repo_root/build/lua-source-rock.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
temporary=$(mktemp "$rock.tmp.XXXXXXXX")
trap 'rm -f -- "$temporary"; rm -rf -- "$work"' EXIT

spec_name=${rockspec##*/}
archive_name=${archive##*/}
rock_name=${rock##*/}
cp -- "$rockspec" "$archive" "$work/"
cd "$work"
chmod 644 "$spec_name" "$archive_name"
TZ=UTC touch -t 198001010000 "$spec_name" "$archive_name"
TZ=UTC zip -X -9 "$rock_name" "$spec_name" "$archive_name"
TMPDIR="$work" "$rocks" unpack "$work/$rock_name"
cp -- "$work/$rock_name" "$temporary"
chmod 644 "$temporary"
mv -f -- "$temporary" "$rock"
