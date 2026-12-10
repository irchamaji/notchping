import Foundation
import Observation
import OSLog

/// Snapshot of a single Herdr terminal decoded from `hc events --json`.
nonisolated struct HerdrTerminalRecord: Equatable, Sendable {
    let address: String
    let parent: String?
    let lifecycleState: String
    let statusState: String?
    let statusApp: String?
    let statusMessage: String?
    let statusTitle: String?
    let statusMS: Double?
    let cwd: String?
    let whereLabel: String?
    let foregroundName: String?
    let foregroundPID: Int32?

    var isLive: Bool { lifecycleState == "live" }
    var isSubAgent: Bool {
        guard let parent else { return false }
        return !parent.isEmpty
    }
}

/// Pure stateful diff engine turning `hc events --json` snapshots into `AgentEventPayload` updates
/// without needing any Herdr JS mod.
nonisolated struct HerdrSnapshotTracker: Sendable {
    private static let busyStates: Set<String> = ["working", "blocked"]

    private var _seenStates: [String: String] = [:]
    private var _postedAddresses: Set<String> = []
    private var _hasBaseline = false

    struct DiffResult: Equatable, Sendable {
        let events: [AgentEventPayload]
        let screenReadRequests: [(address: String, statusState: String)]

        static func == (lhs: DiffResult, rhs: DiffResult) -> Bool {
            lhs.events == rhs.events
                && lhs.screenReadRequests.map(\.address) == rhs.screenReadRequests.map(\.address)
                && lhs.screenReadRequests.map(\.statusState) == rhs.screenReadRequests.map(\.statusState)
        }
    }

    mutating func currentState(for address: String) -> String? {
        _seenStates[address]
    }

    mutating func process(terminals: [HerdrTerminalRecord]) -> DiffResult {
        var events: [AgentEventPayload] = []
        var screenReads: [(address: String, statusState: String)] = []
        var liveAddresses = Set<String>()

        let isInitialSnapshot = !_hasBaseline
        _hasBaseline = true

        for terminal in terminals {
            guard terminal.isLive, !terminal.isSubAgent else { continue }
            liveAddresses.insert(terminal.address)

            let rawStatus = terminal.statusState?.lowercased()
            let previous = _seenStates[terminal.address]
            if let rawStatus {
                _seenStates[terminal.address] = rawStatus
            } else {
                _seenStates.removeValue(forKey: terminal.address)
            }

            guard rawStatus != previous else { continue }

            let mappedState: AgentState? = switch rawStatus {
            case "working": .running
            case "blocked": .attention
            case "error": .error
            case "done": .done
            case "idle", nil: nil
            default: nil
            }

            if let mappedState {
                // On the first snapshot when NotchPing starts, emit active working/blocked/error states,
                // but skip stale historical `done` states that finished before NotchPing launched.
                let shouldEmitDone = !isInitialSnapshot && Self.busyStates.contains(previous ?? "")
                if mappedState == .done && !shouldEmitDone {
                    continue
                }

                if mappedState == .attention || mappedState == .error || mappedState == .done {
                    _postedAddresses.insert(terminal.address)
                    if terminal.statusMessage?.isEmpty != false && (mappedState == .attention || mappedState == .done) {
                        screenReads.append((terminal.address, rawStatus ?? mappedState.rawValue))
                    }
                } else {
                    _postedAddresses.remove(terminal.address)
                }

                events.append(Self.payload(for: terminal, state: mappedState))
            } else if previous != nil {
                _postedAddresses.remove(terminal.address)
                events.append(Self.payload(for: terminal, state: .clear))
            }
        }

        for address in Array(_seenStates.keys) where !liveAddresses.contains(address) {
            _seenStates.removeValue(forKey: address)
            _postedAddresses.remove(address)
            events.append(
                AgentEventPayload(
                    sessionID: address,
                    agent: .generic,
                    state: .clear,
                    project: nil,
                    label: nil,
                    pid: nil,
                    ttlSeconds: nil,
                    source: "herdr",
                    stamp: Date.now.timeIntervalSince1970 * 1000
                )
            )
        }

        return DiffResult(events: events, screenReadRequests: screenReads)
    }

    mutating func reset() {
        _seenStates.removeAll()
        _postedAddresses.removeAll()
        _hasBaseline = false
    }

    static func payload(
        for terminal: HerdrTerminalRecord,
        state: AgentState,
        parsedScreenMessage: String? = nil
    ) -> AgentEventPayload {
        let (space, tab) = HerdrScreenParser.parseWhere(terminal.whereLabel)
        let project = space ?? terminal.cwd.flatMap { path -> String? in
            let name = URL(fileURLWithPath: path).lastPathComponent
            return (name.isEmpty || name == "/") ? nil : name
        }
        let rawApp = terminal.statusApp ?? terminal.foregroundName
        let agent = AgentKind.parse(rawApp)
        let displayAgent = _prettyAgentName(rawApp: rawApp, fallback: agent)
        let message = _nonEmpty(parsedScreenMessage)
            ?? _nonEmpty(terminal.statusMessage)
            ?? _nonEmpty(terminal.statusTitle)

        return AgentEventPayload(
            sessionID: terminal.address,
            agent: agent,
            state: state,
            project: project,
            label: terminal.statusTitle,
            pid: terminal.foregroundPID,
            ttlSeconds: nil,
            space: space,
            tab: tab,
            message: message,
            source: "herdr",
            stamp: terminal.statusMS ?? (Date.now.timeIntervalSince1970 * 1000),
            displayAgentName: displayAgent
        )
    }

    static func parseTerminals(fromEventLine line: String) -> [HerdrTerminalRecord]? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawTerminals = json["terminals"] as? [[String: Any]] else {
            return nil
        }

        return rawTerminals.compactMap { item in
            guard let address = item["address"] as? String, !address.isEmpty else { return nil }
            let state = (item["state"] as? String) ?? "live"
            let parent = item["parent"] as? String
            let status = item["status"] as? [String: Any]
            let labels = item["labels"] as? [String: String]
            let foreground = item["foreground"] as? [String: Any]

            let pidValue: Int32? = switch foreground?["pid"] {
            case let value as Int32: value > 0 ? value : nil
            case let value as Int: value > 0 ? Int32(clamping: value) : nil
            case let value as NSNumber: value.intValue > 0 ? Int32(clamping: value.intValue) : nil
            default: nil
            }

            let statusMS: Double? = switch item["status_ms"] {
            case let value as Double: value
            case let value as Int: Double(value)
            case let value as NSNumber: value.doubleValue
            default: nil
            }

            return HerdrTerminalRecord(
                address: address,
                parent: parent,
                lifecycleState: state,
                statusState: status?["state"] as? String,
                statusApp: status?["app"] as? String,
                statusMessage: status?["msg"] as? String,
                statusTitle: status?["title"] as? String,
                statusMS: statusMS,
                cwd: item["cwd"] as? String,
                whereLabel: labels?["where"],
                foregroundName: foreground?["name"] as? String,
                foregroundPID: pidValue
            )
        }
    }

    private static func _prettyAgentName(rawApp: String?, fallback: AgentKind) -> String {
        guard let raw = _nonEmpty(rawApp) else { return fallback.displayName }
        switch raw.lowercased() {
        case "claude", "claude-code", "claudecode":
            return "Claude Code"
        case "codex", "codex-cli", "openai-codex":
            return "Codex"
        case "antigravity", "agy":
            return "Antigravity"
        case "gemini", "gemini-cli", "geminicli":
            return "Gemini"
        case "cursor", "cursor-agent":
            return "Cursor"
        default:
            return fallback == .generic ? raw : fallback.displayName
        }
    }

    private static func _nonEmpty(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

/// Subscribes directly to Herdr's `hc events --json` stream without requiring any Herdr JS mod,
/// forwarding normalized agent lifecycle events into `AgentMonitor`.
@Observable
final class HerdrMonitor {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "HerdrMonitor")
    private nonisolated static let SCREEN_READ_LINES = 80

    private let _agentMonitor: AgentMonitor
    private let _hcExecutableOverride: URL?
    private var _runnerTask: Task<Void, Never>?
    private var _activeProcess: Process?
    private var _tracker = HerdrSnapshotTracker()
    private var _latestTerminals: [String: HerdrTerminalRecord] = [:]

    private(set) var isConnected = false
    private(set) var isCLIAvailable = false

    init(agentMonitor: AgentMonitor, hcExecutableURL: URL? = nil) {
        self._agentMonitor = agentMonitor
        self._hcExecutableOverride = hcExecutableURL
        self.isCLIAvailable = Self.findHCExecutable(override: hcExecutableURL) != nil
    }

    static func findHCExecutable(override: URL? = nil, fileManager: FileManager = .default) -> URL? {
        if let override {
            return fileManager.isExecutableFile(atPath: override.path) ? override : nil
        }
        let home = fileManager.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent(".local/bin/hc"),
            URL(fileURLWithPath: "/opt/homebrew/bin/hc"),
            URL(fileURLWithPath: "/usr/local/bin/hc"),
        ]
        return candidates.first { fileManager.isExecutableFile(atPath: $0.path) }
    }

    func start() {
        guard _runnerTask == nil else { return }
        guard let executable = Self.findHCExecutable(override: _hcExecutableOverride) else {
            isCLIAvailable = false
            isConnected = false
            return
        }
        isCLIAvailable = true

        _runnerTask = Task { [weak self] in
            var backoffSeconds: Double = 3
            while let self, !Task.isCancelled {
                let connected = await self._runEventsLoop(executable: executable)
                if Task.isCancelled { break }
                self.isConnected = false
                self._tracker.reset()
                backoffSeconds = connected ? 3 : min(30, backoffSeconds * 2)
                do {
                    try await Task.sleep(for: .seconds(backoffSeconds))
                } catch {
                    break
                }
            }
        }
    }

    func stop() {
        _runnerTask?.cancel()
        _runnerTask = nil
        if let process = _activeProcess, process.isRunning {
            process.terminate()
        }
        _activeProcess = nil
        _tracker.reset()
        _latestTerminals.removeAll()
        isConnected = false
    }

    private func _runEventsLoop(executable: URL) async -> Bool {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["events", "--json"]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            Self._logger.debug("hc events failed to start: \(error.localizedDescription, privacy: .public)")
            return false
        }

        _activeProcess = process
        var receivedAnySnapshot = false

        defer {
            if process.isRunning {
                process.terminate()
            }
            if _activeProcess === process {
                _activeProcess = nil
            }
        }

        do {
            for try await line in stdout.fileHandleForReading.bytes.lines {
                if Task.isCancelled { break }
                guard let terminals = HerdrSnapshotTracker.parseTerminals(fromEventLine: line) else {
                    continue
                }
                if !receivedAnySnapshot {
                    receivedAnySnapshot = true
                    isConnected = true
                }
                _handleTerminals(terminals, executable: executable)
            }
        } catch {
            if !Task.isCancelled {
                Self._logger.debug("hc events stream ended: \(error.localizedDescription, privacy: .public)")
            }
        }

        return receivedAnySnapshot
    }

    private func _handleTerminals(_ terminals: [HerdrTerminalRecord], executable: URL) {
        for terminal in terminals {
            _latestTerminals[terminal.address] = terminal
        }
        let diff = _tracker.process(terminals: terminals)
        for event in diff.events {
            _agentMonitor.ingest(event)
        }
        for request in diff.screenReadRequests {
            _fetchScreenSummary(address: request.address, expectedState: request.statusState, executable: executable)
        }
    }

    private func _fetchScreenSummary(address: String, expectedState: String, executable: URL) {
        Task { [weak self] in
            let screen = await Task.detached(priority: .utility) {
                Self._readScreen(address: address, executable: executable)
            }.value
            guard let self,
                  !Task.isCancelled,
                  let screen,
                  self._tracker.currentState(for: address) == expectedState,
                  let summary = HerdrScreenParser.message(forState: expectedState, screen: screen),
                  let terminal = self._latestTerminals[address] else {
                return
            }
            let mappedState: AgentState = switch expectedState {
            case "blocked": .attention
            case "error": .error
            case "done": .done
            default: .done
            }
            let enriched = HerdrSnapshotTracker.payload(
                for: terminal,
                state: mappedState,
                parsedScreenMessage: summary
            )
            self._agentMonitor.ingest(enriched)
        }
    }

    private nonisolated static func _readScreen(address: String, executable: URL) -> String? {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["read", address, "--lines", String(SCREEN_READ_LINES)]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
