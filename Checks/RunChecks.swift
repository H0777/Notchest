import Foundation

private final class UsageCheckService: @unchecked Sendable {
    private let lock = NSLock()
    private var scans = 0
    private var lives = 0
    private var scanFailure = false
    private var liveFailure = false
    var scanCount: Int { lock.withLock { scans } }
    var liveCount: Int { lock.withLock { lives } }
    var failScan: Bool {
        get { lock.withLock { scanFailure } }
        set { lock.withLock { scanFailure = newValue } }
    }
    var failLive: Bool {
        get { lock.withLock { liveFailure } }
        set { lock.withLock { liveFailure = newValue } }
    }
    func scan(_ provider: AIProvider, directory: URL) -> UsageSnapshot {
        let (number, failure) = lock.withLock { scans += 1; return (scans, scanFailure) }
        // Keep the first result in flight while the test switches providers.
        if number == 1 { Thread.sleep(forTimeInterval: 0.15) }
        var snapshot = UsageSnapshot()
        if failure { snapshot.unreadableFiles = 1; return snapshot }
        snapshot.fileCount = 1; snapshot.scannedAt = Date()
        snapshot.today.input = directory.path == "/fixture-new" ? 333 : provider == .codex ? 111 : 222
        return snapshot
    }
    func live() throws -> CodexLiveSnapshot {
        let failure = lock.withLock { lives += 1; return liveFailure }
        if failure { throw CodexLiveError.timeout }
        return CodexLiveSnapshot(primary: UsageWindow(usedPercent: 25, minutes: 300, resetsAt: nil), secondary: nil, lifetimeTokens: nil, fetchedAt: Date())
    }
}

