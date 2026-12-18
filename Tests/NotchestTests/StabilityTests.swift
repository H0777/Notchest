import AppKit
import XCTest
@testable import Notchest

final class StabilityTests: XCTestCase {
    private let suite = "dev.notchest.stability.\(UUID())"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    @MainActor
    func testUnreadableTasksRequireExplicitRecoveryAndRetainOriginal() throws {
        let key = "plannerTasks.v1"
        let good = PlannerModel(defaults: defaults)
        let task = try XCTUnwrap(good.add(title: "مشروع", dueDate: Date(timeIntervalSince1970: 1_800_000_000)))
        let damaged = Data("[{".utf8)
        defaults.set(damaged, forKey: key)
        let model = PlannerModel(defaults: defaults)
        XCTAssertTrue(model.storage.canRestore)
        XCTAssertNil(model.add(title: "Ignored"))
        XCTAssertEqual(defaults.data(forKey: key), damaged)
        model.recover(usingBackup: true)
        XCTAssertEqual(model.tasks, [task])
        XCTAssertTrue(defaults.dictionaryRepresentation().contains { $0.key.hasPrefix(key + ".recovery.") && $0.value as? Data == damaged })
        XCTAssertNotNil(model.add(title: "Next"))
        XCTAssertEqual(PlannerModel(defaults: defaults).tasks.last, task)
        XCTAssertFalse(model.update(id: task.id, title: String(repeating: "ن", count: 301), dueDate: nil))
        XCTAssertEqual(model.tasks.last, task)
    }

    @MainActor
    func testFutureDataAndConcurrentEditsAreNeverSilentlyOverwritten() throws {
        let key = "plannerTasks.v1"
        let model = PlannerModel(defaults: defaults)
        let future = Data(#"[{"id":"11111111-1111-1111-1111-111111111111","title":"Plan","future":true}]"#.utf8)
        defaults.set(future, forKey: key)
        XCTAssertNil(model.add(title: "Ignored"))
        XCTAssertEqual(model.storage.issue, .changed)
        model.reload()
        XCTAssertEqual(model.storage.issue, .unreadable)
        XCTAssertFalse(model.storage.canRestore)
        XCTAssertNil(model.add(title: "Ignored"))
        XCTAssertEqual(defaults.data(forKey: key), future)
        model.recover(usingBackup: false)
        XCTAssertNotNil(model.add(title: "New"))
        XCTAssertEqual(PlannerModel(defaults: defaults).tasks.first?.title, "New")
        XCTAssertTrue(defaults.dictionaryRepresentation().contains { $0.key.hasPrefix(key + ".recovery.") && $0.value as? Data == future })
    }

    @MainActor
    func testBookmarkRecoveryAndRetryPreserveIdentity() throws {
        let key = "projectBookmarks.v1"
        let original = ProjectBookmarks(defaults: defaults)
        try original.save(title: "Docs", address: "example.com/docs")
        let first = try XCTUnwrap(original.items.first)
        let corrupt = Data("[{".utf8)
        defaults.set(corrupt, forKey: key)
        let links = ProjectBookmarks(defaults: defaults)
        XCTAssertThrowsError(try links.save(title: "X", address: "example.org"))
        links.remove(first)
        XCTAssertEqual(defaults.data(forKey: key), corrupt)
        links.recover(usingBackup: true)
        XCTAssertEqual(links.items, [first])
        try links.save(title: "Updated", address: "example.org", editing: first.id)
        XCTAssertEqual(ProjectBookmarks(defaults: defaults).items.first?.id, first.id)
        defaults.set("unexpected type", forKey: key)
        links.reload()
        XCTAssertEqual(links.storage.issue, .unreadable)
        defaults.set(try JSONEncoder().encode([first]), forKey: key)
        links.recover(usingBackup: true)
        XCTAssertEqual(links.items, [first])
        XCTAssertNil(links.storage.issue)
    }

    @MainActor
    func testRecognitionOnlyReplacesUnchangedClipboardOnSuccess() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let tools = NativeTools()
        tools.arabicUI = false
        var messages: [String] = []
        tools.notify = { messages.append($0) }
        board.clearContents()
        XCTAssertTrue(board.setString("Original", forType: .string))
        let start = board.changeCount
        tools.finishRecognition(.failure(CocoaError(.fileReadUnknown)), changeCount: start, pasteboard: board)
        tools.finishRecognition(.success("  \n"), changeCount: start, pasteboard: board)
        XCTAssertEqual(board.string(forType: .string), "Original")
        XCTAssertEqual(board.changeCount, start)
        board.clearContents()
        XCTAssertTrue(board.setString("New", forType: .string))
        tools.finishRecognition(.success("Extracted"), changeCount: start, pasteboard: board)
        XCTAssertEqual(board.string(forType: .string), "New")
        XCTAssertEqual(tools.result, "Extracted")
        tools.finishRecognition(.success("نص"), changeCount: board.changeCount, pasteboard: board)
        XCTAssertEqual(board.string(forType: .string), "نص")
        XCTAssertEqual(messages.filter { $0 == "Copied" }.count, 1)
    }

