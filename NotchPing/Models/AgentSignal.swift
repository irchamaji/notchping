import Foundation

/// Known AI coding agent sources with display labels and hook identifiers.
nonisolated enum AgentKind: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case claude
    case gemini
    case antigravity
    case codex
    case cursor
    case generic = "agent"

    var displayName: String {
        switch self {
        case .claude:
            "Claude"
        case .gemini:
            "Gemini"
        case .antigravity:
            "Antigravity"
        case .codex:
            "Codex"
        case .cursor:
            "Cursor"
        case .generic:
            "Agent"
        }
    }

    static func parse(_ raw: String?) -> AgentKind {
        guard let raw else { return .generic }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "claude", "claude-code", "claudecode", "claude code":
            return .claude
        case "gemini", "gemini-cli", "geminicli":
            return .gemini
        case "antigravity", "agy":
            return .antigravity
        case "codex", "codex-cli", "openai-codex":
            return .codex
        case "cursor", "cursor-agent":
            return .cursor
        default:
            return .generic
        }
    }
}

/// Lifecycle state reported by an AI coding agent or CLI task.
nonisolated enum AgentState: String, Codable, Equatable, Hashable, Sendable {
    case running
    case attention
    case done
    case error
    case clear

    /// Default inactivity TTL so orphaned sessions never keep the notch lit forever.
    var defaultTTLSeconds: TimeInterval {
        switch self {
        case .running:
            1800 // 30 min
        case .attention:
            900  // 15 min
        case .done:
            4.5  // 2-wave burst (1.05s) + hold (0.7s) + fade (2.2s) + buffer
        case .error:
            15.0
        case .clear:
            0
        }
    }

    /// Priority rank inside the unified NotchSignalCompositor.
    var signalPriority: Int {
        switch self {
        case .attention, .error:
            NotchSignalPriority.AGENT_ATTENTION
        case .running:
            NotchSignalPriority.AGENT_RUNNING
        case .done:
            NotchSignalPriority.AGENT_DONE
        case .clear:
            NotchSignalPriority.IDLE
        }
    }

    var shortStatusLabel: String {
        switch self {
        case .running:
            "Running"
        case .attention:
            "Approval"
        case .done:
            "Done"
        case .error:
            "Error"
        case .clear:
            "Idle"
        }
    }

    static func parse(_ raw: String?) -> AgentState? {
        guard let raw else { return nil }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "running", "working", "thinking", "active", "start", "started", "in_progress":
            return .running
        case "attention", "approval", "permission", "waiting", "input", "needs_approval", "needs_input", "blocked", "needs_you", "needs-you", "question", "auth":
            return .attention
        case "done", "completed", "complete", "finished", "success", "stop", "stopped":
            return .done
        case "error", "failed", "failure":
            return .error
        case "clear", "idle", "end", "ended", "dismiss", "cancel", "cancelled":
            return .clear
        default:
            return nil
        }
    }
}

