# Performance Logs

`make perf-gate` automatically selects a C/Lua baseline pair from
`baselines/<id>/`. `make bench-freeze-baseline` explicitly captures or refreshes
the current host's detailed baseline. Unknown hosts fail the gate until a
baseline is deliberately captured; normal runs never rewrite baselines.

Run these targets from the full Git checkout. Source archives exclude the
host baseline directories and historical text logs. For prerequisites and
measurement settings see the [benchmark guide](../bench/README.md).

Each baseline directory has `pure-c-baseline.txt`, `lua-baseline.txt`, and an `identity`
file containing one or more aliases, one per line:

```text
fingerprint-md5 <32 lowercase hex digits>
nodename-md5 <32 lowercase hex digits>
```

Selection searches all detailed aliases first, then all node-name aliases.
Multiple matching directories at the winning level are an error. Multiple
aliases within one directory are allowed. A matching but incomplete baseline
is an error, not a reason to fall back. Comments and blank lines are allowed.

The detailed hash is MD5 of this exact UTF-8 text with LF line endings and a
final newline (values come from the running host):

```text
v1
host=<uname -n>
os=<uname -s>
arch=<uname -m>
cpu=<CPU model>
logical_cpus=<online logical CPU count>
```

Linux reads the CPU model from `/proc/cpuinfo` and the count from `getconf`;
macOS uses `sysctl`. The node-name hash is MD5 of `uname -n` without its
trailing newline. Kernel and compiler versions are excluded from identity, so
updates do not silently bypass an established baseline. New baselines register
only the detailed hash. A refresh follows an existing detailed alias, preserving
its other aliases. A node-name-only match is retained as history: capture creates
a separate detailed baseline for the current hardware. Add node-name aliases deliberately when broader matching
is wanted. The historical pair retains its original timings and is registered
using only the supplied historical host's node-name hash.

Names are hashed before storage. These identifiers obscure names; they are not
secrets or a security boundary. A node-name fallback intentionally tolerates
hardware differences under that node name. Use distinct node names for unrelated hosts.

Baseline headers record the measured commit/worktree state, UTC capture time,
compiler, preset, run count, C sample count, and C/Lua measurement settings. A fresh baseline
establishes a reference for future runs, not evidence against past regressions.
Other files here remain historical artifacts; retain their recorded provenance
and mark unavailable historical details as `not recorded`.

## C benchmark comparison for v0.13.0 and 1d3c3df

On 2026-12-13, the locally installed v0.13.0 SDK and the host build at
`1d3c3df` produced **byte-identical benchmark executables** when linked
statically with the same C harness. The median change in latency across
[all 48 workloads](pure-c-v0.13.0-vs-1d3c3df.csv) was −1.0%, with 43 within
±5%. The differences reflect run-to-run variation. There was no measurable
change attributable to the library.

These production workloads use `with()` to attach static fields once.
Times are medians in nanoseconds per operation. Lower is better.

| Workload | v0.13.0 | 1d3c3df | Change |
| --- | ---: | ---: | ---: |
| Console, prepared fields | 107.06 | 109.11 | +1.92% |
| Console, constructed fields | 241.63 | 241.79 | +0.06% |
| Console, formatted fields | 228.83 | 216.99 | −5.18% |
| JSON, prepared fields | 115.63 | 117.47 | +1.59% |
| JSON, constructed fields | 257.37 | 253.46 | −1.52% |
| JSON, formatted fields | 233.30 | 232.50 | −0.34% |

The harness ran on Linux x86-64 (AMD EPYC-Rome-v5) with Bootlin GCC 15.3.0,
`-O3 -DNDEBUG`, and both liblogger and Quill disabled. Each of eight pairs
ran both executables pinned to CPU 0 with `200000 all`, alternating which
ran first. Percentage changes use each workload's unrounded median relative
to v0.13.0.

Separately, `make perf-gate` passed the C and Lua checks against the
registered host baseline. The direct release comparison covered C only.
