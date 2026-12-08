import XCTest
@testable import Notchest

final class PlannerModelTests: XCTestCase {
    func testDatedAndUndatedTasksRemainReachableAcrossPlannerScopes() async throws {
        try await MainActor.run {
            let suite = "dev.notchest.planner.test.\(UUID())"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let model = PlannerModel(defaults: defaults)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
            // This weekend includes the transition to daylight saving time.
            let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 14)))
            let today = calendar.startOfDay(for: now)
            let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
            let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
            let later = try XCTUnwrap(calendar.date(byAdding: .day, value: 10, to: today))
            let inbox = try XCTUnwrap(model.add(title: "  Prepare release  "))
            let overdue = try XCTUnwrap(model.add(title: "Open pull request", dueDate: yesterday))
            let dueToday = try XCTUnwrap(model.add(title: "Test animation", dueDate: today))
            let dueTomorrow = try XCTUnwrap(model.add(title: "Send notes", dueDate: tomorrow))
            let futureTask = try XCTUnwrap(model.add(title: "Plan next release", dueDate: later))

            @MainActor func ids(in scope: PlannerScope) -> [UUID] {
                model.visibleTasks(in: scope, at: now, calendar: calendar).map(\.id)
            }

            XCTAssertEqual(inbox.title, "Prepare release")
            XCTAssertNil(model.add(title: " \n "))
            XCTAssertEqual(ids(in: .inbox), [inbox.id])
            XCTAssertEqual(ids(in: .today), [overdue.id, dueToday.id])
            XCTAssertEqual(ids(in: .week), [dueToday.id, dueTomorrow.id, futureTask.id])

            XCTAssertTrue(model.update(id: inbox.id, title: "Ship release", dueDate: tomorrow))
            XCTAssertTrue(ids(in: .inbox).isEmpty)
            model.setCompleted(true, id: overdue.id, at: now)
            XCTAssertEqual(ids(in: .completed), [overdue.id])
            XCTAssertEqual(ids(in: .today), [dueToday.id])
            model.setCompleted(false, id: overdue.id)
            model.remove(id: dueTomorrow.id)
            let restored = PlannerModel(defaults: defaults)
            XCTAssertEqual(restored.tasks, model.tasks)
            XCTAssertEqual(restored.visibleTasks(in: .today, at: now, calendar: calendar).map(\.id), [overdue.id, dueToday.id])
            XCTAssertTrue(restored.visibleTasks(in: .completed, at: now, calendar: calendar).isEmpty)
        }
    }
}
