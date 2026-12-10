import Foundation

/// An AI agent notification queued for the expanding notch alert panel.
nonisolated struct AgentAlert: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    let kind: String
    let agent: String
    let space: String
    let tab: String
    let message: String
    let terminal: String
    var source: String = "socket"
    var agentKind: AgentKind = .generic
    var pid: Int32? = nil

    var blocked: Bool { kind == "blocked" || kind == "error" }
    var isError: Bool { kind == "error" }

    /// Sent by the Settings preview buttons; there is no backing agent session.
    var preview: Bool { terminal == "preview" }
}

/// Priority FIFO queue for notch alerts:
/// - "Needs you" (`blocked` / `error`) comes before "Finished" (`done`) and interrupts a shown "Finished".
/// - Within each priority tier, first come, first shown.
/// - At most one alert per `terminal` key exists in the queue at a time.
/// - While `held` is true (pointer hovering), the currently displayed alert is never swapped out.
nonisolated struct AlertQueue: Sendable {
    private(set) var current: AgentAlert?
    private(set) var waiting: [AgentAlert] = []
    private var latest: [String: Double] = [:]

    mutating func push(_ alert: AgentAlert, stamp: Double = 0, held: Bool = false) {
        guard accept(alert.terminal, stamp) else { return }
        waiting.removeAll { $0.terminal == alert.terminal }
        if current == nil || current?.terminal == alert.terminal {
            current = alert
        } else {
            insert(alert)
        }
        promote(held: held)
    }

    /// Removes any queued alert for `terminal`, advancing `current` unless the panel is held.
    mutating func clear(_ terminal: String, stamp: Double = 0, held: Bool = false) {
        guard accept(terminal, stamp) else { return }
        waiting.removeAll { $0.terminal == terminal }
        if current?.terminal == terminal && !held {
            advance()
        }
    }

    mutating func advance() {
        current = waiting.isEmpty ? nil : waiting.removeFirst()
    }

    mutating func clearAll() {
        current = nil
        waiting.removeAll()
    }

    /// A waiting blocked/error alert replaces a shown finished alert, putting the finished one back first in its tier.
    mutating func promote(held: Bool) {
        guard !held, let shown = current, !shown.blocked, waiting.first?.blocked == true else { return }
        current = waiting.removeFirst()
        insert(shown, first: true)
    }

    private mutating func insert(_ alert: AgentAlert, first: Bool = false) {
        let finished = waiting.firstIndex { !$0.blocked } ?? waiting.count
        let index = alert.blocked ? (first ? 0 : finished) : (first ? finished : waiting.count)
        waiting.insert(alert, at: index)
    }

    /// Prevents out-of-order stale events from overwriting or clearing newer ones.
    private mutating func accept(_ terminal: String, _ stamp: Double) -> Bool {
        guard stamp > 0 else { return true }
        guard stamp >= latest[terminal, default: 0] else { return false }
        latest[terminal] = stamp
        return true
    }
}
