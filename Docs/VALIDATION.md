# Notchest validation matrix

## 0.9.0 candidate · build 15

Apple M4, macOS 27.3, arm64. Local candidate only. The public download buttons lead to the latest published release. Physical sleep/wake, full-screen Spaces, external display reconnect, a 120 Hz panel and spoken VoiceOver output still require manual verification.

| Scenario | Observed |
| --- | --- |
| Builds and tests | Debug build passed. The default debug suite passed 42 tests and skipped two optional probes. Release passed all 44 with both probes enabled, including 100 simulated panel cycles. 61 project checks passed. |
| Extended session | A dedicated release test process completed 485 cycles in 7,200 seconds. A simulated pointer opened and left the panel, navigation alternated languages, and a synthetic provider resumed scanning every tenth cycle. All collapses returned to the original frame. Task and draft assertions passed. Peak process RSS reached 102 MiB by cycle 12 and remained at that sampled high-water mark through cycle 480. |
| Upgrade and rollback | The tagged 0.8.1 models saved a dated Arabic task, an HTTPS bookmark, ordered cards, tint, language and custom dimensions to an isolated backup. The new model added items and reopened them. Restoring the backup reproduced the original preference domain. The tagged readers verified the restored data in a separate process. |
| Visual review | 44 SwiftUI captures across English and Arabic, including 660×440, 758×544 and 1200×900 pt, long mixed-direction names, light/dark/busy simulated backgrounds and both transparency endpoints. Adjusted the compact grid to two columns. Long titles use two lines with a full tooltip. Narrow windows scroll vertically. |
| Accessibility | Rendered eight additional previews with normal, increased contrast, reduced transparency and reduced motion environments applied independently. Checked date/value labels and arrow direction in code. The test window exposed native switches but no SwiftUI nodes to the automated accessibility probe. Verify focus order and speech with VoiceOver on an interactive Mac. |
| Motion | 32 measured resizes per build, one initial open/close pair excluded. At 60 Hz the p95 time to the first resize was 65.2 ms on 0.8.3 and 58.9 ms on the final candidate. The p95 gap was 19.4 and 18.2 ms, respectively. Gaps over 25 ms were 13/636 and 5/527. Maximum top-center displacement stayed at one physical pixel. Simulated 60 and 120 Hz geometry for all motion presets. |
| Latency | Early release probes hit 166 and 103 ms on the first large JSON open. After staggering editor creation and reducing the editable page size to 4 KiB, separate runs peaked at 76 and 62 ms. Repeat opens reached 51 and 55 ms. Opening while indexing 1,000 captures reached 82 and 35 ms. The 100 ms assertion stayed enabled. |
| Documentation | Site checks passed for four pages and 41 bilingual cards. Refreshed 12 screenshots. Ran the Actions summary shell step locally with seven linked screenshots. No remote workflow was triggered. |
| Packaging | Verified the arm64 ad-hoc signature, DMG layout and Applications link. Extracted the ZIP, compared the executable and first-open guide, and verified both SHA-256 digests. |

The two-hour session used the candidate before the last code-editor adjustment, which changes a view outside the four tested pages. It exercised Home, AI usage, Tasks and Settings with isolated data. The final build repeated the short panel probe and the full test suite. The session exercised the usage resume handler without putting the Mac to sleep.

Resize notifications measure window updates on a nearly transparent, noninteractive AppKit panel. They do not measure GPU presentation, perceived fluidity or mouse-to-display latency. Two intermediate runs measured 60.0 and 67.8 ms to first resize at p95. Their long gaps were 2/523 and 1/527. The hardware-dependent timings vary with machine load.

### Reproduce locally

```sh
./Scripts/check-upgrade.sh
NOTCHEST_TIMING_CYCLES=16 NOTCHEST_SOAK_SECONDS=7 NOTCHEST_CHECK_LATENCY=1 swift test -c release
NOTCHEST_SOAK_SECONDS=7200 swift test -c release --filter PanelSoakTests
Scripts/gallery/capture.sh
```

The upgrade probe requires the local v0.8.1 tag. The gallery uses synthetic fixtures and an isolated build. Pass `--update` to replace the twelve published images after review.

## 0.8.3 candidate · build 14

Local Apple M4, macOS 27.3, arm64. Run
`NOTCHEST_CHECK_LATENCY=1 swift test -c release` on an interactive Mac
to enforce the 100 ms main-actor gap target. CI checks functional results
without imposing hardware-dependent timing thresholds.

