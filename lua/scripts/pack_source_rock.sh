#!/usr/bin/env bash
set -euo pipefail

rocks=$1
rockspec=$2
archive=$3
rock=$4
repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
work=$(mktemp -d "$repo_root/build/lua-source-rock.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

spec_name=${rockspec##*/}
archive_name=${archive##*/}
rock_name=${rock##*/}
cp -- "$rockspec" "$archive" "$work/"
cd "$work"
chmod 644 "$spec_name" "$archive_name"
TZ=UTC touch -t 198001010000 "$spec_name" "$archive_name"
TZ=UTC zip -X -9 "$rock_name" "$spec_name" "$archive_name"
TMPDIR="$work" "$rocks" unpack "$work/$rock_name"
mv -- "$work/$rock_name" "$rock"