@main
struct RunChecks {
    @MainActor static func main() async throws {
        var count = 0
        func check(_ name: String, _ body: () throws -> Void) rethrows {
            try body()
            count += 1
            print("PASS: \(name)")
        }
        func expect(_ condition: @autoclosure () throws -> Bool) throws {
            let value = try condition()
            precondition(value)
        }
        func waitFor(_ condition: @MainActor () -> Bool) async throws {
            let deadline = Date().addingTimeInterval(3)
            while !condition() {
                guard Date() < deadline else { throw CocoaError(.executableRuntimeMismatch) }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        check("Workspace presets keep a visible card and constrain background opacity") {
            var prefs = WorkspacePreferences()
            prefs.cards = [.usage, .usage, .focus]
            precondition(prefs.validated().cards == [.usage, .focus])
            prefs.cards = [.focus]; prefs.setVisible(.focus, false)
            precondition(prefs.cards == [.focus])
            prefs.setVisible(.notes, true); prefs.move(.notes, by: -1)
            precondition(prefs.cards == [.notes, .focus])
            prefs.backgroundOpacity = .nan
            precondition(prefs.validated().backgroundOpacity == 0.62)
            prefs.backgroundOpacity = 9
            precondition(prefs.validated().backgroundOpacity == 0.75)
        }
        check("Setup completion and workspace changes survive relaunch without resetting dimensions") {
            let suite = "dev.notchest.workspace.\(UUID())"
            let store = UserDefaults(suiteName: suite)!
            defer { store.removePersistentDomain(forName: suite) }
            let first = AppModel(defaults: store, startServices: false)
            precondition(!first.setupCompleted)
            first.workspace.cards = WorkspacePreset.focus.cards
            first.workspace.backgroundOpacity = 0.35
            first.islandPreferences.expandedWidth = 900
            first.finishSetup()
            let restored = AppModel(defaults: store, startServices: false)
            precondition(restored.setupCompleted && restored.workspace.cards == WorkspacePreset.focus.cards)
            precondition(restored.workspace.backgroundOpacity == 0.35 && restored.islandPreferences.expandedWidth == 900)
            first.shutdown(); restored.shutdown()
        }
        try check("Release checks compare numeric versions and reject untrusted or preview release pages") {
            precondition(ReleaseVersion("v0.10.0")! > ReleaseVersion("0.9.9")!)
            precondition(ReleaseVersion("0.7.0-beta") == nil && ReleaseVersion("0.7") == nil)
            func data(_ page: String, preview: Bool = false) throws -> Data {
                try JSONSerialization.data(withJSONObject: ["tag_name": "v0.7.0", "html_url": page, "draft": false, "prerelease": preview])
            }
            let valid = try AvailableRelease.parse(data("https://github.com/H0777/Notchest/releases/tag/v0.7.0"))
            precondition(valid.version == "0.7.0")
            for page in ["https://github.com.evil.example/H0777/Notchest/releases/tag/v0.7.0", "https://github.com/another/repo/releases/tag/v0.7.0"] {
                do { _ = try AvailableRelease.parse(data(page)); preconditionFailure("Untrusted release accepted") } catch {}
            }
            do { _ = try AvailableRelease.parse(data("https://github.com/H0777/Notchest/releases/tag/v0.7.0", preview: true)); preconditionFailure("Preview accepted as stable") } catch {}
        }
        try check("Agent hooks expose metadata only and never return an approval decision") {
            let input: [String: Any] = ["hook_event_name": "PermissionRequest", "session_id": "private-session", "cwd": "/tmp/Example", "prompt": "private-prompt", "tool_input": ["command": "private-command"], "last_assistant_message": "private-answer"]
            let payload = HookPayload.make(input, provider: "codex")!
            precondition(payload["state"] as? String == "waiting" && payload["project"] as? String == "Example")
            let text = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
            precondition(!text.contains("private-") && !text.contains("decision") && !text.contains("/tmp"))
            precondition(HookPayload.make(input, provider: "unsupported") == nil)
            var stopped = input; stopped["hook_event_name"] = "Stop"
            precondition(HookPayload.make(stopped, provider: "claude")?["state"] as? String == "success")
        }
        try check("Hook installation preserves user settings, backs up privately, removes only its own hooks") {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("notchest-hooks-\(UUID())")
            defer { try? FileManager.default.removeItem(at: folder) }
            let file = folder.appendingPathComponent("settings.json")
            let original = Data("{\"theme\":\"dark\",\"hooks\":{\"Stop\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"other-hook\"}]}]}}".utf8)
            try PrivateFile.write(original, to: file)
            let helper = URL(fileURLWithPath: "/Applications/Preview's.app/Contents/MacOS/NotchestCommand")
            let backup = try HookInstaller.install(.claude, helper: helper, configuration: file)!
            try expect(try Data(contentsOf: backup) == original)
            let installed = try Data(contentsOf: file)
            let root = try JSONSerialization.jsonObject(with: installed) as! [String: Any]
            precondition(root["theme"] as? String == "dark")
            precondition(String(decoding: installed, as: UTF8.self).contains("other-hook"))
            try expect(try HookInstaller.install(.claude, helper: helper, configuration: file) == nil)
            let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as! NSNumber
            precondition(mode.intValue & 0o077 == 0)
            try HookInstaller.install(.claude, helper: helper, configuration: file, remove: true)
            let removed = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            precondition(removed.contains("other-hook") && !removed.contains("--activity-hook"))
            let invalid = Data("invalid settings".utf8)
            try PrivateFile.write(invalid, to: file)
            do { try HookInstaller.install(.codex, helper: helper, configuration: file); preconditionFailure("Invalid settings overwritten") } catch {}
            try expect(try Data(contentsOf: file) == invalid)
        }
        check("Usage alerts fire once per threshold and reset window, and ignore expired snapshots") {
            var policy = UsageAlertPolicy()
            let now = Date(), reset = Date().addingTimeInterval(3600)
            func window(_ percent: Double, _ reset: Date) -> UsageWindow { UsageWindow(usedPercent: percent, minutes: 300, resetsAt: reset) }
            precondition(policy.evaluate([window(79, reset)], at: now).isEmpty)
            precondition(policy.evaluate([window(82, reset)], at: now).count == 1)
            precondition(policy.evaluate([window(84, reset)], at: now).isEmpty)
            precondition(policy.evaluate([window(96, reset)], at: now).count == 1)
            precondition(policy.evaluate([window(99, reset)], at: now).isEmpty)
            precondition(policy.evaluate([window(99, now.addingTimeInterval(-1))], at: now).isEmpty)
            precondition(policy.evaluate([window(99, reset.addingTimeInterval(3600))], at: now).count == 1)
        }
        try check("Project workflow parsing handles unfinished results and excludes unsafe links") {
            let base: [String: Any] = ["databaseId": 123, "name": "Build", "displayTitle": "Check change", "status": "in_progress", "conclusion": NSNull(), "headBranch": "main", "url": "https://github.com/H0777/Notchest/actions/runs/123"]
            let runs = try ProjectRun.parse(JSONSerialization.data(withJSONObject: [base]))
            precondition(runs.count == 1 && runs[0].activityState == "running")
            var done = base; done["status"] = "completed"; done["conclusion"] = "failure"
            try expect(try ProjectRun.parse(JSONSerialization.data(withJSONObject: [done]))[0].activityState == "failure")
            done["url"] = "javascript:alert(1)"
            try expect(try ProjectRun.parse(JSONSerialization.data(withJSONObject: [done])).isEmpty)
        }
        let start = Date(timeIntervalSince1970: 1_000)
        check("Timer uses elapsed wall time, including missed ticks") {
            var clock = FocusClock()
            clock.start(at: start)
            precondition(clock.remaining(at: start.addingTimeInterval(600)) == 900)
            precondition(clock.remaining(at: start.addingTimeInterval(1600)) == 0)
        }
        check("Pause and resume preserve remaining duration") {
            var clock = FocusClock()
            clock.start(at: start)
            clock.pause(at: start.addingTimeInterval(120))
            precondition(clock.remaining(at: start.addingTimeInterval(10000)) == 1380)
            clock.start(at: start.addingTimeInterval(10000))
            precondition(clock.remaining(at: start.addingTimeInterval(10060)) == 1320)
        }
        try check("A restored deadline completes exactly once") {
            var clock = FocusClock()
            clock.start(at: start)
            var restored = try JSONDecoder().decode(FocusClock.self, from: JSONEncoder().encode(clock))
            precondition(!restored.finishIfNeeded(at: start.addingTimeInterval(1499)))
            precondition(restored.finishIfNeeded(at: start.addingTimeInterval(1500)))
            precondition(!restored.finishIfNeeded(at: start.addingTimeInterval(1600)))
        }
        check("Reset cancels the old deadline") {
            var clock = FocusClock()
            clock.start(at: start)
            clock.reset(minutes: 5)
            precondition(!clock.isRunning && clock.duration == 300 && clock.pausedRemaining == 300)
        }
        check("A completed timer restarts at full duration") {
            var clock = FocusClock()
            clock.start(at: start)
            clock.finishIfNeeded(at: start.addingTimeInterval(1500))
            clock.start(at: start.addingTimeInterval(2000))
            precondition(clock.remaining(at: start.addingTimeInterval(2000)) == 1500)
        }
        check("Clipboard skips confidential, transient and generated content") {
            for type in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword"] {
                precondition(!AppModel.mayRecordClipboard(types: ["public.utf8-plain-text", type]))
            }
            precondition(AppModel.mayRecordClipboard(types: ["public.utf8-plain-text"]))
        }
        check("Notes, language and running timer survive model relaunch") {
            let suite = "dev.notchest.checks.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let first = AppModel(defaults: defaults, startServices: false)
            precondition(!first.clipboardEnabled)
            first.note = "فكرة تجريبية"
            first.arabic = false
            first.resetTimer(minutes: 50)
            first.toggleTimer()
            first.shutdown()
            let second = AppModel(defaults: defaults, startServices: false)
            precondition(second.note == "فكرة تجريبية" && !second.arabic)
            precondition(second.clock.isRunning && second.clock.duration == 3000)
            second.shutdown()
        }
        try check("File shelf bookmarks survive save and resolve to the original file") {
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("notchest-check-\(UUID().uuidString).txt")
            try "A file shelf check".write(to: temp, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: temp) }
            let suite = "dev.notchest.checks.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let first = AppModel(defaults: defaults, startServices: false)
            first.addFiles([temp, temp])
            precondition(first.shelf.count == 1)
            let second = AppModel(defaults: defaults, startServices: false)
            precondition(second.shelf.count == 1)
            precondition(second.shelf[0].url.standardizedFileURL.path == temp.standardizedFileURL.path)
            second.removeFile(second.shelf[0])
            precondition(FileManager.default.fileExists(atPath: temp.path))
        }
        try check("Codex totals are deltas, duplicate events and forked logs are not double-counted") {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("notchest-usage-\(UUID())")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let day = Calendar.current.startOfDay(for: Date())
            let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            func event(_ date: Date, input: Int, cached: Int, output: Int) -> [String: Any] {
                ["timestamp": formatter.string(from: date), "type": "event_msg", "payload": ["type": "token_count", "info": ["total_token_usage": ["input_tokens": input, "cached_input_tokens": cached, "output_tokens": output]]]]
            }
            let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: day)!
            let events = [event(yesterday, input: 100, cached: 40, output: 10), event(day.addingTimeInterval(60), input: 180, cached: 100, output: 30), event(day.addingTimeInterval(90), input: 180, cached: 100, output: 30)]
            let bytes = try events.map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }.joined(separator: "\n")
            try bytes.write(to: root.appendingPathComponent("one.jsonl"), atomically: true, encoding: .utf8)
            try bytes.write(to: root.appendingPathComponent("fork.jsonl"), atomically: true, encoding: .utf8)
            let snapshot = UsageReader.scan(provider: .codex, directory: root, now: day.addingTimeInterval(43_200))
            precondition(snapshot.today == TokenTally(input: 80, cached: 60, output: 20))
            precondition(snapshot.week.total == 210 && snapshot.eventCount == 2)
            let cachedSnapshot = UsageReader.scan(provider: .codex, directory: root, now: day.addingTimeInterval(43_201))
            precondition(cachedSnapshot.today == snapshot.today && cachedSnapshot.week == snapshot.week)
        }
        try check("Claude streaming snapshots keep the largest usage for a message") {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("notchest-claude-\(UUID())")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let now = Date()
            let stamp = ISO8601DateFormatter().string(from: now)
            let rows: [[String: Any]] = [2, 5].map { output in
                ["timestamp": stamp, "type": "assistant", "message": ["id": "test-message", "usage": ["input_tokens": 1, "cache_read_input_tokens": 10, "output_tokens": output]]]
            }
            let bytes = try rows.map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }.joined(separator: "\n")
            try bytes.write(to: root.appendingPathComponent("test.jsonl"), atomically: true, encoding: .utf8)
            let snapshot = UsageReader.scan(provider: .claude, directory: root, now: now)
            precondition(snapshot.today == TokenTally(input: 11, cached: 10, output: 5))
            precondition(snapshot.eventCount == 1 && snapshot.primary == nil)
        }
        try check("Growing logs read only appended bytes and retry an incomplete final record") {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("notchest-append-\(UUID())")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let file = root.appendingPathComponent("active.jsonl")
            let now = Date()
            func row(_ tokens: Int) throws -> Data {
                try JSONSerialization.data(withJSONObject: ["timestamp": ISO8601DateFormatter().string(from: now), "type": "event_msg", "payload": ["type": "token_count", "info": ["total_token_usage": ["input_tokens": tokens, "output_tokens": 10]]]])
            }
            try (Data((String(repeating: " ", count: 10_000) + "\n").utf8) + row(100) + Data([10])).write(to: file)
            let first = UsageReader.scan(provider: .codex, directory: root, now: now)
            precondition(first.today.total == 110 && first.bytesRead > 10_000)
            precondition(UsageReader.scan(provider: .codex, directory: root, now: now).bytesRead == 0)
            let next = try row(180)
            let split = next.count / 2
            let writer = try FileHandle(forWritingTo: file)
            defer { try? writer.close() }
            try writer.seekToEnd()
            try writer.write(contentsOf: next.prefix(split))
            let partial = UsageReader.scan(provider: .codex, directory: root, now: now)
            precondition(partial.today.total == 110 && partial.bytesRead == split)
            try writer.write(contentsOf: next.suffix(from: split) + Data([10]))
            let complete = UsageReader.scan(provider: .codex, directory: root, now: now)
            precondition(complete.today.total == 190 && complete.eventCount == 2)
            precondition(complete.bytesRead == next.count + 1 && complete.lastEventAt != nil)
        }
        try check("Truncated and atomically replaced logs rebuild their token baseline") {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("notchest-replace-\(UUID())")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let file = root.appendingPathComponent("active.jsonl")
            let now = Date()
            func data(_ input: Int) throws -> Data {
                try JSONSerialization.data(withJSONObject: ["timestamp": ISO8601DateFormatter().string(from: now), "type": "assistant", "message": ["id": "message", "usage": ["input_tokens": input]]])
            }
            try data(9999).write(to: file)
            precondition(UsageReader.scan(provider: .claude, directory: root, now: now).today.total == 9999)
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: 0); try handle.write(contentsOf: data(1)); try handle.close()
            precondition(UsageReader.scan(provider: .claude, directory: root, now: now).today.total == 1)
            try data(22222).write(to: file, options: .atomic)
            precondition(UsageReader.scan(provider: .claude, directory: root, now: now).today.total == 22222)
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
            let rolled = UsageReader.scan(provider: .claude, directory: root, now: tomorrow)
            precondition(rolled.today.total == 0 && rolled.week.total == 22222)
        }
        try check("Oversized transcript records stay bounded and do not hide later usage") {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("notchest-large-\(UUID())")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            let file = root.appendingPathComponent("large.jsonl")
            let now = Date()
            try Data(repeating: 32, count: 8 * 1024 * 1024 + 1).write(to: file)
            let initial = UsageReader.scan(provider: .claude, directory: root, now: now)
            precondition(initial.partial && initial.today.total == 0)
            let writer = try FileHandle(forWritingTo: file)
            try writer.seekToEnd()
            let record = try JSONSerialization.data(withJSONObject: ["timestamp": ISO8601DateFormatter().string(from: now), "type": "assistant", "message": ["id": "message", "usage": ["input_tokens": 12]]])
            try writer.write(contentsOf: Data([10]) + record + Data([10])); try writer.close()
            let recovered = UsageReader.scan(provider: .claude, directory: root, now: now)
            precondition(recovered.partial && recovered.today.total == 12 && recovered.bytesRead == record.count + 2)
        }
        check("Live refresh retries back off and success restores the one-minute cadence") {
            var schedule = UsageRefreshSchedule()
            let now = Date()
            for delay in [30.0, 60, 120, 240, 300, 300] {
                schedule.failed(at: now)
                precondition(schedule.nextAttempt.timeIntervalSince(now) == delay)
            }
            schedule.succeeded(at: now)
            precondition(schedule.failures == 0 && schedule.nextAttempt.timeIntervalSince(now) == 60)
        }
        check("The compact island uses fresh live limits and hides expired or stale percentages") {
            let suite = "dev.notchest.compact-usage.\(UUID())"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            defaults.set(true, forKey: "aiLiveAutoRefresh")
            let model = DeveloperModel(defaults: defaults)
            let now = Date()
            model.usage.primary = UsageWindow(usedPercent: 90, minutes: 300, resetsAt: now.addingTimeInterval(500))
            model.usage.observedAt = now
            model.liveCodex = CodexLiveSnapshot(primary: UsageWindow(usedPercent: 25, minutes: 300, resetsAt: now.addingTimeInterval(500)), secondary: nil, lifetimeTokens: nil, fetchedAt: now)
            precondition(model.compactUsageWindow(at: now)?.usedPercent == 25)
            precondition(model.compactUsageWindow(at: now.addingTimeInterval(121)) == nil)
            model.liveAutoRefreshEnabled = false
            precondition(model.compactUsageWindow(at: now)?.usedPercent == 90)
            precondition(model.compactUsageWindow(at: now.addingTimeInterval(501)) == nil)
            model.stop()
        }
        do {
            let suite = "dev.notchest.usage-race.\(UUID())"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let service = UsageCheckService()
            let model = DeveloperModel(defaults: defaults, scanUsage: { service.scan($0, directory: $1) }, fetchLive: { try service.live() })
            defer { model.stop() }
            model.refreshUsage()
            try await waitFor { service.scanCount > 0 }
            model.changeProvider(.claude)
            try await waitFor { !model.refreshing }
            precondition(model.usage.today.total == 222)
            try await Task.sleep(nanoseconds: 200_000_000)
            precondition(model.usage.today.total == 222)
            model.setUsageDirectory(URL(fileURLWithPath: "/fixture-new"))
            try await waitFor { !model.refreshing }
            precondition(model.usage.today.total == 333)
            model.refreshUsage(); model.trackingEnabled = false; model.trackingEnabled = true
            try await waitFor { !model.refreshing }
            precondition(model.usage.today.total == 333)
            service.failScan = true
            model.refreshUsage()
            try await waitFor { !model.refreshing }
            precondition(model.usage.today.total == 333 && model.localReadFailed)
            let lastGood = model.localStatus[.claude]?.succeededAt
            model.changeProvider(.codex)
            model.changeProvider(.claude)
            precondition(model.localReadFailed && model.localStatus[.claude]?.showingPrevious == true)
            precondition(lastGood != nil && model.localStatus[.claude]?.succeededAt == lastGood)
            service.failScan = false
            model.resumeUsageUpdates()
            try await waitFor { !model.refreshing }
            check("Provider-specific failures survive switching and clear after wake and recovery") {
                precondition(!model.localReadFailed && model.usage.today.total == 333)
                precondition(model.localStatus[.claude]?.showingPrevious == false)
                precondition(model.usageByProvider[.codex]?.today.total == 111)
            }
            model.changeProvider(.codex)
            model.trackingEnabled = false
            precondition(model.localStatus.isEmpty)
            precondition(service.liveCount == 0 && !model.liveAutoRefreshEnabled)
            model.liveAutoRefreshEnabled = true
            try await waitFor { !model.liveCodexLoading }
            precondition(model.liveCodex?.primary?.usedPercent == 25 && service.liveCount == 1)
            model.refreshAutomatically()
            precondition(!model.liveCodexLoading && service.liveCount == 1)
            service.failLive = true
            model.refreshAutomatically(at: Date().addingTimeInterval(61))
            try await waitFor { !model.liveCodexLoading }
            precondition(model.liveCodex?.primary?.usedPercent == 25 && model.liveCodexError != nil)
            service.failLive = false
            model.refreshAllUsage()
            try await waitFor { !model.liveCodexLoading }
            precondition(model.liveCodexError == nil)
            model.liveAutoRefreshEnabled = false
            let liveCount = service.liveCount
            model.refreshAutomatically(at: .distantFuture)
            precondition(service.liveCount == liveCount)
            count += 1; print("PASS: Provider/folder changes reject stale scans; live refresh is opt-in, scheduled, recoverable and independent")
            let pending = DeveloperModel(defaults: defaults, scanUsage: { _, _ in UsageSnapshot() }, fetchLive: {
                Thread.sleep(forTimeInterval: 0.15)
                return try service.live()
            })
            pending.refreshLiveCodex()
            pending.stop()
            try await Task.sleep(nanoseconds: 200_000_000)
            precondition(!pending.liveCodexLoading && pending.liveCodex == nil)
            let restored = DeveloperModel(defaults: defaults)
            precondition(!restored.liveAutoRefreshEnabled && !restored.trackingEnabled)
            restored.stop()
            count += 1; print("PASS: Stopping rejects in-flight live results and tracking preferences survive relaunch")
        }
        check("Missing limits stay unknown rather than reporting zero") {
            precondition(UsageReader.parseWindow(NSNull()) == nil)
            precondition(UsageReader.parseWindow(["window_minutes": 300]) == nil)
            let window = UsageReader.parseWindow(["used_percent": 24.0, "window_minutes": 300, "resets_at": 1_800_000_000])!
            precondition(window.usedPercent == 24 && window.minutes == 300 && window.resetsAt != nil)
            let snapshot = UsageReader.scan(provider: .codex, directory: URL(fileURLWithPath: "/notchest-missing-\(UUID())"))
            precondition(snapshot.missingDirectory && snapshot.primary == nil)
        }
        try check("JSON formatting preserves values and rejects invalid JSON") {
            let formatted = try DeveloperModel.transform("JSON", text: "{\"b\":2,\"a\":1}")
            precondition(formatted.contains("\"a\" : 1"))
            try expect(try DeveloperModel.transform("Minify", text: formatted) == "{\"a\":1,\"b\":2}")
            do { _ = try DeveloperModel.transform("JSON", text: "{broken}"); preconditionFailure("Invalid JSON accepted") } catch {}
        }
        try check("Base64 and URL transformations round-trip Arabic and Unicode") {
            let text = "Notchest + Swift 🟢"
            let base64 = try DeveloperModel.transform("Base64 ↑", text: text)
            try expect(try DeveloperModel.transform("Base64 ↓", text: base64) == text)
            let encoded = try DeveloperModel.transform("URL ↑", text: text)
            try expect(try DeveloperModel.transform("URL ↓", text: encoded) == text)
        }
        try check("SHA-256 matches a published known-value vector") {
            try expect(try DeveloperModel.transform("SHA-256", text: "abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        }
        try check("Epoch and regex tools handle valid and invalid input") {
            try expect(try DeveloperModel.transform("Epoch", text: "0") == "1970-01-01T00:00:00Z")
            try expect(try DeveloperModel.transform("Regex", text: "Swift 13 and 27", pattern: "[0-9]+", arabicUI: false) == "13\n27\n\n2 matches")
            do { _ = try DeveloperModel.transform("Regex", text: "x", pattern: "["); preconditionFailure("Invalid regex accepted") } catch {}
        }
        try check("Developer summaries follow the selected interface language") {
            let arabic = try DeveloperModel.transform("Regex", text: "Swift 13 and 27", pattern: "[0-9]+", arabicUI: true)
            precondition(arabic == "13\n27\n\nعدد المطابقات: 2")
            let count = try DeveloperModel.transform("Count", text: "one two", arabicUI: true)
            precondition(count.contains("الكلمات: 2") && !count.contains("Words"))
            let english = try DeveloperModel.transform("Count", text: "one two", arabicUI: false)
            precondition(english.contains("Words: 2") && !ServiceText.containsArabicLetters(english))
        }
        try check("GitHub CLI is found outside the minimal Finder launch PATH") {
            let home = FileManager.default.temporaryDirectory.appendingPathComponent("notchest-cli-\(UUID())")
            defer { try? FileManager.default.removeItem(at: home) }
            let local = home.appendingPathComponent(".local/bin/gh")
            try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: local)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: local.path)
            precondition(DeveloperModel.githubExecutable(environment: ["PATH": "/usr/bin:/bin"], homeDirectory: home) == local)
            let preferred = home.appendingPathComponent("preferred/gh")
            try FileManager.default.createDirectory(at: preferred.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: local, to: preferred)
            precondition(DeveloperModel.githubExecutable(environment: ["PATH": preferred.deletingLastPathComponent().path], homeDirectory: home) == preferred)
        }
        try check("Calculator respects precedence, parentheses and unary minus") {
            try expect(try Arithmetic.evaluate("(12 + 8) × 3") == 60)
            try expect(try Arithmetic.evaluate("-2 + 4 * 3") == 10)
            try expect(try Arithmetic.evaluate("10 % 3") == 1)
        }
        check("Calculator rejects division by zero and executable expressions") {
            for input in ["1/0", "2 +", "random()", "1; exit", "(1+2"] {
                do { _ = try Arithmetic.evaluate(input); preconditionFailure("Invalid expression accepted: \(input)") } catch {}
            }
        }
        try check("Git reader reports an actual repository and its untracked files") {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("notchest-git-\(UUID())")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }
            _ = DeveloperModel.capture(executable: "/usr/bin/git", arguments: ["init", "-q", root.path])
            try "Notchest".write(to: root.appendingPathComponent("check.txt"), atomically: true, encoding: .utf8)
            let status = DeveloperModel.capture(executable: "/usr/bin/git", arguments: ["-C", root.path, "status", "--short", "--branch"])
            precondition(status.contains("##") && status.contains("?? check.txt"))
        }
        check("Hover opening requires a fresh uninterrupted dwell and respects the preference") {
            var policy = IslandPointerPolicy()
            func hover(_ inside: Bool, at time: TimeInterval, enabled: Bool = true) -> IslandPointerPolicy.Action? {
                policy.evaluate(expanded: false, inside: inside, hoverEnabled: enabled, holdOpen: false, now: time)
            }
            precondition(hover(true, at: 0, enabled: false) == nil)
            precondition(hover(true, at: 1, enabled: false) == nil)
            precondition(hover(false, at: 2) == nil)
            precondition(hover(true, at: 3) == nil)
            precondition(hover(false, at: 3.1) == nil)
            precondition(hover(true, at: 3.2) == nil)
            precondition(hover(true, at: 3.3) == nil)
            precondition(hover(true, at: 3.5) == .open)
        }
        check("Closing underneath the pointer stays collapsed until the pointer leaves and re-enters") {
            var policy = IslandPointerPolicy()
            func hover(_ inside: Bool, at time: TimeInterval) -> IslandPointerPolicy.Action? {
                policy.evaluate(expanded: false, inside: inside, hoverEnabled: true, holdOpen: false, now: time)
            }
            policy.transitioned(expanded: false, inside: true, now: 0)
            precondition(policy.needsCompactTracking)
            precondition(hover(true, at: 1) == nil)
            precondition(hover(false, at: 2) == nil)
            precondition(hover(true, at: 3) == nil)
            precondition(hover(true, at: 3.3) == .open)
            policy.transitioned(expanded: false, inside: false, now: 4)
            precondition(hover(false, at: 5) == nil && !policy.needsCompactTracking)
        }
        check("Returning to the expanded island cancels the pending close") {
            var policy = IslandPointerPolicy()
            func hover(_ inside: Bool, at time: TimeInterval) -> IslandPointerPolicy.Action? {
                policy.evaluate(expanded: true, inside: inside, hoverEnabled: true, holdOpen: false, now: time)
            }
            policy.transitioned(expanded: true, inside: true, now: 0)
            precondition(hover(false, at: 1) == nil)
            precondition(hover(true, at: 1.3) == nil)
            precondition(hover(false, at: 2) == nil)
            precondition(hover(false, at: 2.3) == nil)
            precondition(hover(false, at: 2.8) == .close)
        }
        check("Releasing a hold outside the island schedules a fresh close without another exit") {
            var policy = IslandPointerPolicy()
            func outside(_ time: TimeInterval, held: Bool = false) -> IslandPointerPolicy.Action? {
                policy.evaluate(expanded: true, inside: false, hoverEnabled: false, holdOpen: held, now: time)
            }
            policy.transitioned(expanded: true, inside: true, now: 0)
            precondition(outside(1) == nil)
            precondition(outside(1.2, held: true) == nil)
            precondition(outside(6, held: true) == nil)
            precondition(outside(7) == nil)
            precondition(outside(7.8) == .close)
        }
        check("Editor focus alone cannot block auto-close, and typing only gives a short grace period") {
            var policy = IslandPointerPolicy()
            func outside(_ now: TimeInterval, focused: Bool = true) -> IslandPointerPolicy.Action? {
                policy.evaluate(expanded: true, inside: false, hoverEnabled: true, holdOpen: false,
                                editorFocused: focused, now: now)
            }
            policy.transitioned(expanded: true, inside: true, now: 0)
            precondition(outside(1) == nil)
            precondition(outside(1.7) == .close)

            policy.transitioned(expanded: true, inside: true, now: 2)
            policy.receivedEditorKey(at: 3)
            precondition(outside(3) == nil)
            precondition(policy.nextCheck(editorFocused: true) == 5.5)
            policy.receivedEditorKey(at: 4)
            precondition(outside(5.5) == nil)
            precondition(policy.nextCheck(editorFocused: true) == 6.5)
            precondition(outside(6.5) == .close)

            policy.transitioned(expanded: true, inside: true, now: 8)
            policy.receivedEditorKey(at: 9)
            precondition(outside(9) == nil)
            precondition(outside(9.7, focused: false) == .close)
        }
        check("Pointer hit testing follows the notch outline on an offset display") {
            let frame = CGRect(x: -350, y: 180, width: 758, height: 544)
            precondition(IslandOutline.contains(CGPoint(x: frame.midX, y: frame.midY), in: frame, radius: 30))
            precondition(IslandOutline.contains(CGPoint(x: frame.minX + 5, y: frame.maxY - 0.1), in: frame, radius: 30))
            precondition(!IslandOutline.contains(CGPoint(x: frame.minX + 5, y: frame.midY), in: frame, radius: 30))
            precondition(!IslandOutline.contains(CGPoint(x: frame.minX + 19, y: frame.minY + 2), in: frame, radius: 30))
        }
        check("Opening outside the island allows time to reach it and closes without a hover exit") {
            var policy = IslandPointerPolicy()
            policy.transitioned(expanded: true, inside: false, now: 0)
            func outside(_ time: TimeInterval) -> IslandPointerPolicy.Action? {
                policy.evaluate(expanded: true, inside: false, hoverEnabled: false, holdOpen: false, now: time)
            }
            precondition(outside(0) == nil)
            precondition(outside(0.8) == nil)
            precondition(outside(3.1) == .close)
        }
        check("Collapsed island respects the physical notch and top inset") {
            let display = IslandDisplay(frame: CGRect(x: 100, y: 200, width: 1440, height: 900), visibleFrame: CGRect(x: 100, y: 240, width: 1440, height: 830), notchWidth: 179, safeTop: 32)
            var preferences = IslandPreferences()
            preferences.compactWidth = 200
            preferences.compactHeight = 34
            let frame = display.windowFrame(preferences: preferences, expanded: false)
            precondition(frame.width >= display.notchWidth + 120 && frame.height >= 35)
            precondition(frame.midX == display.frame.midX && frame.maxY == display.frame.maxY)
        }
        check("Island dimensions fit small and external displays") {
            let display = IslandDisplay(frame: CGRect(x: -720, y: 0, width: 720, height: 650), visibleFrame: CGRect(x: -720, y: 30, width: 720, height: 590), notchWidth: 120, safeTop: 0)
            var preferences = IslandPreferences()
            preferences.expandedWidth = 1200; preferences.expandedHeight = 900
            preferences.compactWidth = 600; preferences.compactHeight = 100
            let compact = display.windowFrame(preferences: preferences, expanded: false)
            let expanded = display.windowFrame(preferences: preferences, expanded: true)
            precondition(expanded.width <= display.frame.width && expanded.height <= display.frame.height)
            precondition(expanded.width >= compact.width && expanded.height > compact.height)
            precondition(expanded.minX >= display.frame.minX && expanded.maxX <= display.frame.maxX)
            precondition(expanded.maxY == display.frame.maxY)
        }
        check("Invalid dimensions are safely constrained") {
            var preferences = IslandPreferences()
            preferences.compactWidth = .infinity; preferences.compactHeight = -1
            preferences.expandedWidth = 99999; preferences.expandedHeight = .nan
            let safe = preferences.validated()
            precondition(safe.compactWidth == 300 && safe.compactHeight == 34)
            precondition(safe.expandedWidth == 1200 && safe.expandedHeight == 544)
        }
        check("Island dimensions and motion choices survive relaunch") {
            let suite = "dev.notchest.sizing.checks.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let first = AppModel(defaults: defaults, startServices: false)
            first.islandPreferences.compactWidth = 410
            first.islandPreferences.compactHeight = 60
            first.islandPreferences.expandedWidth = 920
            first.islandPreferences.expandedHeight = 680
            first.islandPreferences.motion = .gentle
            first.islandPreferences.motionEnabled = false
            let second = AppModel(defaults: defaults, startServices: false)
            precondition(second.islandPreferences == first.islandPreferences)
            second.islandPreferences.resetDimensions()
            precondition(second.islandPreferences.expandedWidth == 758 && second.islandPreferences.compactHeight == 34)
            precondition(second.islandPreferences.motion == .gentle && !second.islandPreferences.motionEnabled)
        }
        check("Local activity API validates authentication and request framing") {
            let body = Data("{\"id\":\"build\",\"title\":\"Build\",\"state\":\"running\",\"progress\":0.25}".utf8)
            func request(_ authorization: String, extra: String = "") -> Data {
                Data("POST /v1/activity HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: \(authorization)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\n\(extra)\r\n".utf8) + body
            }
            let valid = request("Bearer test-secret")
            if case .incomplete = ActivityHTTP.decode(Data(valid.dropLast()), token: "test-secret") {} else { preconditionFailure("Truncated request accepted") }
            if case .success(let event) = ActivityHTTP.decode(valid, token: "test-secret") { precondition(event.id == "build" && event.progress == 0.25) }
            else { preconditionFailure("Valid request rejected") }
            if case .failure(401) = ActivityHTTP.decode(request("Bearer wrong"), token: "test-secret") {} else { preconditionFailure("Wrong token accepted") }
            if case .failure(400) = ActivityHTTP.decode(request("Bearer test-secret", extra: "Content-Length: 1\r\n"), token: "test-secret") {} else { preconditionFailure("Duplicate length accepted") }
            if case .failure(413) = ActivityHTTP.decode(Data(repeating: 65, count: ActivityHTTP.maxTotal + 1), token: "test-secret") {} else { preconditionFailure("Oversized request accepted") }
        }
        check("Download monitor ignores temporary and hidden filenames") {
            precondition(!SystemMonitor.isFinishedName(".hidden"))
            precondition(!SystemMonitor.isFinishedName("file.part"))
            precondition(!SystemMonitor.isFinishedName("file.CRDOWNLOAD"))
            precondition(SystemMonitor.isFinishedName("report.pdf"))
        }
        try check("Local activity server accepts authenticated requests on loopback repeatedly") {
            let port = UInt16.random(in: 42000...59000)
            let server = LocalActivityServer(token: "test-token", port: port)
            let ready = DispatchSemaphore(value: 0)
            server.onReady = { ready.signal() }
            try server.start()
            defer { server.stop() }
            precondition(ready.wait(timeout: .now() + 5) == .success)
            let url = URL(string: "http://127.0.0.1:\(port)/v1/activity")!
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }
            func send(_ authorization: String) -> Int {
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue(authorization, forHTTPHeaderField: "Authorization")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = Data("{\"title\":\"Test\"}".utf8)
                request.timeoutInterval = 3
                let done = DispatchSemaphore(value: 0)
                final class ResponseBox: @unchecked Sendable { var code = -1 }
                let box = ResponseBox()
                session.dataTask(with: request) { _, response, _ in box.code = (response as? HTTPURLResponse)?.statusCode ?? -1; done.signal() }.resume()
                precondition(done.wait(timeout: .now() + 5) == .success)
                return box.code
            }
            precondition(send("Bearer incorrect") == 401)
            for _ in 0..<20 { precondition(send("Bearer test-token") == 202) }
        }
        check("Timed lyrics parse multiple timestamps and identify the playing line") {
            let lines = LyricsParser.parse("[ar:Example]\n[00:03.50][00:01.25]One\n[00:08.000]Two\n[00:90.00]bad")
            precondition(lines.map(\.time) == [1.25, 3.5, 8])
            precondition(lines.map(\.text) == ["One", "One", "Two"])
            precondition(LyricsParser.currentIndex(lines, position: 0) == nil)
            precondition(LyricsParser.currentIndex(lines, position: 5) == 1)
        }
        try check("Weather responses decode city and actual measurements") {
            let cityData = Data("{\"results\":[{\"id\":123,\"name\":\"Example\",\"country\":\"Country\",\"latitude\":12.5,\"longitude\":20.5}]}".utf8)
            let cities = try JSONDecoder().decode(WeatherSearchResponse.self, from: cityData)
            precondition(cities.results?.first?.label == "Example, Country")
            let weatherData = Data("{\"current\":{\"time\":\"2026-10-27T12:00\",\"temperature_2m\":25.2,\"apparent_temperature\":24.8,\"weather_code\":0,\"wind_speed_10m\":7.0,\"is_day\":1},\"timezone\":\"UTC\"}".utf8)
            let weather = try JSONDecoder().decode(WeatherResponse.self, from: weatherData)
            precondition(weather.current.temperature_2m == 25.2 && WeatherModel.symbol(code: 0, isDay: true) == "sun.max.fill")
        }
        try check("Pull request parser accepts HTTPS links and rejects unsafe schemes") {
            let data = Data("[{\"number\":1,\"title\":\"One\",\"url\":\"https://github.com/a/b/pull/1\",\"isDraft\":false,\"headRefName\":\"branch\"},{\"number\":2,\"title\":\"Two\",\"url\":\"file:///tmp/test\",\"isDraft\":true,\"headRefName\":\"draft\"}]".utf8)
            let pulls = try DeveloperModel.parsePulls(data)
            precondition(pulls.count == 1 && pulls[0].number == 1)
        }
        check("Activity updates replace matching IDs and retain bounded history") {
            let center = ActivityCenter()
            center.record(id: "build", title: "Build", message: "Started", state: "running", progress: 0.1)
            center.record(id: "build", title: "Build", message: "Finished", state: "success", progress: 1)
            precondition(center.activities.count == 1 && center.activities[0].message == "Finished")
            for i in 0..<50 { center.record(id: "\(i)", title: "Event", message: "") }
            precondition(center.activities.count == 40)
        }
        check("Display selection and accent color survive a model relaunch") {
            let suite = "dev.notchest.customization.checks.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let first = AppModel(defaults: defaults, startServices: false)
            first.selectedDisplayID = "42"; first.accentTheme = "purple"
            let restored = AppModel(defaults: defaults, startServices: false)
            precondition(restored.selectedDisplayID == "42" && restored.accentTheme == "purple")
        }
        try check("Stock quote parser requires a real matching dated price") {
            let data = Data("{\"Global Quote\":{\"01. symbol\":\"IBM\",\"05. price\":\"203.1200\",\"07. latest trading day\":\"2026-10-26\",\"10. change percent\":\"1.25%\"}}".utf8)
            let quote = try StockQuote.parse(data, expectedSymbol: "IBM")
            precondition(quote.price == 203.12 && quote.tradingDate == "2026-10-26")
            do { _ = try StockQuote.parse(data, expectedSymbol: "OTHER"); preconditionFailure("Wrong symbol accepted") } catch {}
            do { _ = try StockQuote.parse(Data("{\"Information\":\"limit reached\"}".utf8), expectedSymbol: "IBM"); preconditionFailure("Missing quote accepted") } catch {}
        }
        try check("Live Codex limits use the Codex bucket and preserve missing data") {
            let snapshot = try CodexLiveReader.parse(rateResult: ["rateLimitsByLimitId": ["codex": ["primary": ["usedPercent": 25, "windowDurationMins": 300]]], "rateLimits": ["primary": ["usedPercent": 90]]], usageResult: nil)
            precondition(snapshot.primary?.usedPercent == 25 && snapshot.primary?.minutes == 300)
            precondition(snapshot.secondary == nil && snapshot.lifetimeTokens == nil)
        }
        check("English is the default and the optional Arabic choice survives relaunch") {
            let suite = "dev.notchest.language.checks.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let first = AppModel(defaults: defaults, startServices: false)
            precondition(!first.arabic)
            first.arabic = true
            first.shutdown()
            let second = AppModel(defaults: defaults, startServices: false)
            precondition(second.arabic)
            second.arabic = false
            second.shutdown()
            let third = AppModel(defaults: defaults, startServices: false)
            precondition(!third.arabic)
            third.shutdown()
        }
        check("Notch outline curves inward at the shoulders and preserves the camera area") {
            for (size, radius) in [(CGSize(width: 300, height: 35), CGFloat(17)), (CGSize(width: 758, height: 544), CGFloat(30))] {
                let rect = CGRect(origin: .zero, size: size)
                let path = IslandOutline.path(in: rect, radius: radius)
                precondition(path.boundingBoxOfPath == rect)
                precondition(path.contains(CGPoint(x: size.width / 2, y: 1)))
                precondition(path.contains(CGPoint(x: size.width / 2, y: size.height - 1)))
                precondition(!path.contains(CGPoint(x: 1, y: size.height / 2)))
                precondition(!path.contains(CGPoint(x: size.width - 1, y: size.height / 2)))
                let inset = IslandOutline.path(in: rect, radius: radius, inset: 1)
                precondition(!inset.contains(CGPoint(x: size.width / 2, y: 0.5)))
            }
        }
        check("Service messages resolve to one interface language, never both") {
            let messages: [ServiceText] = [
                StockError.missingKey.text, StockError.invalidKey.text, StockError.noQuote.text, StockError.requestFailed.text,
                CodexLiveError.missing.text, CodexLiveError.failed.text, CodexLiveError.timeout.text, CodexLiveError.invalid.text,
                ServiceText("ملف جديد في التنزيلات", "New file in Downloads"),
                ServiceText("قرص متصل", "Drive connected"),
                ServiceText("تم النسخ", "Copied"),
                ServiceText("ثبّت GitHub CLI وسجّل الدخول إليه", "Install GitHub CLI (gh) and sign in"),
                ServiceText.network(URLError(.notConnectedToInternet)),
                ServiceText.network(URLError(.timedOut)),
            ]
            for message in messages {
                let english = message.resolved(arabicUI: false)
                let arabic = message.resolved(arabicUI: true)
                precondition(!english.isEmpty && !arabic.isEmpty)
                precondition(english != arabic)
                precondition(!ServiceText.containsArabicLetters(english))
            }
            precondition(ServiceText.network(URLError(.notConnectedToInternet)).resolved(arabicUI: false) == "No internet connection")
        }
        check("The language switch propagates to every service model") {
            let suite = "dev.notchest.language.models.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let model = AppModel(defaults: defaults, startServices: false)
            precondition(model.arabic == model.developer.arabicUI)
            model.arabic.toggle()
            let flag = model.arabic
            precondition(model.developer.arabicUI == flag && model.tools.arabicUI == flag && model.monitor.arabicUI == flag && model.weather.arabicUI == flag && model.stocks.arabicUI == flag)
            model.shutdown()
        }
        check("Notification wording resolves to one language and the toggle persists") {
            let suite = "dev.notchest.notifications.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let center = NotchestNotifications(defaults: defaults)
            precondition(!center.enabled)
            for text in [center.focusCompleteText, center.focusBodyText, center.stockAlertText, center.downloadsTitleText, center.volumesTitleText] {
                let english = text.resolved(arabicUI: false)
                let arabic = text.resolved(arabicUI: true)
                precondition(!english.isEmpty && !arabic.isEmpty && english != arabic)
                precondition(!ServiceText.containsArabicLetters(english))
            }
            center.arabicUI = true
            precondition(center.focusCompleteText.resolved(arabicUI: true) == "اكتملت جلسة التركيز")
            center.arabicUI = false
            precondition(center.focusCompleteText.resolved(arabicUI: false) == "Focus session complete")
            center.enabled = true
            let reloaded = NotchestNotifications(defaults: defaults)
            precondition(reloaded.enabled)
        }
        print("\(count) checks passed.")
    }
}