| Scenario | Observed |
| --- | --- |
| Tests and checks | 38 release tests passed, including 100 simulated panel cycles, plus 61 project checks. Website validation and the isolated gallery build passed. |
| Idle work | Pointer recovery ran 25 times during a simulated quiet interval without publishing view changes. Starting focus or the stopwatch restored the one-second cadence. Disabling tracking and live limits removed the usage timer. See [five-minute samples](../PERFORMANCE.md). |
| Tracking | An appended synthetic Claude record appeared on the first automatic refresh. The test completed in 5.07 s and counted only the appended bytes. Warm scans, same-size rewrites, day rollover, replacement, deletion, new files, chunk boundaries and partial records also passed. |
| Captures | Indexed 1,000 generated PNGs in the gallery while opening a noninteractive AppKit panel. The longest main-actor sample gap was 31 ms. Checked cancellation, missing folders, symbolic links, thumbnail reuse and output dimensions. |
| Conversion | A bad source left the previous destination intact. A successful JPEG conversion added one shelf entry, preserved the source and left no staging files. HEIC availability depends on hardware. |
| Code tools | Opened the code panel while formatting a JSON array larger than 5 MiB. The largest sample gaps were 58 ms on first open and 55 ms on repeat. Verified cancellation, stale edit rejection and Unicode page boundaries. |
| Packages | Checked the local ad-hoc signature, archive contents, executable identity, mounted installer layout, Applications link and both SHA-256 hashes. |

The [panel probe](../Tests/NotchestTests/PerformanceTests.swift) requests a
main-actor continuation every 5 ms during each opening. This measures
scheduling gaps, including UI work. Formatting duration and display frame
timing require separate measurements. The previous release-mode pass recorded 32, 76 and
51 ms respectively. The initial development build before paged editing
showed a 726 ms gap. Actual foreground typing, personal logs, external
screens and long-running sessions still need field testing.

## 0.8.2 candidate · build 13

Apple M4, macOS 27.3, arm64. The release artifacts were built locally.
See [release notes](../Releases/0.8.2.md) and [performance samples](../PERFORMANCE.md).

| Scenario | Evidence |
| --- | --- |
| Automated checks | 30 Swift tests passed with no skips, 61 project checks passed. Site checks cover four pages, 41 bilingual features and 27 capture references. |
| Local data | Isolated preference suites loaded v1 task dates and bookmark URLs unchanged. Damaged data, a future field, wrong value types and external edits blocked writes. Confirmed recovery archived the original. Models reloaded saved IDs and dates. |
| Clipboard | Injected recognition failure, whitespace, success and a competing copy into a named AppKit pasteboard. Only a successful result with unchanged contents triggered the copied message. Live Vision recognition was outside this fixture. |
| Panel | A hidden AppKit panel completed 100 cycles with a simulated clock and pointer, motion off. Twenty cycles each covered exit, re-entry, text editing, keyboard navigation and unpinning. Every cycle returned to the compact frame with both drafts intact. A separate real-time test exercised reversal and timed collapse with motion enabled in preferences. Another exercised overlapping drop and dictation flags with a stationary pointer. |
| Git and pull requests | Delayed A → B → A responses could not replace newer data or inject old errors. A temporary non-repository showed a localized error in both languages. After Git init, an untracked file appeared before the first commit. A 1.2 MB child output was drained with a 1 MB retention limit. |
| AI usage | Both warm scans of 2,200 unchanged logs read zero payload bytes, retaining 1,100 events and 606,650 weekly tokens per provider. Simulated provider failure, switch, wake and recovery preserved the previous complete scan time. |
| Diagnostics | A test inserted a private marker into notes, clips, commands, paths, tasks and bookmarks. The preview omitted the marker and reflected the chosen language and motion state. |
| Packaging | Verified the mounted DMG, Applications link, Finder layout, Retina background and ad-hoc signature. Extracted the ZIP, checked the signature and compared its executable and installation instructions. Verified both SHA-256 hashes. |

The regression tests live in [StabilityTests](../Tests/NotchestTests/StabilityTests.swift),
[PanelStabilityTests](../Tests/NotchestTests/PanelStabilityTests.swift) and
[RunChecks](../Checks/RunChecks.swift). The isolated data probes below describe
the original 0.8.1 failure conditions.

### Remaining manual coverage

- Test real drag and drop, dictation, composition, menus and external clicks on an interactive desktop. Check physical sleep/wake, external displays and reduced motion.
- Exercise an in-place upgrade with disposable data, real provider integrations and a two-hour session. Keep the current installation untouched during local QA.
- Complete three 300-second runs per mode with wakeups and frame timings. The short CPU readings varied enough to warrant more profiling.

## 0.8.1 planning review

Source baseline `v0.8.1` at `f14c8f3`, local Apple Silicon Mac.
[Roadmap](../ROADMAP.md) · [خطة التنفيذ](../ROADMAP.ar.md)

