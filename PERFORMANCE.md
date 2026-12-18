# Performance baseline

Method and baseline numbers for comparing releases. Reproduce with the
committed script against a freshly built app:

```sh
./build.sh
open dist/Notchest.app
./Scripts/measure.sh 60 idle-collapsed
```

The script samples `ps` once per second and reports average CPU and peak RSS
of the running app.

## 0.9.0 · Release candidate

On the same Apple M4 and macOS 27.3, the 0.8.3 snapshot and 0.9.0 candidate
ran concurrently with three isolated arm64 processes each. The sampler
used the same 2,200-file synthetic fixture, a 10-second warmup, then three
300-second windows per mode. Each cell reports the median and range.

| Mode | Build | CPU % (one core) | Peak RSS MiB | Interrupt wakeups per 300 s |
| --- | --- | --- | --- | --- |
| Collapsed | 0.8.3 | 0.005 (0.004–0.007) | 50.89 (50.84–62.44) | 15 (15–18) |
| Collapsed | 0.9.0 | 0.005 (0.005–0.007) | 54.33 (54.23–65.19) | 15 (15–18) |
| Home pinned open | 0.8.3 | 0.039 (0.039–0.046) | 63.23 (63.08–78.17) | 302 (301–304) |
| Home pinned open | 0.9.0 | 0.039 (0.037–0.044) | 64.47 (64.16–78.52) | 305 (304–305) |
| Collapsed, local tracking | 0.8.3 | 0.603 (0.584–0.606) | 60.09 (60.08–73.72) | 121 (117–122) |
| Collapsed, local tracking | 0.9.0 | 0.579 (0.577–0.612) | 61.05 (60.95–70.77) | 121 (121–124) |

The median sampled memory peaks increased by 0.96–3.44 MiB. Earlier sequential
runs with the same window lengths recorded 0.582% and 0.623% CPU for local
tracking, respectively. The direction reversed in the concurrent comparison.
The observed CPU ranges overlap in both runs. There is insufficient evidence
of a consistent tracking speedup or slowdown. These are short offscreen
measurements during a separate panel test. They do not predict battery life.

Run the default sampler in each checkout. See the [validation matrix](Docs/VALIDATION.md)
for resize timing, editor latency, and extended session coverage.

## 0.8.3 · Local performance comparison

Apple M4, macOS 27.3. Each version ran three isolated release processes
concurrently, one per scenario, with the two versions started seconds apart.
A 10-second warmup preceded three consecutive 100-second windows per
scenario. The table shows the median and range of the three window means
for CPU and the three sampled peaks for resident memory.

| Mode | Build | CPU % (one core) | Peak RSS MiB | Interrupt wakeups per 100 s |
| --- | --- | --- | --- | --- |
| Collapsed | 0.8.2 | 0.172 (0.131–0.192) | 65.06 (55.56–65.09) | 220 (219–221) |
| Collapsed | 0.8.3 | 0.007 (0.002–0.008) | 61.81 (52.58–62.52) | 7 (4–7) |
| Home pinned open | 0.8.2 | 0.650 (0.570–0.774) | 78.11 (64.81–78.19) | 319 (318–319) |
| Home pinned open | 0.8.3 | 0.031 (0.031–0.042) | 69.72 (66.61–80.25) | 103 (103–104) |
| Collapsed, local tracking | 0.8.2 | 2.648 (2.500–2.746) | 70.14 (61.30–70.22) | 124 (124–132) |
| Collapsed, local tracking | 0.8.3 | 0.500 (0.474–0.607) | 66.69 (61.31–73.78) | 46 (39–49) |

Use `python3 Scripts/profile-app.py --windows 3 --seconds 100` on macOS.
For the baseline copy the sampler into the Scripts folder of a clean
0.8.2 source archive. The sampler modifies a disposable source copy,
checks the effective tracking setting, disables shortcuts, event monitoring,
weather, clipboard history and live account checks, and puts panels offscreen.
The tracking run uses 1,100 synthetic files per provider. It samples
`proc_pid_rusage` once per second, converts CPU ticks with the Mach timebase
and records the interrupt wakeup counter. Earlier runs using untyped string
flags for AI tracking are excluded from this comparison.

The candidate measurement preceded final editor and gallery refinements
and live-only timer scheduling. None of those screens or live accounts were
active in these three modes. Other development activity continued. Memory
ranges overlap. These results describe CPU work and sampled memory in these
fixtures. They cannot predict battery life, visible display composition,
real provider usage or long-term memory growth. Three independent five-minute
runs per scenario and the two-hour soak are still outstanding.

