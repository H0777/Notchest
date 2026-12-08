import Combine
import Foundation

struct ProjectBookmark: Codable, Identifiable, Equatable {
    let id: UUID
    let title: String
    let url: URL
}

struct ProjectBookmarkDraft {
    var title = ""
    var address = ""
    var editingID: ProjectBookmark.ID?
}

@MainActor
final class ProjectBookmarks: ObservableObject {
    enum ValidationError: Error, Equatable {
        case invalidURL
        case duplicateURL
        case noLongerAvailable
    }

    @Published private(set) var items: [ProjectBookmark]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let data = defaults.data(forKey: "projectBookmarks.v1")
        let stored = data.flatMap { try? JSONDecoder().decode([ProjectBookmark].self, from: $0) } ?? []
        items = stored.filter { Self.webURL($0.url.absoluteString) != nil }
    }

    func save(title: String, address: String, editing id: UUID? = nil) throws {
        guard let url = Self.webURL(address), let host = url.host else { throw ValidationError.invalidURL }
        guard !items.contains(where: { $0.id != id && $0.url == url }) else { throw ValidationError.duplicateURL }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = ProjectBookmark(id: id ?? UUID(), title: name.isEmpty ? host : name, url: url)
        if let id {
            guard let index = items.firstIndex(where: { $0.id == id }) else { throw ValidationError.noLongerAvailable }
            items[index] = item
        } else {
            items.insert(item, at: 0)
        }
        persist()
    }

    func remove(_ item: ProjectBookmark) {
        items.removeAll { $0.id == item.id }
        persist()
    }

    static func webURL(_ address: String) -> URL? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalidCharacters = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 8_192, trimmed.rangeOfCharacter(from: invalidCharacters) == nil,
              !trimmed.contains("\\") else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var parts = URLComponents(string: candidate),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host?.lowercased(), !host.isEmpty, host != ".",
              host.rangeOfCharacter(from: invalidCharacters) == nil,
              parts.user == nil, parts.password == nil else { return nil }
        if let port = parts.port, !(1...65535).contains(port) { return nil }
        parts.scheme = scheme
        parts.host = host
        if parts.path.isEmpty { parts.path = "/" }
        return parts.url
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: "projectBookmarks.v1") }
    }
}
