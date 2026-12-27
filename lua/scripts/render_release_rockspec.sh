#!/usr/bin/env bash
set -eu

if [ "$#" -ne 2 ]; then
  printf '%s\n' "usage: $0 VERSION OUTPUT_PATH" >&2
  exit 1
fi

version="$1"
output_path="$2"
if [[ -L "$output_path" || -d "$output_path" ]]; then
  printf 'refusing redirected rockspec output: %s\n' "$output_path" >&2
  exit 1
fi

if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  printf 'invalid version %s; expected X.Y.Z\n' "$version" >&2
  exit 1
fi
IFS=. read -r major minor patch <<< "$version"

temporary=$(mktemp "$output_path.tmp.XXXXXXXX")
trap 'rm -f -- "$temporary"' EXIT
sed \
  -e "s|@VERSION@|$version|g" \
  -e "s|@PSLOG_VERSION_MAJOR@|$major|g" \
  -e "s|@PSLOG_VERSION_MINOR@|$minor|g" \
  -e "s|@PSLOG_VERSION_PATCH@|$patch|g" \
  lua/lua-pslog.rockspec.in >"$temporary"
chmod 644 "$temporary"
mv -f -- "$temporary" "$output_path"
