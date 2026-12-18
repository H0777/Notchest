import XCTest
@testable import Notchest

final class WorkspaceReleaseTests: XCTestCase {
    @MainActor
    func testUpgradeFrom081() throws {
        let suite = "dev.notchest.upgrade.\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let path = ProcessInfo.processInfo.environment["NOTCHEST_UPGRADE_FIXTURE"]
        let folder = path.map { URL(fileURLWithPath: $0) }
        // The standalone script substitutes a backup produced by the tagged 0.8.1 code.
        let backup: Data
        if let folder {
            backup = try Data(contentsOf: folder.appendingPathComponent("backup"))
        } else {
            let values: [String: Any] = [
                "plannerTasks.v1": Data(#"[{"id":"EAF4AB64-B79A-42B8-8817-52A08B45C01E","title":"تجربة 081","dueDate":721692800}]"#.utf8),
                "projectBookmarks.v1": Data(#"[{"id":"AFCFC1AD-4308-4858-A74C-15A731871593","title":"Guide","url":"https://example.org/guide"}]"#.utf8),
                "workspace": Data(#"{"cards":["planner","usage"],"backgroundOpacity":0.37}"#.utf8),
                "islandPreferences": Data(#"{"expandedWidth":905,"expandedHeight":544,"compactWidth":300,"compactHeight":34,"motionEnabled":true,"motion":"gentle"}"#.utf8),
                "arabic": true, "accentTheme": "lime"
            ]
            backup = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        }
        let domain = try XCTUnwrap(PropertyListSerialization.propertyList(from: backup, format: nil) as? [String: Any])
        prefs.setPersistentDomain(domain, forName: suite)
        let app = AppModel(defaults: prefs, startServices: false)
        let task = try XCTUnwrap(app.planner.nextOpenTask)
        XCTAssertEqual(task.title, "تجربة 081")
        XCTAssertEqual(task.dueDate, Date(timeIntervalSince1970: 1700000000))
        let bookmark = try XCTUnwrap(app.projectBookmarks.items.first)
        XCTAssertEqual(bookmark.url.absoluteString, "https://example.org/guide")
        app.planner.add(title: "new")
        try app.projectBookmarks.save(title: "Example", address: "https://example.org/new")
        let reopened = AppModel(defaults: prefs, startServices: false)
        XCTAssertEqual(reopened.planner.tasks.count, 2)
        XCTAssertEqual(reopened.planner.tasks.last, task)
        XCTAssertEqual(reopened.projectBookmarks.items.count, 2)
        XCTAssertEqual(reopened.projectBookmarks.items.last, bookmark)
        XCTAssertEqual(reopened.workspace.cards, [.planner, .usage])
        XCTAssertEqual(reopened.workspace.backgroundOpacity, 0.37)
        XCTAssertEqual(reopened.accentTheme, "lime")
        XCTAssertTrue(reopened.arabic)
        XCTAssertEqual(reopened.islandPreferences.expandedWidth, 905)
        XCTAssertEqual(reopened.islandPreferences.motion, .gentle)
        prefs.setPersistentDomain(domain, forName: suite)
        // Capture the restored domain before reopening. New readers create lastGood entries.
        let restored = try XCTUnwrap(prefs.persistentDomain(forName: suite))
        XCTAssertEqual(restored as NSDictionary, domain as NSDictionary)
        XCTAssertEqual(PlannerModel(defaults: prefs).tasks, [task])
        XCTAssertEqual(ProjectBookmarks(defaults: prefs).items, [bookmark])
        if let folder {
            try PropertyListSerialization.data(fromPropertyList: restored, format: .binary, options: 0)
                .write(to: folder.appendingPathComponent("restored"))
        }
    }

    @MainActor
    func testFeaturedTaskRespectsScheduleAndFocus() throws {
        let suite = "dev.notchest.featured.\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let app = AppModel(defaults: prefs, startServices: false)
        let planner = app.planner
        XCTAssertNil(planner.nextOpenTask)
        let inbox = planner.add(title: "inbox")
        XCTAssertEqual(planner.nextOpenTask, inbox)
        let overdue = try XCTUnwrap(planner.add(title: "due", dueDate: Date(timeIntervalSince1970: 1)))
        let upcoming = planner.add(title: "next", dueDate: Date())
        XCTAssertEqual(planner.nextOpenTask, overdue)
        app.startFocus(for: overdue)
        XCTAssertEqual(app.clock.taskID, overdue.id)
        XCTAssertFalse(app.canStartTaskFocus)
        app.clock.pause(at: app.now.addingTimeInterval(30))
        XCTAssertFalse(app.canStartTaskFocus)
        app.resetTimer()
        app.toggleStopwatch()
        XCTAssertFalse(app.canStartTaskFocus)
        app.resetStopwatch()
        XCTAssertTrue(app.canStartTaskFocus)
        planner.setCompleted(true, id: overdue.id)
        XCTAssertEqual(planner.nextOpenTask, upcoming)
        prefs.set(Data([0]), forKey: "plannerTasks.v1")
        planner.reload()
        XCTAssertNil(planner.nextOpenTask)
        XCTAssertNotNil(planner.storage.issue)
    }

    @MainActor
    func testFeaturedLimitUsesSelectedSourceAndExpiry() async throws {
        let suite = "dev.notchest.source.\(UUID())"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let now = Date()
        let dev = DeveloperModel(defaults: prefs, scanUsage: { _, _ in
            var data = UsageSnapshot()
            data.scannedAt = now
            data.observedAt = now
            data.fileCount = 1
            data.primary = UsageWindow(usedPercent: 28, minutes: 300, resetsAt: nil)
            return data
        })
        dev.refreshUsage()
        for _ in 0..<100 where dev.refreshing { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(dev.lastUsageSuccess, now)
        XCTAssertEqual(dev.compactUsageWindow(at: now)?.usedPercent, 28)
        XCTAssertNil(dev.compactUsageWindow(at: now.addingTimeInterval(120)))
        dev.usage.partial = true
        XCTAssertNil(dev.compactUsageWindow(at: now))
        prefs.set(true, forKey: "aiLiveAutoRefresh")
        let account = DeveloperModel(defaults: prefs)
        XCTAssertTrue(account.usesAccountLimits)
        account.liveCodex = CodexLiveSnapshot(primary: UsageWindow(usedPercent: 70, minutes: 300, resetsAt: now.addingTimeInterval(10)),
                                               secondary: nil, lifetimeTokens: nil, fetchedAt: now)
        XCTAssertEqual(account.lastUsageSuccess, now)
        XCTAssertEqual(account.compactUsageWindow(at: now)?.usedPercent, 70)
        XCTAssertNil(account.compactUsageWindow(at: now.addingTimeInterval(10)))
        account.provider = .claude
        XCTAssertFalse(account.usesAccountLimits)
        XCTAssertNil(account.lastUsageSuccess)
        XCTAssertNil(account.compactUsageWindow(at: now))
    }

    func testAdjacentMotionAndAnchorAtBothRefreshRates() {
        for rtl in [true, false] {
            let tabs = NotchestTab.allCases
            XCTAssertEqual(IslandMotion.direction(from: .home, to: .developer, in: tabs, rtl: rtl), rtl ? -1 : 1)
            XCTAssertEqual(IslandMotion.direction(from: .developer, to: .home, in: tabs, rtl: rtl), rtl ? 1 : -1)
            XCTAssertEqual(IslandMotion.direction(from: .home, to: .planner, in: tabs, rtl: rtl), 0)
        }
        let display = IslandDisplay()
        for hz in [60.0, 120.0] {
            for motion in IslandMotion.allCases {
                for open in [true, false] {
                    let start = display.windowFrame(preferences: .init(), expanded: !open)
                    let end = display.windowFrame(preferences: .init(), expanded: open)
                    let duration = open ? motion.openDuration : motion.closeDuration
                    let transition = IslandFrameTransition(start: start, target: end, expanded: open, duration: duration)
                    for index in 0...Int(ceil(hz * duration)) {
                        let frame = transition.frame(at: Double(index) / (hz * duration))
                        XCTAssertEqual(frame.midX, start.midX, accuracy: 0.001)
                        XCTAssertEqual(frame.maxY, start.maxY, accuracy: 0.001)
                    }
                }
            }
        }
    }
}
