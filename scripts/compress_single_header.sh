#!/usr/bin/env bash
set -euo pipefail

header=$1
archive=$2
dist=${archive%/*}
if [[ -L "$dist" ]]; then
    printf 'refusing redirected single-header output directory: %s\n' "$dist" >&2
    exit 1
fi
mkdir -p "$dist"
trap 'rm -f -- "$archive.tmp"' EXIT
gzip -n -9 -c "$header" >"$archive.tmp"
mv -f -- "$archive.tmp" "$archive"
