#!/usr/bin/env bash
set -euo pipefail

header=$1
archive=$2
dist=${archive%/*}
if [[ -L "$dist" || -L "$archive" || -d "$archive" ]]; then
    printf 'refusing redirected single-header output: %s\n' "$archive" >&2
    exit 1
fi
mkdir -p "$dist"
temporary=$(mktemp "$archive.tmp.XXXXXXXX")
trap 'rm -f -- "$temporary"' EXIT
gzip -n -9 -c "$header" >"$temporary"
chmod 644 "$temporary"
mv -f -- "$temporary" "$archive"
