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
    @Published private(set) var tasks: [PlannerTask]

    private static let key = "plannerTasks.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        tasks = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([PlannerTask].self, from: $0) } ?? []
    }

    @discardableResult
    func add(title: String, dueDate: Date? = nil) -> PlannerTask? {
        guard let title = Self.cleanedTitle(title) else { return nil }
        let task = PlannerTask(id: UUID(), title: title, dueDate: dueDate, completedAt: nil)
        tasks.insert(task, at: 0)
        save()
        return task
    }

    @discardableResult
    func update(id: PlannerTask.ID, title: String, dueDate: Date?) -> Bool {
        guard let title = Self.cleanedTitle(title), let index = tasks.firstIndex(where: { $0.id == id }) else { return false }
        var task = tasks[index]
        task.title = title
        task.dueDate = dueDate
        tasks[index] = task
        save()
        return true
    }

    func setCompleted(_ complete: Bool, id: PlannerTask.ID, at now: Date = Date()) {
        guard let index = tasks.firstIndex(where: { $0.id == id }),
              (tasks[index].completedAt != nil) != complete else { return }
        tasks[index].completedAt = complete ? now : nil
        save()
    }

    func remove(id: PlannerTask.ID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks.remove(at: index)
        save()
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

    private var openScheduledTasks: [PlannerTask] {
        tasks.compactMap { task -> (PlannerTask, Date)? in
            guard task.completedAt == nil, let due = task.dueDate else { return nil }
            return (task, due)
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    private static func cleanedTitle(_ title: String) -> String? {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : String(cleaned.prefix(300))
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tasks) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
