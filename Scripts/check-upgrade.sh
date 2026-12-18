#!/bin/zsh
# Use the actual v0.8.1 readers and writers against a throwaway settings domain.
set -euo pipefail
cd "${0:A:h}/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/notchest-upgrade.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
for name in PlannerModel ProjectBookmarks WorkspacePreferences IslandSizing; do
  git show "v0.8.1:Sources/Notchest/$name.swift" > "$scratch/$name.swift"
done
cat >"$scratch/Probe.swift" <<'SWIFT'
import Foundation
@main struct Probe {
    @MainActor static func main() throws {
        let suite = "dev.notchest.legacy.\(UUID())"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let file = URL(fileURLWithPath: CommandLine.arguments[2])
        if CommandLine.arguments[1] == "save" {
            let planner = PlannerModel(defaults: prefs)
            planner.add(title: "تجربة 081", dueDate: Date(timeIntervalSince1970: 1700000000))
            try ProjectBookmarks(defaults: prefs).save(title: "Guide", address: "https://example.org/guide")
            prefs.set(try JSONEncoder().encode(WorkspacePreferences(cards: [.planner, .usage], backgroundOpacity: 0.37)), forKey: "workspace")
            prefs.set(try JSONEncoder().encode(IslandPreferences(expandedWidth: 905, motion: .gentle)), forKey: "islandPreferences")
            prefs.set(true, forKey: "arabic")
            prefs.set("lime", forKey: "accentTheme")
            try PropertyListSerialization.data(fromPropertyList: prefs.persistentDomain(forName: suite)!, format: .binary, options: 0).write(to: file)
        } else {
            let data = try Data(contentsOf: file)
            let original = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
            prefs.setPersistentDomain(original, forName: suite)
            let planner = PlannerModel(defaults: prefs)
            let bookmarks = ProjectBookmarks(defaults: prefs)
            let workspace = try JSONDecoder().decode(WorkspacePreferences.self, from: prefs.data(forKey: "workspace")!)
            let island = try JSONDecoder().decode(IslandPreferences.self, from: prefs.data(forKey: "islandPreferences")!)
            precondition(planner.tasks.map(\.title) == ["تجربة 081"])
            precondition(planner.tasks.first?.dueDate == Date(timeIntervalSince1970: 1700000000))
            precondition(bookmarks.items.map(\.url.absoluteString) == ["https://example.org/guide"])
            precondition(workspace.cards == [.planner, .usage] && workspace.backgroundOpacity == 0.37)
            precondition(island.expandedWidth == 905 && island.motion == .gentle)
            precondition(prefs.bool(forKey: "arabic") && prefs.string(forKey: "accentTheme") == "lime")
            print("0.8.1 read restored tasks, bookmarks and preferences")
        }
    }
}
SWIFT
swiftc -parse-as-library "$scratch"/*.swift -o "$scratch/legacy"
"$scratch/legacy" save "$scratch/backup"
NOTCHEST_UPGRADE_FIXTURE="$scratch" swift test --filter WorkspaceReleaseTests.testUpgradeFrom081
"$scratch/legacy" read "$scratch/restored"
