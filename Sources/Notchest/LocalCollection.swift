import Foundation

/// Keep the v1 array format readable by earlier builds. Never silently replace
/// an unreadable list, a newer schema or changes from another app instance.
struct LocalCollection<Item: Codable & Identifiable> {
    enum Issue: Equatable { case unreadable, changed, saveFailed }

    private let defaults: UserDefaults
    private let key: String
    private let fields: Set<String>
    private let valid: ([Item]) -> Bool
    private var loaded: Data?
    private(set) var items: [Item] = []
    private(set) var issue: Issue?

    init(defaults: UserDefaults, key: String, fields: Set<String>, valid: @escaping ([Item]) -> Bool = { _ in true }) {
        self.defaults = defaults
        self.key = key
        self.fields = fields
        self.valid = valid
        reload()
    }

    private func decode(_ data: Data?) -> [Item]? {
        guard let data,
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              rows.allSatisfy({ fields.isSuperset(of: $0.keys) }),
              let decoded = try? JSONDecoder().decode([Item].self, from: data),
              Set(decoded.map(\.id)).count == decoded.count, valid(decoded) else { return nil }
        return decoded
    }

    private var backupKey: String { key + ".lastGood" }
    var canRestore: Bool { issue == .unreadable && decode(defaults.data(forKey: backupKey)) != nil }

    mutating func reload() {
        loaded = defaults.data(forKey: key)
        if let decoded = decode(loaded) {
            items = decoded
            issue = nil
            if defaults.data(forKey: backupKey) != loaded { defaults.set(loaded, forKey: backupKey) }
        } else if defaults.object(forKey: key) == nil && defaults.object(forKey: backupKey) == nil {
            items = []
            issue = nil
        } else {
            issue = .unreadable
        }
    }

    @discardableResult
    mutating func commit(_ next: [Item]) -> Bool {
        guard issue == nil else { return false }
        guard defaults.data(forKey: key) == loaded, loaded != nil || defaults.object(forKey: key) == nil else {
            issue = .changed
            return false
        }
        return write(next)
    }

    mutating func recover(usingBackup: Bool) {
        guard issue == .unreadable else { return }
        // The user may have repaired the original while the recovery prompt was open.
        if decode(defaults.data(forKey: key)) != nil { reload(); return }
        let next: [Item]
        if usingBackup {
            guard let backup = decode(defaults.data(forKey: backupKey)) else { return }
            next = backup
        } else {
            next = []
        }
        if let original = defaults.object(forKey: key) {
            let archive = key + ".recovery." + UUID().uuidString
            defaults.set(original, forKey: archive)
            guard defaults.object(forKey: archive) != nil else { issue = .saveFailed; return }
        }
        _ = write(next)
    }

    private mutating func write(_ next: [Item]) -> Bool {
        guard valid(next), Set(next.map(\.id)).count == next.count,
              let data = try? JSONEncoder().encode(next) else { issue = .saveFailed; return false }
        defaults.set(data, forKey: key)
        guard defaults.data(forKey: key) == data else { issue = .saveFailed; return false }
        defaults.set(data, forKey: backupKey)
        loaded = data
        items = next
        issue = nil
        return true
    }
}
