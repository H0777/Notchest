import AppKit
import XCTest
@testable import Notchest

final class PanelStabilityTests: XCTestCase {
    @MainActor
    func testHundredPanelCyclesWithSimulatedInput() async throws {
        _ = NSApplication.shared
        guard NSScreen.main != nil else { throw XCTSkip("Requires a window server") }
        let suite = "dev.notchest.panel.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppModel(defaults: defaults, startServices: false)
        app.islandPreferences.motionEnabled = false
        app.plannerDraft.title = "مسودة"
        app.bookmarkDraft.address = "https://example.com"
        var cursor = CGPoint.zero
        var time: TimeInterval = 1
        let delegate = AppDelegate(model: app, pointerPosition: { cursor }, mousePressed: { false }, uptime: { time })
        delegate.setupPanel()
        delegate.observePresentation()
        let panel = try XCTUnwrap(delegate.panel)
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let compact = panel.frame
        let inside = CGPoint(x: compact.midX, y: compact.maxY - 8)
        let outside = CGPoint(x: compact.midX, y: compact.minY - 1200)
        func settle() async {
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
        }
        for n in 0..<100 {
            time += 10
            cursor = n % 5 == 3 ? outside : inside
            app.select(n % 2 == 0 ? .planner : .home)
            await settle()
            XCTAssertGreaterThan(panel.frame.height, compact.height, "cycle \(n)")
            cursor = outside
            delegate.reconcilePointer()
            switch n % 5 {
            case 1:
                time += 0.3
                cursor = inside
                delegate.reconcilePointer()
                time += 1
                delegate.reconcilePointer()
                XCTAssertTrue(app.expanded)
                cursor = outside
                delegate.reconcilePointer()
            case 2:
                let editor = NSTextView()
                panel.contentView?.addSubview(editor)
                panel.makeKey()
                XCTAssertTrue(panel.makeFirstResponder(editor))
                delegate.recordKey(at: time, navigates: false)
                time += 1
                delegate.reconcilePointer()
                XCTAssertTrue(app.expanded)
                panel.makeFirstResponder(nil)
                editor.removeFromSuperview()
            case 3:
                time += 2.9
                delegate.recordKey(at: time, navigates: true)
                time += 2.5
                delegate.reconcilePointer()
                XCTAssertTrue(app.expanded)
            case 4:
                app.pinned = true
                await settle()
                time += 4
                delegate.reconcilePointer()
                XCTAssertTrue(app.expanded)
                app.pinned = false
                await settle()
            default: break
            }
            time += 0.7
            delegate.reconcilePointer()
            await settle()
            XCTAssertFalse(app.expanded, "cycle \(n)")
            XCTAssertEqual(panel.frame, compact, "cycle \(n)")
            XCTAssertEqual(app.plannerDraft.title, "مسودة")
            XCTAssertEqual(app.bookmarkDraft.address, "https://example.com")
        }
    }

    @MainActor
    func testHoldReleaseRechecksStationaryPointer() async throws {
        _ = NSApplication.shared
        guard NSScreen.main != nil else { throw XCTSkip("Requires a window server") }
        let suite = "dev.notchest.holds.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppModel(defaults: defaults, startServices: false)
        app.islandPreferences.motionEnabled = false
        let delegate = AppDelegate(model: app, pointerPosition: { CGPoint(x: -100_000, y: -100_000) },
                                   mousePressed: { false })
        delegate.setupPanel()
        delegate.observePresentation()
        let panel = try XCTUnwrap(delegate.panel)
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        app.expanded = true
        try await Task.sleep(nanoseconds: 100_000_000)
        app.dropTargeted = true
        try await Task.sleep(nanoseconds: 100_000_000)
        app.plannerDictationActive = true
        app.dropTargeted = false
        try await Task.sleep(nanoseconds: 850_000_000)
        XCTAssertTrue(app.expanded)
        app.plannerDictationActive = false
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertFalse(app.expanded)
    }

    @MainActor
    func testAnimatedReversalAndTimedCollapse() async throws {
        _ = NSApplication.shared
        guard NSScreen.main != nil else { throw XCTSkip("Requires a window server") }
        let suite = "dev.notchest.motion.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppModel(defaults: defaults, startServices: false)
        var cursor = CGPoint.zero
        let delegate = AppDelegate(model: app, pointerPosition: { cursor }, mousePressed: { false })
        delegate.setupPanel()
        delegate.observePresentation()
        let panel = try XCTUnwrap(delegate.panel)
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.001
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let compact = panel.frame
        cursor = CGPoint(x: compact.midX, y: compact.maxY - 6)
        app.expanded = true
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(panel.frame.maxY, compact.maxY, accuracy: 1)
        app.expanded = false
        try await Task.sleep(nanoseconds: 80_000_000)
        app.expanded = true
        try await Task.sleep(nanoseconds: 750_000_000)
        XCTAssertGreaterThan(panel.frame.height, compact.height)
        XCTAssertEqual(panel.frame.midX, compact.midX, accuracy: 1)
        cursor = CGPoint(x: compact.midX, y: compact.minY - 1200)
        delegate.reconcilePointer()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertFalse(app.expanded)
        XCTAssertEqual(panel.frame, compact)
    }
}
