#!/usr/bin/env bash
# Run a bounded native AFL++ job against the Bootlin-built fuzz target.
set -euo pipefail

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)

main() {
  local mode=${1:-} seconds=${2:-} description afl_fuzz corpus output failure_input

  case "$mode" in smoke|run|long) ;; *) printf 'usage: %s {smoke|run|long} seconds\n' "$0" >&2; return 2;; esac
  case "$seconds" in ''|*[!0-9]*) printf 'fuzz duration must be a positive integer number of seconds\n' >&2; return 2;; esac
  [[ "$seconds" -gt 0 ]] || { printf 'fuzz duration must be positive\n' >&2; return 2; }

  cd "$repo_root"
  "$repo_root/scripts/configure_cmake.sh" --preset fuzz
  cmake --build --preset fuzz --target pslog_fuzz
  description=$(./scripts/cpkt-aflpp.sh discover)
  afl_fuzz=$(sed -n 's/^afl_fuzz=//p' <<<"$description" | tail -n 1)
  [[ -x "$afl_fuzz" ]] || { printf 'pinned AFL++ resolver did not provide afl-fuzz\n' >&2; return 1; }

  corpus="$repo_root/fuzz/corpus"
  output="$repo_root/build/fuzz/afl-$mode"
  [[ -d "$corpus" ]] || { printf 'fuzz corpus missing: %s\n' "$corpus" >&2; return 1; }
  case "$output" in "$repo_root"/build/fuzz/*) ;; *) printf 'refusing unsafe fuzz output path\n' >&2; return 1;; esac
  rm -rf "$output"
  # The target carries its selected Bootlin interpreter and private runtime
  # search path, so AFL++ executes the instrumented ELF directly.
  # Shared development hosts may not have an entirely idle CPU.  Let the host
  # scheduler share execution rather than rejecting the bounded smoke run.
  AFL_NO_AFFINITY=1 AFL_NO_UI=1 AFL_SKIP_CPUFREQ=1 AFL_I_DONT_CARE_ABOUT_MISSING_CRASHES=1 \
    "$afl_fuzz" -V "$seconds" -i "$corpus" -o "$output" -- \
    "$repo_root/build/fuzz/pslog_fuzz"

  failure_input=$(find "$output" -type f \( -path '*/crashes/id:*' -o -path '*/hangs/id:*' \) -print -quit)
  if [[ -n "$failure_input" ]]; then
    printf 'AFL++ recorded a crashing or hanging input: %s\n' "$failure_input" >&2
    return 1
  fi
  local executions
  executions=$(awk '$1 == "execs_done" { print $3 }' "$output/default/fuzzer_stats")
  if [[ ! "$executions" =~ ^[0-9]+$ || "$executions" -eq 0 ]]; then
    printf 'AFL++ did not report any executed inputs: %s\n' "$output/default/fuzzer_stats" >&2
    return 1
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