| Check | Observed on the baseline |
| --- | --- |
| `swift test` | 17 tests passed. Includes transition geometry and reversal, focus clock, planner scopes, bookmarks and meeting links. |
| `./check.sh` | 60 checks passed. Includes pointer policy and outline, editor grace periods, log changes, retries and stale limits. |
| `python3 Scripts/check-site.py` | 4 pages, 41 bilingual features and 27 capture references passed. |
| Unreadable task and bookmark data | Reproduced in an isolated preferences suite. Both lists appeared empty. The next successful insert replaced the unreadable bytes at each key. |
| AI usage read amplification | Reproduced with temporary synthetic logs. The unchanged 2,200-file workload reread every payload on both subsequent passes. Totals remained correct. |
| Clipboard on OCR failure, delayed Git results and keyboard-only dismissal | Risks identified in source. Native reproduction pending. |

### Reproducing the two isolated probes

These were one-off local experiments outside the regular test suites. Use
temporary storage and a new process for each file count. No user logs,
working preferences, account access or clipboard changes are needed.

1. Instantiate `UserDefaults(suiteName:)` with a unique test name. Seed
   `plannerTasks.v1` and `projectBookmarks.v1` with the UTF-8 bytes of
   `[{`. Create `PlannerModel` and `ProjectBookmarks` with that suite.
   Record both item counts, add one task, save a valid web bookmark and
   compare both keys with the input bytes. After the fix, verify that the
   original remains recoverable across relaunch, including when a newer
   unsupported format is present.
2. Create separate Codex and Claude directories with N recent single-line
   JSONL files each, using a fixed timestamp within the scan window. For
   each index i from 1 through N, set input tokens to i and output to 1.
   Use a Codex cumulative token event or a Claude assistant event with a
   unique message ID. Scan Codex followed by Claude three times at the same
   logical time using `UsageReader.scan`. Check N events per provider, no
   partial or unreadable files, and a weekly total of N × (N + 3) / 2 each.

| Files per provider | Initial bytes | Second pass | Third pass | Weekly tokens per provider |
| ---: | ---: | ---: | ---: | ---: |
| 900 | 257,076 | 0 | 0 | 406,350 |
| 1,100 | 314,579 | 314,579 | 314,579 | 606,650 |

Bytes are the two readers’ combined `UsageSnapshot.bytesRead` counters.
Encoding changes affect the byte count. Check the fraction reread on an
unchanged pass. The target is zero in both scenarios. Directory metadata
work, physical disk traffic, whole-app CPU and battery impact were not
measured. The 0.8.1 shared cache cleared all entries when inserting
after it exceeds 2,000 entries. Each provider can scan up to 1,500 files.

## Historical development matrix — 2026-11-02

Scope: workspace/onboarding, transparent native glass, agent activity,
project tracking, AI summaries and release checks after 0.6.0. This is a
record of evidence, not a claim that every supported Mac has been tested.

| Scenario | Evidence/status |
| --- | --- |
| Core correctness | 52 project checks passed locally |
| Preference migration | Setup completion, home order, transparency and dimensions survive model relaunch |
| AI lifecycle | Append/incomplete records, log replacement/day rollover, provider/folder races, retry backoff, cancellation and stale compact limits covered |
| AI alerts | Once per 80%/95% threshold and reset window; expired data ignored |
| Hooks/configuration | Metadata filtering, private backups, existing settings preservation, idempotent install, removal and invalid-file rejection covered in temporary directories |
| Project results | Queued/running/null conclusion and failed runs decoded; unsafe links excluded; actual GitHub runs displayed in the native UI |
| Release metadata | Numeric versions, stable-only results, official repository URLs covered |
| Website | Existing 39-feature gallery remains the released UI baseline; new screenshots are development previews |
| Native UI English/Arabic, glass and preference controls | Passed on the local Mac: English/Arabic setup, presets, card reordering, both provider summaries, glass slider and live release checks |
| Native helper to loopback API | Passed: synthetic PermissionRequest → working → Stop through the packaged helper; empty JSON replies; runtime token removed on disable |
| Whole-app performance | 60-second warm/collapsed sample: 0.12% CPU, 103.28 MiB peak RSS after bounding temporary scan buffers; see PERFORMANCE.md |
| Multiple physical displays, hot-plug and mixed scaling | Pending access to additional displays; sizing geometry has automated coverage |
| Intel and macOS 13–25 material fallback | Pending hardware/OS testing; build targets macOS 13 and guards newer APIs |
| macOS 26 native glass | API is availability-guarded; CI builds against the macOS 26 SDK |
| Real sleep/wake, prolonged battery use and full-screen combinations | Pending device soak testing; wake handling and window policy remain in source |
| Apple Developer ID/notarization and unattended installation | Deferred by owner |

Before a broad release, exercise the pending hardware cases and repeat the
performance measurement with real provider logs. No claim of zero CPU,
zero battery impact, full device coverage or Apple approval is made.
