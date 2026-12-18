<p align="center">
  <img src="Brand/Notchest-Banner.png" alt="Notchest — Your tools. A little closer." width="100%">
</p>

<p align="center">
  A native Mac island for focus, developer tools, AI usage, and the little things in your day.
</p>

<p align="center">
  <a href="https://github.com/H0777/Notchest/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/H0777/Notchest?style=flat-square&amp;color=b99cff&amp;label=release"></a>
  <a href="https://github.com/H0777/Notchest/actions/workflows/ci.yml"><img alt="Build and checks" src="https://github.com/H0777/Notchest/actions/workflows/ci.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-75dfff?style=flat-square"></a>
  <img alt="Native SwiftUI and AppKit" src="https://img.shields.io/badge/native-SwiftUI%20%2B%20AppKit-a4ddc7?style=flat-square">
</p>

<p align="center">
  <a href="https://h0777.github.io/Notchest/">Explore the app</a> ·
  <a href="https://github.com/H0777/Notchest/releases/latest">Download for Mac</a> ·
  <a href="https://h0777.github.io/Notchest/#features">Feature gallery</a> ·
  <a href="README.ar.md">العربية</a>
</p>

---

## Your notch, with more within reach

Notchest opens a small island at the top of your display. Start a focus session,
open a terminal, catch a thought, or check your tools — then collapse it and
carry on. Aurora colors and native system materials keep it at home on your Mac.

## What's new in 0.9.0

Move a card to the top in **Settings → Your overview**. Choose AI usage to check the latest successful reading and its source, or Tasks to start focus on the next open item. A paused countdown stays intact. The screenshots use sample data.

![Overview showing the source, remaining Codex limit and last successful reading](site/assets/screenshots/overview.jpg)

![Next task with a Start focus action](site/assets/screenshots/tasks-home.jpg)

Adjacent tabs move in reading order. Longer jumps fade. On the weekly usage chart, focus a day and use the arrow keys to explore the week.

