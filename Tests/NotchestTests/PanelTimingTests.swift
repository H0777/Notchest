import AppKit
import XCTest
@testable import Notchest

/// Opt-in so refresh rate, machine load and accessibility settings never gate CI.
final class PanelTimingTests: XCTestCase {
    @MainActor
    func testPanelTiming() async throws {
        guard let cycles = ProcessInfo.processInfo.environment["NOTCHEST_TIMING_CYCLES"].flatMap(Int.init),
              cycles > 0 else { throw XCTSkip("Set NOTCHEST_TIMING_CYCLES to sample display timing") }
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { throw XCTSkip("Motion disabled") }
        let suite = "dev.notchest.timing.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppModel(defaults: defaults, startServices: false)
        app.pinned = true
        let delegate = AppDelegate(model: app, pointerPosition: { .zero }, mousePressed: { false })
        delegate.setupPanel()
        delegate.observePresentation()
        let panel = try XCTUnwrap(delegate.panel)
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.001
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let origin = panel.frame
        let hz = max(1, screen.maximumFramesPerSecond)
        var first = [Double](), intervals = [Double]()
        var drift: CGFloat = 0
        var times = [Double]()
        let token = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification,
                                                            object: panel, queue: .main) { _ in
            MainActor.assumeIsolated {
                times.append(CACurrentMediaTime())
                drift = max(drift, max(abs(panel.frame.midX - origin.midX), abs(panel.frame.maxY - origin.maxY)) * panel.backingScaleFactor)
            }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        for index in 0...cycles {
            for opening in [true, false] {
                times.removeAll(keepingCapacity: true)
                let start = CACurrentMediaTime()
                app.expanded = opening
                try await Task.sleep(nanoseconds: 600_000_000)
                let expected = app.display.windowFrame(preferences: app.islandPreferences, expanded: opening)
                XCTAssertEqual(panel.frame, expected)
                guard index > 0 else { continue }
                first.append(1000 * ((try XCTUnwrap(times.first)) - start))
                intervals += zip(times, times.dropFirst()).map { ($1 - $0) * 1000 }
            }
        }
        func p95(_ values: [Double]) -> Double { values.sorted()[Int(ceil(0.95 * Double(values.count))) - 1] }
        XCTAssertLessThanOrEqual(drift, 1)
        guard !intervals.isEmpty else { return XCTFail("No resize intervals") }
        let late = intervals.filter { $0 > 1500 / Double(hz) }.count
        print("TIMING hz=\(hz) transitions=\(first.count) firstP95ms=\(p95(first)) gapP95ms=\(p95(intervals)) late=\(late)/\(intervals.count) driftPx=\(drift)")
    }
}