    @MainActor
    func testOldGitAndPullResultsCannotReplaceNewRequestAfterRoundTrip() async throws {
        let model = DeveloperModel(defaults: defaults)
        let a = URL(fileURLWithPath: "/fixture-a")
        let b = URL(fileURLWithPath: "/fixture-b")
        model.workingDirectory = a
        for pulls in [false, true] {
            model.showingPulls = pulls
            let started = expectation(description: "first request started")
            let release = DispatchSemaphore(value: 0)
            let old = try XCTUnwrap(model.readRepository { _ in
                started.fulfill()
                _ = release.wait(timeout: .now() + 3)
                return pulls ? .failure(ServiceText("قديم", "Old")) : .status("Old")
            })
            await fulfillment(of: [started], timeout: 2)
            model.workingDirectory = b
            model.workingDirectory = a
            XCTAssertFalse(model.gitBusy)
            let current = try XCTUnwrap(model.readRepository { _ in
                pulls ? .pulls([GitHubPull(number: 1, title: "New", url: URL(string: "https://example.com")!, isDraft: false, headRefName: "main")]) : .status("New")
            })
            await current.value
            release.signal()
            await old.value
            XCTAssertFalse(model.gitBusy)
            XCTAssertNil(model.pullError)
            if pulls { XCTAssertEqual(model.pulls.first?.title, "New") }
            else { XCTAssertEqual(model.gitOutput, "New") }
        }
    }