This release includes [0.8.3 performance improvements](Releases/0.8.3.md). See [0.9.0 notes](Releases/0.9.0.md) and [local test coverage](Docs/VALIDATION.md). [Download Notchest 0.9.0](https://github.com/H0777/Notchest/releases/tag/v0.9.0)

## What's new in 0.8.2

Notchest pauses saving if it cannot read your tasks or bookmarks and offers recovery. Image recognition keeps newer clipboard contents intact. The notch rechecks the pointer after keyboard navigation, unpinning or dictation.

AI usage flags partial or previous readings, and Git ignores late results after you switch folders. You can preview a local diagnostics report in Settings before sharing it.

[Release notes and downloads for 0.8.2](https://github.com/H0777/Notchest/releases/tag/v0.8.2) · [Test results](Docs/VALIDATION.md)

## What's new in 0.8.1

The notch folds when the pointer leaves even if an idle text field still has
focus. The app gives active typing a short grace period, and you can reopen the
panel to continue a task or bookmark draft during the same app session.
[Release notes and downloads for 0.8.1](https://github.com/H0777/Notchest/releases/tag/v0.8.1)

## What's new in 0.8.0

### Redesigned glass overview

The date and time sit above cards for AI usage, project activity, developer tools,
and focus. The selected tab follows the interface direction in English and
Arabic, and Settings shows the current glass transparency percentage.

### Task planner · Today

![Notchest Tasks with Today selected, showing the task composer and scheduled items](site/assets/screenshots/planner-today.jpg)

**Today** shows tasks due today or earlier, with the due date beneath each title.
Use the timer icon to start a focus session, then mark the task complete from
Focus. Open Tasks with `⌘8` while the panel is active.

### Task planner · Week

![Notchest Tasks with Week selected and upcoming tasks grouped by date](site/assets/screenshots/planner-week.jpg)

**Week** groups scheduled tasks by day and puts later dates under **Later**.
Undated tasks go to **Inbox**, and finished tasks appear in **Done**. The task
menu can send a copy to Apple Reminders. You can also dictate a task draft when
on-device speech recognition supports your language.

- **Smoother motion.** The compact notch widens slightly on hover. If you
  change direction while it is opening or closing, the window continues from
  its current size. The content and glass move together. The app respects
  macOS Reduce Motion.
- **More in Tools.** Save web bookmarks, browse screenshots taken in Notchest,
  and join supported meetings from Apple Calendar events.

These screenshots show the running app with sample tasks and usage data. Open
the latest successful `main` run in **CI** to see the images in **Summary** or
download the full `notchest-feature-gallery` ZIP under **Artifacts**.
[GitHub Actions](https://github.com/H0777/Notchest/actions/workflows/ci.yml?query=branch%3Amain) ·
[Release notes and downloads for 0.8.0](https://github.com/H0777/Notchest/releases/tag/v0.8.0)

## See what is inside

<table>
  <tr>
    <td width="50%"><a href="https://h0777.github.io/Notchest/#terminal"><img src="site/assets/screenshots/terminal.jpg" alt="Interactive terminal in Notchest"></a><br><strong>A workspace for your projects</strong><br>Interactive terminal, commands, JSON, Git, pull requests, and snippets.</td>
    <td width="50%"><a href="https://h0777.github.io/Notchest/#focus"><img src="site/assets/screenshots/focus.jpg" alt="Focus timer in Notchest"></a><br><strong>A little room to focus</strong><br>Focus sessions, stopwatch, notes, clipboard history, and a file shelf.</td>
  </tr>
  <tr>
    <td width="50%"><a href="https://h0777.github.io/Notchest/#ai"><img src="site/assets/screenshots/ai.jpg" alt="Illustrative local AI usage in Notchest"></a><br><strong>Your AI activity, in context</strong><br>Local Codex and Claude usage, cache reuse, and on-demand Codex limits.</td>
    <td width="50%"><a href="https://h0777.github.io/Notchest/#music"><img src="site/assets/screenshots/music.jpg" alt="Music view with an original demonstration track"></a><br><strong>The useful everyday things</strong><br>Music, lyrics, weather, translation, stocks, and Mac utilities.</td>
  </tr>
</table>

**[Explore the features, with screenshots and setup notes →](https://h0777.github.io/Notchest/#features)**

| Space | What you get |
| --- | --- |
| Everyday | Task planner, focus timer, stopwatch, autosaved notes, opt-in clipboard, file and app shelf, keep-awake session |
| Developer | SwiftTerm terminal, command runner, JSON, Base64, URL encoding, hashes, UUID, time, regex, Git, GitHub PRs, snippets, local activity API |
| AI usage | Local Codex/Claude statistics and on-demand live Codex limits; source and update time stay visible |
| Notifications (opt-in) | System notifications for focus completion, new downloads, connected drives, and stock alerts — app-local events via the standard macOS center |
| Mac utilities | Current weather, Apple Translation, stock watchlist, music and lyrics, system readings, supported audio controls, window tiling, image conversion, capture, OCR, ZIP, calculator, Shortcuts, camera mirror, calendar and reminders |
| Yours | Display selection, island dimensions, accent colors, motion, English or right-to-left Arabic, launch at login |

**Workspace tools** include adjustable glass transparency, first-run connection
checks, customizable home cards, optional task hooks and GitHub Actions tracking,
usage alerts and stable-release checks.
[Setup and scope →](Docs/INTEGRATIONS.md) · [Validation →](Docs/VALIDATION.md)

With **local AI usage tracking** enabled, logs refresh every five seconds. Enable
**Auto-refresh every minute** in AI usage for recurring Codex account limits.
Failed requests retry automatically and retain the last successful data. Local
statistics update after the provider writes usage records.

Connected features have setup requirements. The [feature guide](https://h0777.github.io/Notchest/guide.html)
and [status tracker](FEATURES.md) distinguish what is implemented, what needs permission,
and what remains on the roadmap.

## Notch motion in 0.7.3

Quickly toggling the island used to make the window jump and the cards shift. You can now reverse the animation midway. It continues from the size you see, with the top edge anchored and the text in place. This release also fixes the island sometimes staying open after the pointer left Settings or another tab.

- **If the island stays open**, check the pin in its header. Unpin it and click outside to collapse it. Moving the pointer away keeps the island open while you type or use a file picker. Finish or cancel the picker before dismissing the island.
- **To reopen by hovering after a manual collapse**, move the pointer off the compact header and back onto it. Check **Open on hover** in Settings, or click the header to open it directly.
- **To adjust the animation**, open **Settings → Motion & transitions** and choose a motion speed. The app respects the macOS **Reduce Motion** setting.

[Release notes and downloads for 0.7.3](https://github.com/H0777/Notchest/releases/tag/v0.7.3)

## Download

1. Download the DMG from the [latest GitHub release](https://github.com/H0777/Notchest/releases/latest).
2. If you are updating, quit the running copy from its menu first. Open the DMG and drag **Notchest** into **Applications**.
3. Launch the app and choose the tools you want to connect.

A portable ZIP is available alongside the DMG. This is a development release;
Developer ID signing and Apple notarization remain on the [roadmap](ROADMAP.md).
**If macOS says “Apple could not verify Notchest”:** after downloading from the official
release and moving it to Applications, try opening it once. If you trust the source,
open **System Settings → Privacy & Security → Security → Open Anyway** beside Notchest,
then confirm **Open**. If the button is missing, try opening the app again first.
[Apple’s instructions](https://support.apple.com/en-gb/102445) · [First-launch help](https://h0777.github.io/Notchest/#first-open).

The packaged build is for **Apple Silicon**. Source targets **macOS 13+**;
Apple Translation needs 15+, and Liquid Glass navigation needs 26+.
Older-system and Intel validation are still planned.

## Build from source

Use Xcode 26+, or Apple Swift tools with the macOS 26 SDK.

```sh
git clone https://github.com/H0777/Notchest.git
cd Notchest
./build.sh     # dist/Notchest.app, signed locally for development
./check.sh     # project checks
```

Open `Package.swift` in Xcode to work on the app. `swift test` runs the XCTest
suite when a full Xcode installation is available. `./release.sh` creates a branded
drag-to-Applications DMG and a portable ZIP, and verifies both packages. The first
packaging run installs pinned Python 3.9+ tools in `.build/dmg-tools`; see the
[installer design and build guide](Brand/Installer/README.md).

## Documentation

- Browse app captures and setup notes in the [feature gallery](https://h0777.github.io/Notchest/#features).
- [Setup guide](https://h0777.github.io/Notchest/guide.html) · [الدليل العربي](https://h0777.github.io/Notchest/guide-ar.html).
- [Roadmap](ROADMAP.md) · [Feature status](FEATURES.md).
- [Changelog](CHANGELOG.md) · [Brand assets](Brand/README.md) · [Screenshot provenance](Brand/GALLERY.md).

## Contribute

Ideas, focused fixes, and reproducible bug reports are welcome. Include your
macOS version, display setup, and steps to reproduce. Please check the
[roadmap](ROADMAP.md) before starting a larger integration.

## Privacy and license

Local tools work without an account. Optional services connect when requested
or configured. Clipboard history is in memory and cleared on quit; stock API
keys are stored in Keychain. Camera, automation, calendar, and accessibility
features follow macOS permissions.

MIT — [LICENSE](LICENSE). SwiftTerm retains its [upstream MIT license](THIRD_PARTY_NOTICES.md).
