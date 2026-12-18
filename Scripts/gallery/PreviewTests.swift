// Run inside the isolated gallery package only. Capture app views, never the user's screen.
import AppKit
import SwiftUI
import XCTest
@testable import Notchest

final class PreviewTests: XCTestCase {
    @MainActor
    func testRender() async throws {
        _ = NSApplication.shared
        let out = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["NOTCHEST_PREVIEWS"]))
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let suite = "dev.notchest.previews.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "aiTracking")
        let developer = DeveloperModel(defaults: defaults, scanUsage: { provider, _ in GalleryDemo.usageFixture(provider) })
        let app = AppModel(defaults: defaults, startServices: false, developer: developer)
        app.setupCompleted = true
        app.expanded = true
        app.pinned = true
        app.display = IslandDisplay(frame: CGRect(x: 0, y: 0, width: 1600, height: 1100),
                                    visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 1060))
        developer.workingDirectory = URL(fileURLWithPath: "/tmp/Orbit")
        developer.refreshUsage()
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        for ar in [false, true] {
            app.arabic = ar
            app.toast = app.text("معاينة ببيانات تجريبية", "Preview with sample data")
            for (width, height) in [(660,440),(758,544),(1200,900)] {
                app.islandPreferences.expandedWidth = Double(width)
                app.islandPreferences.expandedHeight = Double(height)
                for task in app.planner.tasks { app.planner.remove(id: task.id) }
                let today = Calendar.current.startOfDay(for: Date())
                app.planner.add(title: app.text("مراجعة دليل التثبيت", "Review the installation guide"), dueDate: today)
                let long = String(repeating: "Notchest 0.9.0 مراجعة النسخة 123 ", count: 6)
                app.planner.add(title: width == 758 ? app.text("تجربة النسخة على Mac", "Test the Mac build") : long, dueDate: today)
                app.planner.add(title: app.text("مراجعة ملاحظات الإصدار", "Review the release notes"), dueDate: Calendar.current.date(byAdding: .day, value: 1, to: today))
                var scenes = ["home", "tasks", "planner", "usage", "settings"]
                if width == 758 { scenes += ["week", "light", "dark", "busy", "light-solid", "dark-solid", "busy-solid"] }
                for scene in scenes {
                    app.workspace.cards = scene == "tasks" ? WorkspacePreset.focus.cards : WorkspacePreset.developer.cards
                    let kind = scene.split(separator: "-").first!
                    let sample = ["light", "busy", "dark"].contains(String(kind))
                    app.workspace.backgroundOpacity = sample ? (scene.hasSuffix("solid") ? 0.75 : 0.08) : 0.62
                    app.now = Date()
                    app.plannerScope = scene == "week" ? .week : .today
                    app.select(scene == "planner" || scene == "week" ? .planner : scene == "usage" ? .developer : scene == "settings" ? .settings : .home)
                    let size = CGSize(width: width, height: height)
                    let view = ZStack {
                        if kind == "light" { Color.white }
                        else if kind == "dark" { Color.black }
                        else if kind == "busy" {
                            LinearGradient(colors: Array(repeating: [Color.white, .purple, .cyan, .black], count: 6).flatMap { $0 },
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        } else {
                            LinearGradient(colors: [Color(red:0.09,green:0.43,blue:0.56), Color(red:0.1,green:0.1,blue:0.23), .purple],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                        IslandView(model: app, onPointerMove: {}, activate: {})
                    }
                    .environment(\.colorScheme, .dark)
                    .frame(width: size.width, height: size.height)
                    .clipShape(IslandShape(radius: 30))
                    .background(Color(red: 0.05, green: 0.06, blue: 0.11))
                    let host = NSHostingView(rootView: view)
                    panel.setContentSize(size)
                    panel.contentView = host
                    host.frame = CGRect(origin: .zero, size: size)
                    try await Task.sleep(nanoseconds: 140_000_000)
                    host.layoutSubtreeIfNeeded()
                    let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    try png.write(to: out.appendingPathComponent("\(ar ? "ar" : "en")-\(width)-\(scene).png"))
                    if !sample {
                        let jpeg = try XCTUnwrap(bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.94]))
                        try jpeg.write(to: out.appendingPathComponent("\(ar ? "ar" : "en")-\(width)-\(scene).jpg"))
                    }
                    panel.contentView = nil
                }
            }
        }
    }
}