/// Normalized inbound event decoded from direct JSON, hooks, CLI, or external agent watchers.
nonisolated struct AgentEventPayload: Equatable, Sendable {
    let sessionID: String
    let agent: AgentKind
    let state: AgentState
    let project: String?
    let label: String?
    let pid: Int32?
    let ttlSeconds: TimeInterval?
    let space: String?
    let tab: String?
    let message: String?
    let source: String
    let stamp: Double
    let displayAgentName: String?

    init(
        sessionID: String,
        agent: AgentKind,
        state: AgentState,
        project: String?,
        label: String?,
        pid: Int32?,
        ttlSeconds: TimeInterval?,
        space: String? = nil,
        tab: String? = nil,
        message: String? = nil,
        source: String = "socket",
        stamp: Double = 0,
        displayAgentName: String? = nil
    ) {
        self.sessionID = sessionID
        self.agent = agent
        self.state = state
        self.project = project
        self.label = label
        self.pid = pid
        self.ttlSeconds = ttlSeconds
        self.space = space
        self.tab = tab
        self.message = message
        self.source = source
        self.stamp = stamp
        self.displayAgentName = displayAgentName
    }

    /// Parses either a direct event JSON payload or a raw Claude Code / Gemini CLI hook body
    /// combined with optional query parameters (`agent`, `state`, `kind`, `id`, `project`, `space`, `tab`, `message`, `label`, `pid`, `ttl`, `stamp`, `source`).
    static func parse(body: Data, query: [String: String] = [:]) -> AgentEventPayload? {
        let json: [String: Any]
        if body.isEmpty {
            json = [:]
        } else if let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            json = object
        } else if query["state"] != nil || query["kind"] != nil {
            // Preserve explicit query-parameter lifecycle events even if stdin was non-JSON or truncated.
            json = [:]
        } else {
            return nil
        }

        // Ignore Claude/Gemini idle reminder notifications when a session already finished.
        let notificationType = (json["notification_type"] as? String)
            ?? (json["type"] as? String)
            ?? query["notification_type"]
        if let notificationType {
            let lowered = notificationType.lowercased()
            if lowered == "idle_prompt" || lowered == "auth_success" {
                return nil
            }
        }

        let hookEvent = (json["hook_event_name"] as? String)
            ?? (json["hookEventName"] as? String)
        var rawState = query["state"]
            ?? (json["state"] as? String)
            ?? query["kind"]
            ?? (json["kind"] as? String)
            ?? _inferState(fromHookEvent: hookEvent, notificationType: notificationType)
        if hookEvent == "Stop" || rawState?.lowercased() == "done" {
            let terminationReason = _nonEmpty(json["terminationReason"] as? String)?.uppercased()
            if terminationReason == "USER_CANCELED" {
                rawState = "clear"
            } else if terminationReason == "ERROR" || _nonEmpty(json["error"] as? String) != nil {
                rawState = "error"
            }
        }
        guard let state = AgentState.parse(rawState) else {
            return nil
        }

        let explicitAgent = _nonEmpty(query["agent"]) ?? _nonEmpty(json["agent"] as? String)
        let rawSourceField = _nonEmpty(query["source"]) ?? _nonEmpty(json["source"] as? String)
        let rawAgent = explicitAgent ?? rawSourceField
        let agent = AgentKind.parse(rawAgent)
        let displayAgentName = explicitAgent

        let resolvedSource: String
        if let origin = _nonEmpty(query["origin"]) ?? _nonEmpty(json["origin"] as? String) {
            resolvedSource = origin
        } else if explicitAgent != nil, let rawSourceField {
            resolvedSource = rawSourceField.lowercased()
        } else {
            resolvedSource = "socket"
        }

        let rawPID = _parseInt32(query["pid"]) ?? _parseInt32(json["pid"])

        let rawSessionID = _nonEmpty(query["session_id"])
            ?? _nonEmpty(query["id"])
            ?? _nonEmpty(query["terminal"])
            ?? _nonEmpty(json["session_id"] as? String)
            ?? _nonEmpty(json["sessionId"] as? String)
            ?? _nonEmpty(json["conversationId"] as? String)
            ?? _nonEmpty(json["conversation_id"] as? String)
            ?? _nonEmpty(json["terminal"] as? String)
            ?? _nonEmpty(json["id"] as? String)
        let sessionID = rawSessionID ?? rawPID.map { "pid-\($0)" } ?? "default"

        let rawCWD = _nonEmpty(query["cwd"])
            ?? _nonEmpty(json["cwd"] as? String)
            ?? _nonEmpty((json["workspacePaths"] as? [String])?.first)
            ?? _nonEmpty((json["workspace_roots"] as? [String])?.first)
        let explicitProject = _nonEmpty(query["project"])
            ?? _nonEmpty(json["project"] as? String)
        let space = _nonEmpty(query["space"])
            ?? _nonEmpty(json["space"] as? String)
            ?? _nonEmpty(json["workspace"] as? String)
        let project = explicitProject ?? space ?? rawCWD.flatMap(_projectName(fromPath:))

        let tab = _nonEmpty(query["tab"])
            ?? _nonEmpty(json["tab"] as? String)
            ?? _nonEmpty(json["tab_name"] as? String)
            ?? _nonEmpty(json["tabName"] as? String)

        let message = _nonEmpty(query["message"])
            ?? _nonEmpty(json["message"] as? String)
            ?? _nonEmpty(json["msg"] as? String)
            ?? _nonEmpty(json["text"] as? String)
            ?? _nonEmpty(json["body"] as? String)
            ?? _nonEmpty(json["summary"] as? String)

        let rawTool = _nonEmpty(json["tool_name"] as? String)
            ?? _nonEmpty(json["toolName"] as? String)
            ?? _nonEmpty((json["toolCall"] as? [String: Any])?["name"] as? String)
        let explicitLabel = _nonEmpty(query["label"])
            ?? _nonEmpty(query["detail"])
            ?? _nonEmpty(json["label"] as? String)
            ?? _nonEmpty(json["detail"] as? String)
        let label = explicitLabel ?? rawTool

        let ttl = _parseDouble(query["ttl"]) ?? _parseDouble(json["ttl"])
        let stamp = _parseDouble(query["stamp"])
            ?? _parseDouble(json["stamp"])
            ?? _parseDouble(json["status_ms"])
            ?? 0

        return AgentEventPayload(
            sessionID: sessionID,
            agent: agent,
            state: state,
            project: project,
            label: label,
            pid: rawPID,
            ttlSeconds: ttl.flatMap { $0 > 0 ? $0 : nil },
            space: space,
            tab: tab,
            message: message,
            source: resolvedSource,
            stamp: max(0, stamp),
            displayAgentName: displayAgentName
        )
    }

    private static func _inferState(fromHookEvent hookEvent: String?, notificationType: String?) -> String? {
        if let notificationType {
            let lowered = notificationType.lowercased()
            if lowered.contains("permission") || lowered.contains("elicitation") || lowered.contains("approval") {
                return "attention"
            }
        }
        guard let hookEvent else { return nil }
        switch hookEvent {
        case "UserPromptSubmit", "PreToolUse", "PreInvocation", "PostToolUse", "BeforeAgent", "BeforeTool", "beforeSubmitPrompt":
            return "running"
        case "PermissionRequest", "Notification":
            return "attention"
        case "Stop", "AfterAgent", "stop", "afterAgentResponse":
            return "done"
        case "Interrupt", "SessionEnd":
            return "clear"
        default:
            return nil
        }
    }

    private static func _projectName(fromPath path: String) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let name = URL(fileURLWithPath: trimmed).lastPathComponent
        guard !name.isEmpty, name != "/" else { return nil }
        return name
    }

    private static func _nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func _parseInt32(_ value: Any?) -> Int32? {
        switch value {
        case let int as Int32:
            return int > 0 ? int : nil
        case let int as Int:
            return int > 0 ? Int32(clamping: int) : nil
        case let number as NSNumber:
            let int = number.intValue
            return int > 0 ? Int32(clamping: int) : nil
        case let str as String:
            guard let parsed = Int32(str.trimmingCharacters(in: .whitespacesAndNewlines)), parsed > 0 else {
                return nil
            }
            return parsed
        default:
            return nil
        }
    }

    private static func _parseDouble(_ value: Any?) -> Double? {
        switch value {
        case let double as Double:
            return double.isFinite ? double : nil
        case let int as Int:
            return Double(int)
        case let number as NSNumber:
            let double = number.doubleValue
            return double.isFinite ? double : nil
        case let str as String:
            guard let parsed = Double(str.trimmingCharacters(in: .whitespacesAndNewlines)), parsed.isFinite else {
                return nil
            }
            return parsed
        default:
            return nil
        }
    }
}

