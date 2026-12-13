#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH= cd -- "${1:-.}" && pwd -P)
candidate=${2-${PSLOG_VERSION_OVERRIDE:-}}
version_pattern='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
die() { printf 'release version: %s\n' "$*" >&2; exit 1; }

print_version() {
    # 0.0.0 identifies development builds. Released SDKs start at 0.1.0.
    if [[ $1 == 0.0.* && $1 != 0.0.0 ]]; then
        die "SDK version $1 is below its compatibility floor 0.1.0"
    fi
    printf '%s\n' "$1"
}

if [[ -e "$root/.git" ]]; then
    owner=$(git -C "$root" rev-parse --show-toplevel) || die "cannot resolve owning Git checkout"
    owner=$(CDPATH= cd -- "$owner" && pwd -P)
    [[ "$owner" == "$root" ]] || die "source must own its Git checkout"
elif [[ -f "$root/VERSION" || -f "$root/RELEASE_MANIFEST" ]]; then
    [[ -f "$root/VERSION" && -f "$root/RELEASE_MANIFEST" ]] ||
        die "the source archive requires VERSION and RELEASE_MANIFEST"
    version=$(cat "$root/VERSION")
    [[ "$version" =~ $version_pattern ]] || die "invalid source archive VERSION"
    print_version "$version"
    exit 0
fi

if [[ -n "$candidate" ]]; then
    [[ "$candidate" =~ $version_pattern ]] || die "invalid candidate $candidate; expected X.Y.Z"
    print_version "$candidate"
elif [[ -e "$root/.git" ]]; then
    tags=$(git -C "$root" tag --points-at HEAD) || die "cannot inspect exact Git tags"
    version=
    while IFS= read -r tag; do
        [[ "$tag" == v* && "${tag#v}" =~ $version_pattern ]] || continue
        if git -C "$root" symbolic-ref --quiet "refs/tags/$tag" >/dev/null 2>&1 ||
           [[ "$(git -C "$root" cat-file -t "refs/tags/$tag")" != commit ]]; then
            die "exact tag $tag must be lightweight"
        fi
        [[ -z "$version" ]] || die "multiple exact lightweight tags point at HEAD"
        version=${tag#v}
    done <<< "$tags"
    print_version "${version:-0.0.0}"
else
    printf '0.0.0\n'
fi
