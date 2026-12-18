import Foundation

/// One pending action at a time. Callers supply monotonic time and the actual pointer position.
struct IslandPointerPolicy {
    enum Action { case open, close }

    private(set) var deadline: TimeInterval?
    private(set) var waitingForExit = false
    private var typingUntil: TimeInterval?
    private var navigationUntil: TimeInterval?
    var needsCompactTracking: Bool { waitingForExit || deadline != nil }

    mutating func transitioned(expanded: Bool, inside: Bool, now: TimeInterval) {
        // A click or Escape can collapse the island with the pointer still on the header.
        waitingForExit = !expanded && inside
        deadline = expanded && !inside ? now + 3 : nil
        typingUntil = nil
        navigationUntil = nil
    }

    mutating func receivedEditorKey(at now: TimeInterval) {
        typingUntil = now + 2.5
    }

    mutating func receivedNavigationKey(at now: TimeInterval) {
        navigationUntil = now + 3
    }

    mutating func evaluate(expanded: Bool, inside: Bool, hoverEnabled: Bool, holdOpen: Bool,
                           editorFocused: Bool = false, now: TimeInterval) -> Action? {
        if !inside { waitingForExit = false }
        if inside || !expanded { navigationUntil = nil }
        let pending: Action
        if expanded && !inside && !holdOpen {
            pending = .close
        } else if !expanded && inside && hoverEnabled && !waitingForExit {
            pending = .open
        } else {
            deadline = nil
            return nil
        }
        let due = deadline ?? now + (pending == .open ? 0.18 : 0.60)
        deadline = due
        guard now >= due else { return nil }
        if pending == .close, let next = nextCheck(editorFocused: editorFocused), now < next { return nil }
        deadline = nil
        return pending
    }

    func nextCheck(editorFocused: Bool) -> TimeInterval? {
        guard let deadline else { return nil }
        let typingDeadline = editorFocused ? typingUntil ?? deadline : deadline
        return max(deadline, typingDeadline, navigationUntil ?? deadline)
    }
}
