import Darwin
import Foundation
import Observation
import OSLog

/// Main-actor observable state machine managing active AI agent sessions received over the local Unix socket.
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
        let key = "\(event.agent.rawValue):\(event.sessionID)"

        if event.state == .clear {
            _removeSession(key: key)
            return
        }

        let existing = sessions[key]
        let ttl = event.ttlSeconds ?? event.state.defaultTTLSeconds
        let expiresAt = now.addingTimeInterval(max(0.5, ttl))

        // Preserve project name from earlier events in the same session when a follow-up hook omits `cwd`.
        let resolvedProject = event.project ?? existing?.project
        let resolvedPID = event.pid ?? existing?.pid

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
            transitionID: transitionID
        )

        sessions[key] = session
        if let pid = resolvedPID, event.state != .done {
            _watchProcessExit(pid: pid, sessionKey: key)
        } else {
            _cancelPIDWatcher(for: key)
        }

        _scheduleNextExpiration(referenceNow: now)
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

    private func _removeSession(key: String) {
        sessions.removeValue(forKey: key)
        _cancelPIDWatcher(for: key)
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