/// Active AI agent session tracked inside `AgentMonitor`.
nonisolated struct AgentSession: Identifiable, Equatable, Sendable {
    let id: String
    let agent: AgentKind
    let state: AgentState
    let project: String?
    let label: String?
    let pid: Int32?
    let updatedAt: Date
    let expiresAt: Date
    let transitionID: UInt64
    let space: String?
    let tab: String?
    let message: String?
    let source: String
    let stamp: Double
    let displayAgentName: String?

    init(
        id: String,
        agent: AgentKind,
        state: AgentState,
        project: String?,
        label: String?,
        pid: Int32?,
        updatedAt: Date,
        expiresAt: Date,
        transitionID: UInt64,
        space: String? = nil,
        tab: String? = nil,
        message: String? = nil,
        source: String = "socket",
        stamp: Double = 0,
        displayAgentName: String? = nil
    ) {
        self.id = id
        self.agent = agent
        self.state = state
        self.project = project
        self.label = label
        self.pid = pid
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
        self.transitionID = transitionID
        self.space = space
        self.tab = tab
        self.message = message
        self.source = source
        self.stamp = stamp
        self.displayAgentName = displayAgentName
    }

    func toAlert() -> AgentAlert? {
        let kind: String
        switch state {
        case .attention:
            kind = "blocked"
        case .error:
            kind = "error"
        case .done:
            kind = "done"
        case .running, .clear:
            return nil
        }

        let agentName = displayAgentName ?? agent.displayName
        let resolvedSpace = space ?? project ?? ""
        let resolvedMessage = message ?? label ?? ""

        return AgentAlert(
            kind: kind,
            agent: agentName,
            space: resolvedSpace,
            tab: tab ?? "",
            message: resolvedMessage,
            terminal: id,
            source: source,
            agentKind: agent,
            pid: pid
        )
    }

    /// Compact pill label shown beneath the notch, e.g. "Claude · Approval" or "Claude (ping)".
    var pillText: String {
        switch state {
        case .attention:
            if let project {
                return "\(agent.displayName) · \(project) · Approval"
            }
            return "\(agent.displayName) · Approval"
        case .error:
            if let project {
                return "\(agent.displayName) · \(project) · Error"
            }
            return "\(agent.displayName) · Error"
        case .done:
            if let project {
                return "\(agent.displayName) · \(project) · Done"
            }
            return "\(agent.displayName) · Done"
        case .running:
            if let project {
                return "\(agent.displayName) · \(project)"
            }
            if let label {
                return "\(agent.displayName) · \(label)"
            }
            return "\(agent.displayName) · Running"
        case .clear:
            return agent.displayName
        }
    }

    /// Descriptive row label for Settings and Menu Bar.
    var menuSummary: String {
        var parts = [agent.displayName]
        if let project {
            parts.append(project)
        }
        if let label, label != project {
            parts.append(label)
        }
        return "\(parts.joined(separator: " · ")) (\(state.shortStatusLabel))"
    }
}
