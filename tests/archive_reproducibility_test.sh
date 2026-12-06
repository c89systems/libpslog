#!/usr/bin/env bash
set -euo pipefail
unset PSLOG_VERSION_OVERRIDE MAKEFLAGS MAKEOVERRIDES
repo_root=${1:?repository root required}
scope=${2:-binary-source}
case "$scope" in binary-source|lua) ;; *) echo "unknown archive scope: $scope" >&2; exit 2 ;; esac
work=$(mktemp -d "$repo_root/build/archive-reproducibility-test.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM
fixture="$work/checkout"
mkdir -p "$fixture" "$work/no-hooks" "$work/payload"
# Small real source fixture; exercise the shipping entrypoints without building
# another compiler configuration. SDK/runtime correctness has its own tests.
while IFS= read -r entry; do
  [[ -z "$entry" || "$entry" == \#* ]] && continue
  mkdir -p "$fixture/$(dirname -- "$entry")"
  cp "$repo_root/$entry" "$fixture/$entry"
done < "$repo_root/lua/RELEASE_MANIFEST.in"
for entry in Makefile README.md lua/scripts/build_local_rock.sh lua/scripts/check_binding_boundary.sh lua/scripts/pack_source_rock.sh; do
  cp "$repo_root/$entry" "$fixture/$entry"
done
mkdir -p "$fixture/scripts" "$fixture/build/lua-sdk/include"
mkdir -p "$fixture/cmake"
cp "$repo_root/cmake/pslog_archive.cmake" "$fixture/cmake/"
printf '#!/bin/sh\nprintf "status=missing\\n"\n' > "$fixture/scripts/cpkt-toolchains.sh"
chmod +x "$fixture/scripts/cpkt-toolchains.sh"
printf '/build/\n/dist/\n' > "$fixture/.gitignore"
cat > "$fixture/CMakeLists.txt" <<'CMAKE'
cmake_minimum_required(VERSION 3.21)
project(archive_fixture NONE)
install(FILES include/pslog.h build/lua-sdk/include/pslog_version.h DESTINATION include)
install(FILES ../payload/libpslog.so ../payload/libpslog.a DESTINATION lib)
install(FILES LICENSE README.md DESTINATION share/doc/libpslog)
CMAKE
git -C "$fixture" -c init.defaultBranch=trunk init --quiet
git -C "$fixture" config user.email lifecycle-test@example.invalid
git -C "$fixture" config user.name lifecycle-test
git -C "$fixture" config core.hooksPath "$work/no-hooks"
git -C "$fixture" config commit.gpgSign false
git -C "$fixture" add .
git -C "$fixture" commit --quiet -m 'test(package): create archive fixture'
printf '#define PSLOG_VERSION_STRING "0.0.0"\n' > "$fixture/build/lua-sdk/include/pslog_version.h"
touch "$fixture/build/lua-sdk/.installed.stamp"
printf 'fixture shared library\n' > "$work/payload/libpslog.so"
printf 'fixture static library\n' > "$work/payload/libpslog.a"
printf '#!/bin/sh\nexit 0\n' > "$work/no-strip"
chmod +x "$work/no-strip"
cmake -S "$fixture" -B "$fixture/build" > "$work/output" 2>&1 || { cat "$work/output" >&2; exit 1; }

package_c_archive() {
  cmake "-DPSLOG_ROOT=$fixture" "-DPSLOG_BINARY_DIR=$fixture/build" \
    -DPSLOG_VERSION=0.0.0 -DPSLOG_TARGET_ID=x86_64-linux-gnu \
    "-DPSLOG_TARGET_TOOL_DISCOVERY=$work/no-strip" \
    -DPSLOG_STATIC_LIB_NAME=libpslog.a -DPSLOG_SHARED_LIB_NAME=libpslog.so \
    -P "$repo_root/cmake/package_$1.cmake"
}

package_lua() {
  make -C "$fixture" --no-print-directory \
    -o build/lua-sdk/.installed.stamp release-lua-artifacts
}

package() (
  umask "$1"
  export TZ=$2
  rm -rf "$fixture/dist" "$fixture/build/package" "$fixture/build/lua-release-pack"
  if [[ "$scope" == binary-source ]]; then
    package_c_archive archive
    package_c_archive source_archive
  else
    package_lua
  fi
)
package 022 UTC > "$work/output" 2>&1 || { cat "$work/output" >&2; exit 1; }
cp -R "$fixture/dist" "$work/first"
# Change input mtimes independently of the clock and use a restrictive umask.
# Intentional executable source modes remain part of the payload contract.
touch -t 200101010101 "$fixture/include/pslog.h" "$fixture/README.md" "$work/payload/"*
package 077 Pacific/Honolulu > "$work/output" 2>&1 || { cat "$work/output" >&2; exit 1; }
for first in "$work/first/"*; do
  name=${first##*/}
  cmp "$first" "$fixture/dist/$name" || {
    printf 'unchanged package inputs produced different bytes: %s\n' "$name" >&2; exit 1;
  }
done
mkdir -p "$work/extracted"
if [[ "$scope" == lua ]]; then
  source_archive="$fixture/dist/lua-pslog-0.0.0.tar.gz"
  source_name=lua-pslog-0.0.0
else
  source_archive="$fixture/dist/libpslog-0.0.0.tar.gz"
  source_name=libpslog-0.0.0
fi
tar -xzf "$source_archive" -C "$work/extracted"
[[ -x "$work/extracted/$source_name/lua/scripts/release_version.sh" ]]
[[ ! -x "$work/extracted/$source_name/include/pslog.h" ]]
if [[ "$scope" == lua ]]; then
  # Packaging before the commit leaves the edited file older than the stage.
  entry=lua/pslog/init.lua
  printf '\n-- newly committed Lua source\n' >> "$fixture/$entry"
  package_lua > "$work/output" 2>&1 || { cat "$work/output" >&2; exit 1; }
  tar -xOzf "$source_archive" "$source_name/$entry" | cmp "$work/extracted/$source_name/$entry" -
  git -C "$fixture" add "$entry"
  git -C "$fixture" commit --quiet -m 'test(package): change only Lua source'
  package_lua > "$work/output" 2>&1 || { cat "$work/output" >&2; exit 1; }
  tar -xOzf "$source_archive" "$source_name/$entry" | cmp "$fixture/$entry" -
else
  mkdir "$work/tool-failure" "$work/borrowed"
  printf '#!/bin/sh\nprintf incomplete\nexit 42\n' > "$work/tool-failure/gzip"
  chmod +x "$work/tool-failure/gzip"
  for kind in archive source_archive; do
    if PATH="$work/tool-failure:$PATH" package_c_archive "$kind" > "$work/output" 2>&1; then
      printf 'archive producer accepted a failed compressor\n' >&2
      exit 1
    fi
    grep -Fq 'tar and gzip statuses' "$work/output"
    for first in "$work/first/"*; do
      cmp "$first" "$fixture/dist/${first##*/}"
    done
    [[ -z "$(find "$fixture/dist" -name '*.tmp' -print -quit)" ]]
  done
  mv "$fixture/dist" "$work/successful-dist"
  ln -s "$work/borrowed" "$fixture/dist"
  for kind in archive source_archive; do
    if package_c_archive "$kind" > "$work/output" 2>&1; then
      printf 'archive producer accepted a redirected dist directory\n' >&2
      exit 1
    fi
    grep -Fq 'refusing redirected archive directory' "$work/output"
  done
  [[ -z "$(ls -A "$work/borrowed")" ]]
  unlink "$fixture/dist"
  mv "$work/successful-dist" "$fixture/dist"

  # A source archive extracted under an ignored build path still belongs to
  # itself. Its source producer must never archive the enclosing Git HEAD.
  mkdir "$fixture/build/extracted"
  tar -xzf "$source_archive" -C "$fixture/build/extracted"
  extracted="$fixture/build/extracted/$source_name"
  if cmake "-DPSLOG_ROOT=$extracted" "-DPSLOG_BINARY_DIR=$extracted/build" \
      -DPSLOG_VERSION=0.0.0 -P "$repo_root/cmake/package_source_archive.cmake" >"$work/output" 2>&1 ||
      [[ -e "$extracted/dist" ]]; then
    printf 'source archive producer borrowed the enclosing Git checkout\n' >&2
    exit 1
  fi
  grep -Fq 'requires the owning Git checkout' "$work/output"
fi
for archive in "$fixture/dist/"*.tar.gz; do
  listing=$(tar --numeric-owner -tvzf "$archive")
  if grep -Evq '^.{10} 0/0 ' <<< "$listing"; then
    echo 'tarball retained workstation ownership' >&2; exit 1
  fi
done
printf '%s archives are byte-stable across mtimes, umask and timezone; source modes and normalized ownership verified\n' "$scope"
