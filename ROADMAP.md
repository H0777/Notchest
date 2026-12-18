# Notchest roadmap after 0.8.1

[خطة التنفيذ بالعربية](ROADMAP.ar.md) · [Validation evidence](Docs/VALIDATION.md) · [Performance history](PERFORMANCE.md)

The [0.8.1 release](Releases/0.8.1.md) improved automatic collapse and draft
retention. The next goal is a notch that responds reliably, stays quiet when
idle and shows trustworthy usage data. English remains the default and Arabic
is optional. The version numbers and six-week schedule below are proposals.

The [0.8.2 release](Releases/0.8.2.md) implements the recovery, clipboard, Git and dismissal changes. Per-provider caching, scan health and visibility-based system polling moved forward from 0.8.3. See [remaining manual checks](Docs/VALIDATION.md) for additional coverage.

The [0.8.3 work included in 0.9.0](Releases/0.8.3.md) moves file and code processing off the main actor, reduces idle updates and reuses scan results. See [measured results and outstanding checks](PERFORMANCE.md).

The [0.9.0 release](Releases/0.9.0.md) implements the featured card, single window material, accessible chart labels and directional transitions. The 0.8.1 data round trip and local packages passed. An isolated panel completed 485 cycles in two hours. See the [validation matrix](Docs/VALIDATION.md) for the release checks and remaining hardware coverage.

## Delivery order

| Target | Work | Evidence required |
| --- | --- | --- |
| 0.8.2 · weeks 1–2 | Protect tasks, bookmarks and clipboard contents. Test collapse across input methods. Discard late Git and pull request results. | Truncated data survives an edit and relaunch. Failed OCR never changes the clipboard. No stuck panel, unintended dismissal or lost session draft in 100 interaction cycles. |
| 0.8.3 · week 3 | Bound AI log caching per provider, track freshness independently and suspend hidden system probes. Move heavy file work off the UI thread. | Zero unchanged JSONL payload bytes on the warm 2,200-file fixture. New records appear within two normal local cycles. Compare three matched runs per scenario against 0.8.1. |
| 0.9.0 beta · weeks 4–5 | Give the first home card one clear action. Refine glass contrast, keyboard access and directional transitions in both languages. | Verify three sizes, both reading directions and accessibility settings. Check the top anchor, frame timing and rapid reversals on available displays. |
| 0.9.0 candidate · week 6 | Validate upgrades, external screens, sleep/wake and prolonged use. | No unresolved crashes or data loss. Record actual test coverage, repeat regressions, and verify both packages before publishing. |

Each fix starts with a failing case. Record the expected result, candidate
build and observed outcome in the [validation matrix](Docs/VALIDATION.md).
Keep diagnostics local and free of private content. Split any delayed
polish from fixes that protect user data.

## Longer-term scope

Validate permissions, offline behavior and actual accounts for the existing
[integrations](Docs/INTEGRATIONS.md). Keep language changes consistent across
errors and activity history. Agent hooks remain observers and leave approvals
in the original tools. Additional providers and Intel hardware validation
depend on access to appropriate accounts and devices.

**Deferred by owner.** Developer ID signing, Apple notarization and unattended
installation wait for Apple Developer membership. Before a distribution
milestone, verify the signed update path, data retention and recovery on an
independent Mac.

## Important dependencies

Developer ID signing and notarization follow
[Apple's distribution workflow](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
The update milestone needs hosted release files or an appcast and update
signing; [Sparkle's documentation](https://sparkle-project.org/documentation/)
describes HTTPS and EdDSA signatures.

[Cursor's Admin API](https://docs.cursor.com/en/account/teams/admin-api) and
the documented
[Copilot organization usage reports](https://docs.github.com/en/rest/copilot/copilot-usage-metrics)
have account and permission requirements. Confirm eligibility before
committing to a connector; these APIs do not establish universal live
personal-account support. Conditional connectors must not block otherwise
complete milestones.

Separate local usage, account limits, and money. Actual cost needs a
provider-supported cost or billing source. Any optional estimate must be
labeled with its source and date.

## Post-1.0 feasibility gates

Candidates beyond 1.0 start as bounded feasibility studies rather than
commitments: audio FFT, a per-app mixer, accessory battery reporting,
brightness and DDC control, menu-bar and keyboard-lighting controls,
notification and message sources, system HUD replacement, lock-screen
integrations, capture exclusion, multiple islands, app-local gestures, and
optional Lottie.

[Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)
provide process-audio capture and require permission; a robust mixer requires
additional routing and recovery work. Do not equate an audio capture
prototype with a finished mixer.

[UNUserNotificationCenter](https://developer.apple.com/documentation/usernotifications/unusernotificationcenter)
covers the app's notification behavior; it does not establish a general
cross-app mirror.
[NSWindow.SharingType.none](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum)
is documented as a legacy constant, so universal screenshot invisibility is
not a release promise. System face unlock is outside the committed 1.0 scope
pending a verified supported path.

## Tracking and completion

Progress is recorded in `FEATURES.md` and this roadmap. A feature is marked
complete only with validation evidence — never merely because its UI exists.
