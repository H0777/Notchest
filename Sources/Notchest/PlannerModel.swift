import Combine
import Foundation

struct PlannerTask: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var dueDate: Date?
    var completedAt: Date?
}

enum PlannerScope: String, CaseIterable, Identifiable {
    case today, inbox, week, completed

    var id: Self { self }
}

struct PlannerDraft {
    var title = ""
    var dueDate: Date?
    var editingID: PlannerTask.ID?
}

@MainActor
final class PlannerModel: ObservableObject {
    @Published private(set) var storage: LocalCollection<PlannerTask>
    var tasks: [PlannerTask] { storage.items }
    static let titleLimit = 300

    init(defaults: UserDefaults = .standard) {
        storage = LocalCollection(defaults: defaults, key: "plannerTasks.v1",
                                  fields: ["id", "title", "dueDate", "completedAt"])
    }

    func reload() { storage.reload() }
    func recover(usingBackup: Bool) { storage.recover(usingBackup: usingBackup) }

    @discardableResult
    func add(title: String, dueDate: Date? = nil) -> PlannerTask? {
        guard let title = Self.cleanedTitle(title) else { return nil }
        let task = PlannerTask(id: UUID(), title: title, dueDate: dueDate, completedAt: nil)
        return storage.commit([task] + tasks) ? task : nil
    }

    @discardableResult
    func update(id: PlannerTask.ID, title: String, dueDate: Date?) -> Bool {
        guard let title = Self.cleanedTitle(title), let index = tasks.firstIndex(where: { $0.id == id }) else { return false }
        var task = tasks[index]
        task.title = title
        task.dueDate = dueDate
        var next = tasks
        next[index] = task
        return storage.commit(next)
    }

    func setCompleted(_ complete: Bool, id: PlannerTask.ID, at now: Date = Date()) {
        guard let index = tasks.firstIndex(where: { $0.id == id }),
              (tasks[index].completedAt != nil) != complete else { return }
        var next = tasks
        next[index].completedAt = complete ? now : nil
        storage.commit(next)
    }

    func remove(id: PlannerTask.ID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        var next = tasks
        next.remove(at: index)
        storage.commit(next)
    }

    func visibleTasks(in scope: PlannerScope, at now: Date, calendar: Calendar = .current) -> [PlannerTask] {
        let today = calendar.startOfDay(for: now)
        switch scope {
        case .today:
            return openScheduledTasks.filter {
                guard let due = $0.dueDate else { return false }
                return calendar.startOfDay(for: due) <= today
            }
        case .inbox:
            return tasks.filter { $0.completedAt == nil && $0.dueDate == nil }
        case .week:
            return openScheduledTasks.filter {
                guard let due = $0.dueDate else { return false }
                return calendar.startOfDay(for: due) >= today
            }
        case .completed:
            return tasks.compactMap { task in task.completedAt.map { (task, $0) } }
                .sorted { $0.1 > $1.1 }.map(\.0)
        }
    }

    // Scheduled work has priority. Keep inbox order when nothing has a date.
    var nextOpenTask: PlannerTask? {
        guard storage.issue == nil else { return nil }
        return tasks.lazy.filter { $0.completedAt == nil }.min {
            ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture)
        }
    }

    private var openScheduledTasks: [PlannerTask] {
        tasks.compactMap { task -> (PlannerTask, Date)? in
            guard task.completedAt == nil, let due = task.dueDate else { return nil }
            return (task, due)
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    private static func cleanedTitle(_ title: String) -> String? {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty || cleaned.count > titleLimit ? nil : cleaned
    }
}
