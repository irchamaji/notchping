import Darwin
import Foundation
import Observation
import OSLog

nonisolated enum AgentMonitorAlertEvent: Equatable, Sendable {
    case post(AgentAlert, stamp: Double)
    case clear(terminal: String, stamp: Double)
    case clearAll
}

/// Main-actor observable state machine managing active AI agent sessions received over the local Unix socket
/// and external local agent watchers (e.g. Herdr).
@Observable
final class AgentMonitor {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "AgentMonitor")

    private let _socketPath: String
    private var _server: AgentSocketServer?
    private var _expirationTask: Task<Void, Never>?
    private var _pidWatchers: [String: DispatchSourceProcess] = [:]
    private var _transitionCounter: UInt64 = 0

    private(set) var sessions: [String: AgentSession] = [:]
    private(set) var isListening = false
    private(set) var lastEventDate: Date?

    var onAlertEvent: ((AgentMonitorAlertEvent) -> Void)?

    var socketPath: String {
        _socketPath
    }

    init(socketPath: String = AgentSocketServer.defaultSocketPath()) {
        self._socketPath = socketPath
    }

    func start() {
        guard _server == nil else { return }
        let server = AgentSocketServer(socketPath: _socketPath) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.ingest(event)
            }
        }
        isListening = server.start()
        if isListening {
            _server = server
        }
    }

    func stop() {
        _server?.stop()
        _server = nil
        isListening = false
        _expirationTask?.cancel()
        _expirationTask = nil
        for source in _pidWatchers.values {
            source.cancel()
        }
        _pidWatchers.removeAll()
        sessions.removeAll()
    }

    /// Ingests a normalized agent lifecycle event, updating or clearing the corresponding session.
    func ingest(_ event: AgentEventPayload, now: Date = .now) {
        lastEventDate = now
        let key = event.source == "herdr"
            ? "herdr:\(event.sessionID)"
            : "\(event.agent.rawValue):\(event.sessionID)"

        if let existing = sessions[key], event.stamp > 0, existing.stamp > 0, event.stamp < existing.stamp {
            return
        }

        // Correlate across sources by PID so running Claude/Codex inside Herdr does not duplicate alerts.
        if let pid = event.pid {
            if event.source == "herdr" {
                let duplicateHookKeys = sessions.compactMap { existingKey, session in
                    (existingKey != key && session.source != "herdr" && session.pid == pid) ? existingKey : nil
                }
                for dupKey in duplicateHookKeys {
                    _removeSession(key: dupKey, stamp: event.stamp)
                }
            } else if sessions.values.contains(where: { $0.source == "herdr" && $0.pid == pid }) {
                return
            }
        }

        if event.state == .clear {
            _removeSession(key: key, stamp: event.stamp)
            return
        }

        let existing = sessions[key]
        let ttl = event.ttlSeconds ?? event.state.defaultTTLSeconds
        let expiresAt = now.addingTimeInterval(max(0.5, ttl))

        // Preserve project/space/tab/pid context from earlier events in the same session when follow-up hooks omit them.
        let resolvedProject = event.project ?? existing?.project
        let resolvedSpace = event.space ?? existing?.space
        let resolvedTab = event.tab ?? existing?.tab
        let resolvedPID = event.pid ?? existing?.pid
        let resolvedMessage: String? = (event.state == .running) ? nil : (event.message ?? existing?.message)
        let resolvedDisplayName = event.displayAgentName ?? existing?.displayAgentName
        let resolvedStamp = event.stamp > 0 ? event.stamp : (existing?.stamp ?? 0)

        let transitionID: UInt64
        if existing?.state != event.state {
            _transitionCounter &+= 1
            transitionID = _transitionCounter
        } else {
            transitionID = existing?.transitionID ?? {
                _transitionCounter &+= 1
                return _transitionCounter
            }()
        }

        let session = AgentSession(
            id: key,
            agent: event.agent,
            state: event.state,
            project: resolvedProject,
            label: event.label,
            pid: resolvedPID,
            updatedAt: now,
            expiresAt: expiresAt,
            transitionID: transitionID,
            space: resolvedSpace,
            tab: resolvedTab,
            message: resolvedMessage,
            source: event.source,
            stamp: resolvedStamp,
            displayAgentName: resolvedDisplayName
        )

        sessions[key] = session
        if let pid = resolvedPID, event.state != .done {
            _watchProcessExit(pid: pid, sessionKey: key)
        } else {
            _cancelPIDWatcher(for: key)
        }

        _scheduleNextExpiration(referenceNow: now)
        _emitAlertIfNeeded(previous: existing, current: session)
        Self._logger.debug("Agent event: \(key, privacy: .public) -> \(event.state.rawValue, privacy: .public)")
    }

    /// Removes any sessions whose TTL has passed.
    func pruneExpired(now: Date = .now) {
        let expiredKeys = sessions.compactMap { key, session in
            session.expiresAt <= now ? key : nil
        }
        guard !expiredKeys.isEmpty else {
            _scheduleNextExpiration(referenceNow: now)
            return
        }
        for key in expiredKeys {
            _removeSession(key: key)
        }
        _scheduleNextExpiration(referenceNow: now)
    }

    func clearSession(id: String) {
        _removeSession(key: id)
    }

    func clearAll() {
        for source in _pidWatchers.values {
            source.cancel()
        }
        _pidWatchers.removeAll()
        sessions.removeAll()
        _expirationTask?.cancel()
        _expirationTask = nil
        onAlertEvent?(.clearAll)
    }

    /// Active sessions ordered by priority descending, then most recently updated.
    var activeSessions: [AgentSession] {
        let now = Date.now
        return sessions.values
            .filter { $0.state != .clear && $0.expiresAt > now }
            .sorted { lhs, rhs in
                if lhs.state.signalPriority != rhs.state.signalPriority {
                    return lhs.state.signalPriority > rhs.state.signalPriority
                }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    var topSession: AgentSession? {
        activeSessions.first
    }

    private func _removeSession(key: String, stamp: Double = 0) {
        let removed = sessions.removeValue(forKey: key)
        _cancelPIDWatcher(for: key)
        if removed != nil {
            onAlertEvent?(.clear(terminal: key, stamp: stamp))
        }
    }

    private func _emitAlertIfNeeded(previous: AgentSession?, current: AgentSession) {
        switch current.state {
        case .running:
            if previous?.state != .running {
                onAlertEvent?(.clear(terminal: current.id, stamp: current.stamp))
            }
        case .clear:
            onAlertEvent?(.clear(terminal: current.id, stamp: current.stamp))
        case .attention, .error, .done:
            let changedState = previous?.state != current.state
            let updatedMessage = current.message != nil && previous?.message != current.message
            let updatedLabel = current.label != nil && previous?.label != current.label
            if changedState || updatedMessage || updatedLabel, let alert = current.toAlert() {
                onAlertEvent?(.post(alert, stamp: current.stamp))
            }
        }
    }

    private func _watchProcessExit(pid: Int32, sessionKey: String) {
        guard pid > 1 else { return }
        if _pidWatchers[sessionKey] != nil {
            return
        }
        // Verify process exists before watching.
        guard kill(pid, 0) == 0 || errno == EPERM else {
            return
        }

        let source = DispatchSource.makeProcessSource(
            identifier: pid,
            eventMask: .exit,
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Only clear running/attention states on exit; let a `.done` green sweep finish cleanly.
                if let current = self.sessions[sessionKey], current.state != .done {
                    self._removeSession(key: sessionKey)
                }
            }
        }
        _pidWatchers[sessionKey] = source
        source.resume()
    }

    private func _cancelPIDWatcher(for key: String) {
        if let watcher = _pidWatchers.removeValue(forKey: key) {
            watcher.cancel()
        }
    }

    private func _scheduleNextExpiration(referenceNow now: Date) {
        _expirationTask?.cancel()
        _expirationTask = nil

        guard let nextExpiry = sessions.values.map(\.expiresAt).min() else {
            return
        }

        let delaySeconds = max(0.05, nextExpiry.timeIntervalSince(now))
        _expirationTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delaySeconds))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.pruneExpired()
        }
    }
}
