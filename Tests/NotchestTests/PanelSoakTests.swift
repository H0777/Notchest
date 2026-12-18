import AppKit
import XCTest
@testable import Notchest

final class PanelSoakTests: XCTestCase {
    @MainActor
    func testExtendedPanelSession() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let seconds = env["NOTCHEST_SOAK_SECONDS"].flatMap(Double.init), seconds > 0 else {
            throw XCTSkip("Set NOTCHEST_SOAK_SECONDS=7200 for the extended session")
        }
        _ = NSApplication.shared
        guard NSScreen.main != nil else { throw XCTSkip("Requires a window server") }
        let suite = "dev.notchest.soak.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let dev = DeveloperModel(defaults: defaults, scanUsage: { _, _ in
            var sample = UsageSnapshot()
            sample.scannedAt = Date()
            sample.observedAt = sample.scannedAt
            sample.fileCount = 1
            sample.primary = UsageWindow(usedPercent: 24, minutes: 300, resetsAt: nil)
            sample.daily = (0..<7).map { (Date().addingTimeInterval(Double($0 - 6) * 86400), $0 * 100) }
            return sample
        })
        let app = AppModel(defaults: defaults, startServices: false, developer: dev)
        let task = app.planner.add(title: "Preview", dueDate: Date())
        app.plannerDraft.title = "مسودة"
        app.bookmarkDraft.address = "https://example.org"
        var cursor = CGPoint.zero
        let delegate = AppDelegate(model: app, pointerPosition: { cursor }, mousePressed: { false })
        delegate.setupPanel()
        delegate.observePresentation()
        let panel = try XCTUnwrap(delegate.panel)
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.001
        panel.orderFrontRegardless()
        dev.start()
        defer { dev.stop(); panel.orderOut(nil) }
        let start = ProcessInfo.processInfo.systemUptime
        let tabs: [NotchestTab] = [.home, .developer, .planner, .settings]
        var cycles = 0
        while ProcessInfo.processInfo.systemUptime - start < seconds {
            try Task.checkCancellation()
            let rest = panel.frame
            cursor = CGPoint(x: rest.midX, y: rest.maxY - 6)
            app.arabic = cycles % 2 == 1
            app.workspace.cards = cycles % 3 == 0 ? WorkspacePreset.focus.cards : WorkspacePreset.developer.cards
            app.select(tabs[cycles % tabs.count])
            try await Task.sleep(nanoseconds: 750_000_000)
            XCTAssertTrue(app.expanded)
            XCTAssertGreaterThan(panel.frame.height, rest.height)
            app.select(tabs[(cycles + 1) % tabs.count])
            if cycles % 10 == 0 { dev.resumeUsageUpdates() }
            try await Task.sleep(nanoseconds: 500_000_000)
            cursor = CGPoint(x: rest.midX, y: rest.minY - 1300)
            delegate.reconcilePointer()
            try await Task.sleep(nanoseconds: 1_500_000_000)
            guard !app.expanded, panel.frame == rest else { return XCTFail("Collapse failed during cycle \(cycles)") }
            XCTAssertEqual(app.plannerDraft.title, "مسودة")
            XCTAssertEqual(app.bookmarkDraft.address, "https://example.org")
            XCTAssertEqual(app.planner.nextOpenTask, task)
            XCTAssertNotNil(dev.lastUsageSuccess)
            cycles += 1
            if cycles == 1 || cycles % 12 == 0 {
                let elapsed = Int(ProcessInfo.processInfo.systemUptime - start)
                var usage = rusage()
                getrusage(RUSAGE_SELF, &usage)
                let message = "SOAK seconds=\(elapsed) cycles=\(cycles) peakMiB=\(usage.ru_maxrss / 1048576)\n"
                FileHandle.standardError.write(Data(message.utf8))
            }
            let remaining = seconds - (ProcessInfo.processInfo.systemUptime - start)
            if remaining > 0 { try await Task.sleep(nanoseconds: UInt64(min(remaining, 12) * 1e9)) }
        }
        print("Completed \(cycles) panel cycles in \(ProcessInfo.processInfo.systemUptime - start) s")
    }
}
