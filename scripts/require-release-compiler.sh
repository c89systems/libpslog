#!/usr/bin/env bash
set -euo pipefail

override=${PSLOG_ALLOW_HOST_COMPILER:-}
case "${override,,}" in
    ''|0|off|no|false|n|ignore|notfound|*-notfound) ;;
    *)
        printf 'release workflows forbid the developer host compiler override\n' >&2
        exit 1
        ;;
esac
