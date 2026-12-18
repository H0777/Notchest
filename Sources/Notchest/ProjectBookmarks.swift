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

    @Published private(set) var storage: LocalCollection<ProjectBookmark>
    var items: [ProjectBookmark] { storage.items }

    init(defaults: UserDefaults = .standard) {
        storage = LocalCollection(defaults: defaults, key: "projectBookmarks.v1", fields: ["id", "title", "url"]) { items in
            items.allSatisfy { item in
                guard let scheme = item.url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return false }
                return Self.webURL(item.url.absoluteString) != nil
            }
        }
    }

    func reload() { storage.reload() }
    func recover(usingBackup: Bool) { storage.recover(usingBackup: usingBackup) }

    func save(title: String, address: String, editing id: UUID? = nil) throws {
        guard let url = Self.webURL(address), let host = url.host else { throw ValidationError.invalidURL }
        guard !items.contains(where: { $0.id != id && $0.url == url }) else { throw ValidationError.duplicateURL }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = ProjectBookmark(id: id ?? UUID(), title: name.isEmpty ? host : name, url: url)
        var next = items
        if let id {
            guard let index = items.firstIndex(where: { $0.id == id }) else { throw ValidationError.noLongerAvailable }
            next[index] = item
        } else {
            next.insert(item, at: 0)
        }
        guard storage.commit(next) else { throw CocoaError(.fileWriteUnknown) }
    }

    func remove(_ item: ProjectBookmark) {
        storage.commit(items.filter { $0.id != item.id })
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
}
