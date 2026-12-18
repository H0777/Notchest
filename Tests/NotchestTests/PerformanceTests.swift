import AppKit
import Combine
import ImageIO
import XCTest
@testable import Notchest

final class PerformanceTests: XCTestCase {
    private let suite = "dev.notchest.performance.\(UUID())"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: folder)
    }

    @MainActor
    func testClockChecksPointerWithoutPublishingEverySecond() {
        let app = AppModel(defaults: defaults, startServices: false)
        let start = Date(timeIntervalSinceReferenceDate: 60_000)
        app.tick(at: start)
        XCTAssertEqual(app.clockInterval, 30)
        app.expanded = true
        var checks = 0, changes = 0
        app.onPointerCheck = { checks += 1 }
        let observer = app.objectWillChange.sink { changes += 1 }
        for i in 1...25 { app.tick(at: start.addingTimeInterval(Double(i))) }
        XCTAssertEqual(checks, 25)
        XCTAssertEqual(changes, 0)
        observer.cancel()
        app.expanded = false
        app.compactTracking = true
        XCTAssertEqual(app.clockInterval, 1)
        app.compactTracking = false
        app.toggleTimer()
        XCTAssertEqual(app.clockInterval, 1)
        app.tick(at: app.now.addingTimeInterval(10))
        XCTAssertEqual(app.remaining, 1490)
        app.resetTimer()
        XCTAssertEqual(app.clockInterval, 30)
        app.toggleStopwatch()
        XCTAssertEqual(app.clockInterval, 1)
        app.resetStopwatch()
        XCTAssertEqual(app.clockInterval, 30)
    }

    @MainActor
    func testDisabledTrackingHasNoRefreshTimer() {
        defaults.set("NO", forKey: "aiTracking")
        let dev = DeveloperModel(defaults: defaults, scanUsage: { _, _ in UsageSnapshot() })
        dev.start()
        XCTAssertFalse(dev.hasRefreshTimer)
        dev.trackingEnabled = true
        XCTAssertTrue(dev.hasRefreshTimer)
        dev.trackingEnabled = false
        XCTAssertFalse(dev.hasRefreshTimer)
        dev.stop()
    }

    func testCodePagesPreserveComposedCharactersAndEdits() {
        let source = String(repeating: "a", count: CodePage.size - 1) + "👨‍👩‍👦" + String(repeating: "عَرَبِيّ 🧑🏾‍💻", count: 7000)
        let count = CodePage(source, page: 0).count
        var rebuilt = ""
        for index in 0..<count {
            rebuilt += source[CodePage(source, page: index).bounds]
        }
        XCTAssertEqual(rebuilt.utf8.count, source.utf8.count)
        XCTAssertEqual(rebuilt, source)
        var document = source
        let middle = CodePage(document, page: 1).bounds
        document.replaceSubrange(middle, with: "بديل")
        XCTAssertEqual(document, String(source[..<middle.lowerBound]) + "بديل" + source[middle.upperBound...])
        XCTAssertEqual(CodePage("", page: 20).number, 0)
    }

    @MainActor
    func testSupersededTransformCannotOverwriteEdits() async {
        let model = DeveloperModel(defaults: defaults)
        model.workbenchInput = #"{"b":42,"a":21}"#
        let first = model.transform("JSON")
        model.workbenchOutput = "Manual edit"
        await first.value
        XCTAssertEqual(model.workbenchOutput, "Manual edit")
        let second = model.transform("Minify")
        model.workbenchInput = "changed"
        let last = model.transform("Base64 ↑")
        await last.value
        await second.value
        XCTAssertEqual(model.workbenchOutput, Data("changed".utf8).base64EncodedString())
        XCTAssertFalse(model.transforming)
        let cancelled = model.transform("JSON")
        model.cancelTransform()
        await cancelled.value
        XCTAssertFalse(model.workbenchError)
        await model.transform("JSON").value
        XCTAssertTrue(model.workbenchError)
    }

    @MainActor
    func testAutomaticTrackingSeesAppendWithinTwoCycles() async throws {
        let file = folder.appendingPathComponent("sample.jsonl")
        let stamp = ISO8601DateFormatter().string(from: Date())
        func record(_ id: String) -> Data {
            Data((#"{"timestamp":"\#(stamp)","type":"assistant","message":{"id":"\#(id)","usage":{"output_tokens":4}}}"# + "\n").utf8)
        }
        try record("a").write(to: file)
        defaults.set(folder.path, forKey: "usageDirectory.Claude Code")
        defaults.set(folder.appendingPathComponent("absent").path, forKey: "usageDirectory.Codex")
        let model = DeveloperModel(defaults: defaults)
        model.provider = .claude
        let initial = expectation(description: "first local scan")
        let updated = expectation(description: "automatically scanned new record")
        let observation = model.$usage.sink { report in
            if report.week.total == 4 { initial.fulfill() }
            if report.week.total == 8 { updated.fulfill() }
        }
        model.start()
        defer { observation.cancel(); model.stop() }
        await fulfillment(of: [initial], timeout: 3)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: record("b"))
        try handle.close()
        await fulfillment(of: [updated], timeout: 2 * UsageRefreshSchedule.localInterval)
        XCTAssertEqual(model.usage.eventCount, 2)
        XCTAssertEqual(model.usage.bytesRead, record("b").count)
    }

    func testUsageInvalidationAndChunkBoundaries() throws {
        let file = folder.appendingPathComponent("a.jsonl")
        let now = Date()
        let stamp = ISO8601DateFormatter().string(from: now)
        func line(_ id: Int) -> String {
            #"{"timestamp":"\#(stamp)","type":"assistant","message":{"id":"id-\#(id)","usage":{"output_tokens":3}}}"# + "\n"
        }
        let lines = (0..<3500).map(line).joined()
        let data = Data(lines.utf8)
        XCTAssertGreaterThan(data.count, 262_144)
        try data.write(to: file)
        func scan(_ seconds: Double = 0) -> UsageSnapshot {
            UsageReader.scan(provider: .claude, directory: folder, now: now.addingTimeInterval(seconds))
        }
        XCTAssertEqual(scan().week.total, 10500)
        XCTAssertEqual(scan(5).bytesRead, 0)
        XCTAssertEqual(scan(5).scannedAt, now.addingTimeInterval(5))
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line(3500).utf8))
        try handle.close()
        let changed = scan(10)
        XCTAssertEqual(changed.week.total, 10503)
        XCTAssertEqual(changed.bytesRead, line(3500).utf8.count)
        let other = folder.appendingPathComponent("new.jsonl")
        try Data(line(3501).utf8).write(to: other)
        XCTAssertEqual(scan(15).week.total, 10506)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(scan(20).week.total, 3)
        let modified = try other.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let rewrite = try FileHandle(forWritingTo: other)
        try rewrite.write(contentsOf: Data(line(3501).replacingOccurrences(of: "tokens\":3", with: "tokens\":7").utf8))
        try rewrite.close()
        try FileManager.default.setAttributes([.modificationDate: try XCTUnwrap(modified)], ofItemAtPath: other.path)
        XCTAssertEqual(scan(25).week.total, 7)
        UsageReader.clearCache()
        XCTAssertGreaterThan(scan(30).bytesRead, 0)
    }

    private func png() throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 480, height: 240, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.fill(CGRect(x: 0, y: 0, width: 480, height: 240))
        let data = NSMutableData()
        let writer = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(writer, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(writer))
        return data as Data
    }

    @MainActor
    func testCaptureIndexThumbnailAndSafeConversion() async throws {
        let source = folder.appendingPathComponent("Capture-test.png")
        let destination = folder.appendingPathComponent("result.jpg")
        let bad = folder.appendingPathComponent("bad.png")
        let bytes = try png()
        try bytes.write(to: source)
        try Data("invalid".utf8).write(to: bad)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Capture-link.png"), withDestinationURL: source)
        let tools = NativeTools()
        let first = tools.indexCaptures(in: folder)
        let second = tools.indexCaptures(in: folder.appendingPathComponent("missing"))
        await second.value
        await first.value
        XCTAssertTrue(tools.savedCaptures.isEmpty)
        await tools.indexCaptures(in: folder).value
        XCTAssertEqual(tools.savedCaptures.count, 1)
        let file = try XCTUnwrap(tools.savedCaptures.first)
        let image = await CaptureThumbnails.shared.image(for: file)
        let same = await CaptureThumbnails.shared.image(for: file)
        XCTAssertEqual(image?.width, 320)
        XCTAssertTrue(image === same)

        try bytes.write(to: destination)
        var shelf = [URL]()
        let failed = try XCTUnwrap(tools.convertImage(source: bad, destination: destination, type: .jpeg) { shelf.append($0) })
        await failed.value
        XCTAssertEqual(try Data(contentsOf: destination), bytes)
        XCTAssertTrue(shelf.isEmpty)
        let success = try XCTUnwrap(tools.convertImage(source: source, destination: destination, type: .jpeg) { shelf.append($0) })
        XCTAssertTrue(tools.busy)
        await success.value
        XCTAssertFalse(tools.busy)
        XCTAssertEqual(shelf, [destination])
        let reader = try XCTUnwrap(CGImageSourceCreateWithURL(destination as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(reader) as String?, "public.jpeg")
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 4)
    }

    @MainActor
    func testPanelDuringIndexAndLargeJSON() async throws {
        _ = NSApplication.shared
        guard NSScreen.main != nil else { throw XCTSkip("Requires a window server") }
        let bytes = try png()
        for i in 0..<1000 { try bytes.write(to: folder.appendingPathComponent("Capture-\(i).png")) }
        let app = AppModel(defaults: defaults, startServices: false)
        app.developer.trackingEnabled = false
        app.tools.captureFolder = folder
        app.tools.section = "captures"
        app.pinned = true
        let delegate = AppDelegate(model: app, pointerPosition: { .zero }, mousePressed: { false })
        delegate.setupPanel()
        delegate.observePresentation()
        let panel = try XCTUnwrap(delegate.panel)
        panel.alphaValue = 0.001
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let compact = panel.frame
        let input = "[" + String(repeating: #"{"a":12,"b":"a long example string for JSON formatting"},"#, count: 95000) + "0]"
        XCTAssertGreaterThan(input.utf8.count, 5 * 1024 * 1024)
        for name in ["index", "JSON", "JSON repeat"] {
            if name.hasPrefix("JSON") {
                app.developer.workbenchOutput = ""
                app.developer.workbenchInput = input
                app.developer.section = .text
            }
            let start = ProcessInfo.processInfo.systemUptime
            var last = start, longest = 0.0
            let operation = name == "index" ? nil : app.developer.transform("JSON")
            app.select(name == "index" ? .tools : .developer)
            repeat {
                try await Task.sleep(nanoseconds: 5_000_000)
                let now = ProcessInfo.processInfo.systemUptime
                longest = max(longest, now - last)
                last = now
                if last - start > 20 { return XCTFail("Panel operation timed out") }
            } while last - start < 0.9 || app.developer.transforming || app.tools.loadingCaptures
            await operation?.value
            print("Panel probe \(name) max gap \(Int(ceil(longest * 1000))) ms")
            if ProcessInfo.processInfo.environment["NOTCHEST_CHECK_LATENCY"] == "1" {
                XCTAssertLessThan(longest, 0.1, name)
            }
            XCTAssertGreaterThan(panel.frame.height, compact.height)
            XCTAssertEqual(panel.frame.maxY, compact.maxY, accuracy: 1)
            if name == "index" { XCTAssertEqual(app.tools.savedCaptures.count, 1000) }
            else {
                XCTAssertFalse(app.developer.workbenchError)
                XCTAssertGreaterThan(app.developer.workbenchOutput.utf8.count, input.utf8.count)
            }
            app.expanded = false
            try await Task.sleep(nanoseconds: 650_000_000)
            XCTAssertEqual(panel.frame, compact)
        }
    }
}