## 0.8.2 candidate · build 13

Apple M4, macOS 27.3. Isolated release bundles with separate preference
domains, onboarding complete, panel collapsed. Hover, clipboard tracking,
local and live usage scans, automatic update checks and Actions watching
were disabled. Sample each PID once a second with `ps`. Each CPU value
is the average of the samples in one window. Each RSS value is its peak.

| Scenario | Build | Average CPU per window (%) | Peak RSS per window (MiB) |
| --- | --- | --- | --- |
| Separate processes, three successive 60 s windows | 0.8.1 | 1.16, 0.48, 0.11 | 89.78, 89.72, 76.89 |
| Same method | 0.8.2 initial candidate | 3.30, 0.16, 2.14 | 89.67, 80.34, 80.34 |
| Both running together, three successive 30 s windows | 0.8.1 | 0.12, 1.08, 3.03 | 90.03, 89.73, 81.17 |
| Same paired run | 0.8.2 final candidate | 0.50, 0.40, 0.68 | 91.11, 84.28, 75.47 |

Sampling began 7 seconds after launch for the separate runs and 12 seconds
after launch for the paired run. The initial candidate preceded final
draft and collection guards and the test monitor change. Development
activity continued during sampling. The CPU ordering reversed between
experiments. These short observations cannot establish a CPU improvement
or estimate battery life. Longer quiet runs with the island open and closed,
tracking enabled and wakeup profiling are still due.

### Log reader regression test

With 1,100 stable JSONL files per provider, the second and third scans each
reread 314,579 payload bytes on 0.8.1. Both read zero payload bytes on 0.8.2.
Weekly totals stayed at 606,650 tokens per provider. The scanner still
enumerates directories and checks metadata. See [validation](Docs/VALIDATION.md).

## Baseline — 2026-10-28 (Apple Silicon, macOS 27)

| Scenario | Average CPU | Peak memory |
| --- | --- | --- |
| Idle, island collapsed, default services on (usage scan every 30 s, system refresh every 4 s, island tick every 1 s) | ≈1% | 99 MB |

Notes:

- The measurement is integer-sampled (`ps` CPU column, floored), so readings
  under 1% are reported as 0–1%.
- Memory includes the linked SwiftTerm terminal library even before a
  terminal session opens.
- The embedded-terminal and large-log-scan scenarios need a real account and
  an opened panel; measure them interactively with the same script and append
  rows here with the app version and date.

### Known follow-ups

- Timers keep running while the island is collapsed. If a future release
  pauses non-essential work when collapsed, idle CPU should drop below this
  baseline — record the improvement here.

## Unreleased AI usage reader — 2026-11-02

Local polling now runs every five seconds; the 0.6.0 idle baseline above is
historical and must not be taken as a measurement of this build. An actual
Codex log scan read about 423 MiB in 13.4 seconds on its initial pass; an
immediate incremental pass read about 64 KiB in 0.0024 seconds while logs were
still growing. These are reader timings, not whole-app CPU or memory figures.
Some records/files exceeded the reader limits and were disclosed as partial.
Live Codex account limits fetched successfully. No Claude logs were present on
the test machine; automated fixtures cover its parsing and growing records.

## Workspace build — 2026-11-02

Local Apple Silicon Mac (`Mac16,12`), macOS 27.2, release build. One
60-second sample per build, island collapsed after the initial real Codex
log scan. Local usage polling every five seconds; live account polling,
GitHub Actions and update checks off. Claude logs were absent. The runtime
used real logs with partial-scan limits disclosed in the UI.

| Build | Average sampled CPU | Peak sampled RSS |
| --- | --- | --- |
| Workspace draft before bounding Foundation temporary objects | 0.11% | 535.92 MiB |
| Same workload with a per-chunk autorelease pool (`be574bb`) | 0.12% | 103.28 MiB |

The pool bounds temporary Foundation objects on the Swift concurrency worker
between 256 KiB read chunks. This removes the elevated retained RSS observed
after large scans. The CPU difference is sampling noise; no speed or battery
improvement is inferred from it. These are local samples, not guarantees for
all hardware or log sizes, and the historical integer-rounded 0.6 baseline
uses a different reporting precision.

`Scripts/measure.sh` now preserves fractional CPU values and accepts
`NOTCHEST_PID` to distinguish multiple running app instances. RSS is the
process's resident set, not an allocation-leak measurement. Prolonged battery,
multiple-display and older-system scenarios remain pending in
[the validation matrix](Docs/VALIDATION.md).