    @MainActor
    func testUpgradeFromV1ArraysAndFailedRemoval() throws {
        let taskKey = "plannerTasks.v1", bookmarkKey = "projectBookmarks.v1"
        let task = Data(#"[{"id":"11111111-1111-1111-1111-111111111111","title":"Legacy","dueDate":120,"completedAt":360}]"#.utf8)
        let bookmark = Data(#"[{"id":"22222222-2222-2222-2222-222222222222","title":"Docs","url":"https://example.org/"}]"#.utf8)
        defaults.set(task, forKey: taskKey)
        defaults.set(bookmark, forKey: bookmarkKey)
        let tasks = PlannerModel(defaults: defaults), links = ProjectBookmarks(defaults: defaults)
        let first = try XCTUnwrap(tasks.tasks.first), link = try XCTUnwrap(links.items.first)
        XCTAssertEqual(first.completedAt, Date(timeIntervalSinceReferenceDate: 360))
        XCTAssertEqual(first.dueDate, Date(timeIntervalSinceReferenceDate: 120))
        XCTAssertEqual(link.url.absoluteString, "https://example.org/")
        XCTAssertEqual(defaults.data(forKey: taskKey), task)
        XCTAssertEqual(defaults.data(forKey: bookmarkKey), bookmark)
        defaults.set(Data("[]".utf8), forKey: taskKey)
        defaults.set(Data("[]".utf8), forKey: bookmarkKey)
        tasks.remove(id: first.id)
        links.remove(link)
        XCTAssertEqual(tasks.storage.issue, .changed)
        XCTAssertEqual(links.storage.issue, .changed)
        XCTAssertEqual(tasks.tasks, [first])
        XCTAssertEqual(links.items, [link])
        tasks.reload()
        links.reload()
        XCTAssertTrue(tasks.tasks.isEmpty)
        XCTAssertTrue(links.items.isEmpty)
    }

    @MainActor
    func testDiagnosticPreviewOmitsPrivateData() throws {
        let app = AppModel(defaults: defaults, startServices: false)
        let secret = "private-" + UUID().uuidString
        app.note = secret
        app.clips = [Clip(text: secret, source: secret)]
        app.developer.workingDirectory = URL(fileURLWithPath: "/" + secret)
        app.developer.command = secret
        app.developer.commandOutput = secret
        XCTAssertNotNil(app.planner.add(title: secret))
        try app.projectBookmarks.save(title: secret, address: "example.org/" + secret)
        app.arabic = true
        let report = app.diagnosticSummary(reduceMotion: true)
        XCTAssertTrue(report.contains("Notchest"))
        XCTAssertTrue(report.contains("· ar"))
        XCTAssertTrue(report.contains("Motion off"))
        XCTAssertFalse(report.contains(secret))
    }

    @MainActor
    func testRepositoryWithoutHistoryAndSwitchingErrorLanguage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = DeveloperModel(defaults: defaults)
        model.workingDirectory = root
        model.arabicUI = false
        let read = try XCTUnwrap(model.readRepository { DeveloperModel.fetchGit(directory: $0) })
        await read.value
        XCTAssertTrue(try XCTUnwrap(model.gitError).contains("Check the repository"))
        model.arabicUI = true
        XCTAssertTrue(try XCTUnwrap(model.gitError).contains("تحقّق"))
        let reply = try ToolProcess.read(URL(fileURLWithPath: "/usr/bin/git"), ["init", "-q"], directory: root)
        XCTAssertEqual(reply.status, 0)
        try Data().write(to: root.appendingPathComponent("sample.swift"))
        let retry = try XCTUnwrap(model.readRepository { DeveloperModel.fetchGit(directory: $0) })
        await retry.value
        XCTAssertNil(model.gitError)
        XCTAssertTrue(model.gitOutput.contains("sample.swift"))
    }

    func testOversizedCountersAndCommandOutputStayBounded() throws {
        let limit = TokenTally(input: .max, cached: .max, output: .max)
        XCTAssertEqual(limit.total, Int.max)
        XCTAssertEqual(limit + limit, limit)
        let output = try ToolProcess.read(URL(fileURLWithPath: "/usr/bin/head"), ["-c", "1200000", "/dev/zero"])
        XCTAssertEqual(output.status, 0)
        XCTAssertEqual(output.data.count, 1_000_000)
    }

    func testLargeUsageWorkingSetsDoNotEvictEachOther() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date()
        let stamp = ISO8601DateFormatter().string(from: now)
        for provider in AIProvider.allCases {
            let root = dir.appendingPathComponent(provider.rawValue)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            for i in 1...1100 {
                let codex = #"{"timestamp":"\#(stamp)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(i),"output_tokens":1}}}}"#
                let claude = #"{"timestamp":"\#(stamp)","type":"assistant","message":{"id":"id-\#(i)","usage":{"input_tokens":\#(i),"output_tokens":1}}}"#
                let line = (provider == .codex ? codex : claude) + "\n"
                try Data(line.utf8).write(to: root.appendingPathComponent("\(i).jsonl"))
            }
        }
        for pass in 1...3 {
            for provider in AIProvider.allCases {
                let snapshot = UsageReader.scan(provider: provider, directory: dir.appendingPathComponent(provider.rawValue), now: now)
                XCTAssertEqual(snapshot.week.total, 606650)
                XCTAssertEqual(snapshot.eventCount, 1100)
                XCTAssertFalse(snapshot.partial)
                if pass > 1 { XCTAssertEqual(snapshot.bytesRead, 0) }
            }
        }
    }
}
