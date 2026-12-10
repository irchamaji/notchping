import Foundation

/// Supported AI coding agents for one-click hook installation in Settings.
nonisolated enum AgentIntegration: String, CaseIterable, Identifiable, Sendable {
    case claudeCode
    case geminiCLI
    case antigravity
    case codex
    case cursor

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claudeCode:
            "Claude Code"
        case .geminiCLI:
            "Gemini CLI"
        case .antigravity:
            "Antigravity"
        case .codex:
            "Codex"
        case .cursor:
            "Cursor"
        }
    }

    var configDisplayPath: String {
        switch self {
        case .claudeCode:
            "~/.claude/settings.json"
        case .geminiCLI:
            "~/.gemini/settings.json"
        case .antigravity:
            "~/.gemini/config/hooks.json"
        case .codex:
            "~/.codex/hooks.json"
        case .cursor:
            "~/.cursor/hooks.json"
        }
    }

    var agentArgument: String {
        switch self {
        case .claudeCode:
            "claude"
        case .geminiCLI:
            "gemini"
        case .antigravity:
            "antigravity"
        case .codex:
            "codex"
        case .cursor:
            "cursor"
        }
    }

    /// Top-level JSON key holding the event map (`hooks` for Claude/Gemini/Codex/Cursor, named hook key for Antigravity).
    var rootHooksKey: String {
        switch self {
        case .claudeCode, .geminiCLI, .codex, .cursor:
            "hooks"
        case .antigravity:
            "notchping"
        }
    }

    struct HookSpec: Equatable, Sendable {
        let eventName: String
        let state: String
        let matcher: String?
        let isGrouped: Bool

        init(eventName: String, state: String, matcher: String? = nil, isGrouped: Bool = true) {
            self.eventName = eventName
            self.state = state
            self.matcher = matcher
            self.isGrouped = isGrouped
        }
    }

    var hookSpecs: [HookSpec] {
        switch self {
        case .claudeCode:
            [
                HookSpec(eventName: "UserPromptSubmit", state: "running"),
                HookSpec(eventName: "PreToolUse", state: "running"),
                HookSpec(eventName: "PermissionRequest", state: "attention"),
                HookSpec(
                    eventName: "Notification",
                    state: "attention",
                    matcher: "permission_prompt|elicitation_dialog"
                ),
                HookSpec(eventName: "Stop", state: "done"),
                HookSpec(eventName: "SessionEnd", state: "clear"),
            ]
        case .geminiCLI:
            [
                HookSpec(eventName: "BeforeAgent", state: "running"),
                HookSpec(eventName: "BeforeTool", state: "running"),
                HookSpec(eventName: "Notification", state: "attention"),
                HookSpec(eventName: "AfterAgent", state: "done"),
                HookSpec(eventName: "SessionEnd", state: "clear"),
            ]
        case .antigravity:
            [
                HookSpec(eventName: "PreInvocation", state: "running", isGrouped: false),
                HookSpec(eventName: "PostToolUse", state: "running", matcher: "*", isGrouped: true),
                HookSpec(eventName: "Stop", state: "done", isGrouped: false),
            ]
        case .codex:
            [
                HookSpec(eventName: "UserPromptSubmit", state: "running"),
                HookSpec(eventName: "PreToolUse", state: "running"),
                HookSpec(eventName: "PermissionRequest", state: "attention"),
                HookSpec(eventName: "Stop", state: "done"),
                HookSpec(eventName: "Interrupt", state: "clear"),
                HookSpec(eventName: "SessionEnd", state: "clear"),
            ]
        case .cursor:
            [
                HookSpec(eventName: "beforeSubmitPrompt", state: "running", isGrouped: false),
                HookSpec(eventName: "afterAgentResponse", state: "done", isGrouped: false),
                HookSpec(eventName: "stop", state: "done", isGrouped: false),
            ]
        }
    }
}

nonisolated enum AgentHookStatus: Equatable, Sendable {
    case notInstalled
    case installed
    case error(String)
}

/// Manages helper scripts (`notch-agent-hook.sh`, `notchctl`) and non-destructive JSON hook installation
/// for Claude Code (`~/.claude/settings.json`), Gemini CLI (`~/.gemini/settings.json`),
/// Antigravity (`~/.gemini/config/hooks.json`), and Codex (`~/.codex/hooks.json`).
nonisolated struct AgentHookInstaller: Sendable {
    static let HOOK_SCRIPT_FILENAME = "notch-agent-hook.sh"
    static let CLI_SCRIPT_FILENAME = "notchctl"

    let supportDirectory: URL
    let homeDirectory: URL
    let socketPath: String

    init(
        supportDirectory: URL? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        socketPath: String = AgentSocketServer.defaultSocketPath()
    ) {
        if let supportDirectory {
            self.supportDirectory = supportDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? homeDirectory.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.supportDirectory = appSupport.appendingPathComponent("NotchPing", isDirectory: true)
        }
        self.homeDirectory = homeDirectory
        self.socketPath = socketPath
    }

    var hookScriptURL: URL {
        supportDirectory.appendingPathComponent(Self.HOOK_SCRIPT_FILENAME)
    }

    var cliScriptURL: URL {
        supportDirectory.appendingPathComponent(Self.CLI_SCRIPT_FILENAME)
    }

    func settingsURL(for integration: AgentIntegration) -> URL {
        switch integration {
        case .claudeCode:
            homeDirectory
                .appendingPathComponent(".claude", isDirectory: true)
                .appendingPathComponent("settings.json")
        case .geminiCLI:
            homeDirectory
                .appendingPathComponent(".gemini", isDirectory: true)
                .appendingPathComponent("settings.json")
        case .antigravity:
            homeDirectory
                .appendingPathComponent(".gemini", isDirectory: true)
                .appendingPathComponent("config", isDirectory: true)
                .appendingPathComponent("hooks.json")
        case .codex:
            homeDirectory
                .appendingPathComponent(".codex", isDirectory: true)
                .appendingPathComponent("hooks.json")
        case .cursor:
            homeDirectory
                .appendingPathComponent(".cursor", isDirectory: true)
                .appendingPathComponent("hooks.json")
        }
    }

    /// Writes or updates `notch-agent-hook.sh` and `notchctl` with executable permissions (`0755`).
    func ensureHelperScriptsInstalled() throws {
        let fm = FileManager.default
        try fm.createDirectory(
            at: supportDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        try _writeExecutableScript(content: _hookScriptContent(), to: hookScriptURL)
        try _writeExecutableScript(content: _cliScriptContent(), to: cliScriptURL)
    }

    /// Checks whether all required NotchPing hooks are currently present in the agent's settings JSON.
    func status(for integration: AgentIntegration) -> AgentHookStatus {
        let url = settingsURL(for: integration)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .notInstalled
        }

        do {
            let root = try _readJSONObject(at: url)
            guard let hooks = root[integration.rootHooksKey] as? [String: Any] else {
                return .notInstalled
            }

            let allPresent = integration.hookSpecs.allSatisfy { spec in
                guard let entries = hooks[spec.eventName] as? [[String: Any]] else {
                    return false
                }
                return entries.contains { _entryContainsManagedHook($0, isGrouped: spec.isGrouped) }
            }
            return allPresent ? .installed : .notInstalled
        } catch {
            return .error(error.localizedDescription)
        }
    }

    /// Safely merges NotchPing hook entries into the agent's settings JSON without touching unrelated settings.
    func install(for integration: AgentIntegration) throws {
        try ensureHelperScriptsInstalled()

        let url = settingsURL(for: integration)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var root = FileManager.default.fileExists(atPath: url.path)
            ? try _readJSONObject(at: url)
            : [:]
        var hooks = (root[integration.rootHooksKey] as? [String: Any]) ?? [:]

        for spec in integration.hookSpecs {
            var entries = (hooks[spec.eventName] as? [[String: Any]]) ?? []
            // Remove any previous NotchPing entry for this event before appending the fresh one.
            entries.removeAll { _entryContainsManagedHook($0, isGrouped: spec.isGrouped) }

            let command = "\"\(hookScriptURL.path)\" \(integration.agentArgument) \(spec.state)"
            entries.append(_makeHookEntry(for: spec, command: command))
            hooks[spec.eventName] = entries
        }

        if integration == .cursor, root["version"] == nil {
            root["version"] = 1
        }
        root[integration.rootHooksKey] = hooks
        try _writeJSONObject(root, to: url)
    }

    /// Removes only NotchPing-managed hook entries while preserving all user hooks and settings.
    func uninstall(for integration: AgentIntegration) throws {
        let url = settingsURL(for: integration)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return
        }

        var root = try _readJSONObject(at: url)
        guard var hooks = root[integration.rootHooksKey] as? [String: Any] else {
            return
        }

        for spec in integration.hookSpecs {
            guard var entries = hooks[spec.eventName] as? [[String: Any]] else {
                continue
            }
            entries.removeAll { _entryContainsManagedHook($0, isGrouped: spec.isGrouped) }
            if entries.isEmpty {
                hooks.removeValue(forKey: spec.eventName)
            } else {
                hooks[spec.eventName] = entries
            }
        }

        if hooks.isEmpty {
            root.removeValue(forKey: integration.rootHooksKey)
        } else {
            root[integration.rootHooksKey] = hooks
        }

        try _writeJSONObject(root, to: url)
    }

    var cliExampleCommand: String {
        "\"\(cliScriptURL.path)\" wrap --label \"Build\" -- sleep 5"
    }

    private func _makeHookEntry(for spec: AgentIntegration.HookSpec, command: String) -> [String: Any] {
        let handler: [String: Any] = [
            "type": "command",
            "command": command,
        ]
        guard spec.isGrouped else {
            return handler
        }
        var group: [String: Any] = ["hooks": [handler]]
        if let matcher = spec.matcher {
            group["matcher"] = matcher
        }
        return group
    }

    private func _entryContainsManagedHook(_ entry: [String: Any], isGrouped: Bool) -> Bool {
        if !isGrouped {
            guard let command = entry["command"] as? String else { return false }
            return command.contains(Self.HOOK_SCRIPT_FILENAME)
        }
        guard let innerHooks = entry["hooks"] as? [[String: Any]] else {
            return false
        }
        return innerHooks.contains { hook in
            guard let command = hook["command"] as? String else { return false }
            return command.contains(Self.HOOK_SCRIPT_FILENAME)
        }
    }

    private func _readJSONObject(at url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        if data.isEmpty {
            return [:]
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(
                domain: "dev.ircham.NotchPing.AgentHookInstaller",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Settings file is not a valid JSON object."]
            )
        }
        return object
    }

    private func _writeJSONObject(_ object: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        var withNewline = data
        withNewline.append(0x0A)
        try withNewline.write(to: url, options: .atomic)
    }

    private func _writeExecutableScript(content: String, to url: URL) throws {
        try Data(content.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func _hookScriptContent() -> String {
        let escapedSocket = _shellDoubleQuoted(socketPath)
        return """
        #!/bin/sh
        # Managed by NotchPing. Forwards Claude Code / Gemini CLI / Antigravity / Codex hook payloads to NotchPing's local Unix socket.
        AGENT="${1:-agent}"
        STATE="${2:-running}"
        SOCK="\(escapedSocket)"
        if [ -S "$SOCK" ]; then
          if [ -t 0 ]; then
            /usr/bin/curl -sS --max-time 1.0 --unix-socket "$SOCK" \\
              -X POST "http://localhost/hook" \\
              --url-query "agent=${AGENT}" \\
              --url-query "state=${STATE}" \\
              --url-query "pid=${PPID}" \\
              -H "Expect:" \\
              -H "Content-Type: application/json" \\
              --data '{}' >/dev/null 2>&1 || true
          else
            /usr/bin/curl -sS --max-time 1.0 --unix-socket "$SOCK" \\
              -X POST "http://localhost/hook" \\
              --url-query "agent=${AGENT}" \\
              --url-query "state=${STATE}" \\
              --url-query "pid=${PPID}" \\
              -H "Expect:" \\
              -H "Content-Type: application/json" \\
              --data-binary @- >/dev/null 2>&1 || true
          fi
        fi
        # Antigravity parses hook stdout strictly as protojson JSON.
        if [ "$AGENT" = "antigravity" ]; then
          printf '{}\\n'
        elif [ "$AGENT" = "cursor" ]; then
          printf '{"continue":true}\\n'
        fi
        exit 0
        """
    }

    private func _cliScriptContent() -> String {
        let escapedSocket = _shellDoubleQuoted(socketPath)
        return """
        #!/bin/sh
        # Managed by NotchPing. Generic CLI for sending AI agent or task status signals to the notch overlay.
        set -eu

        SOCK="\(escapedSocket)"

        usage() {
          cat <<'EOF'
        Usage:
          notchctl <running|attention|done|error|clear> [--label TEXT] [--message TEXT] [--project NAME] [--space NAME] [--tab NAME] [--agent NAME] [--id ID] [--ttl SEC]
          notchctl wrap [--label TEXT] [--project NAME] [--agent NAME] [--id ID] -- <command...>
          notchctl health
        EOF
        }

        send_event() {
          _state="$1"
          _agent="$2"
          _id="$3"
          _project="$4"
          _label="$5"
          _pid="$6"
          _ttl="$7"
          _message="${8:-}"
          _space="${9:-}"
          _tab="${10:-}"

          [ -S "$SOCK" ] || return 0

          set -- /usr/bin/curl -sS --max-time 1.0 --unix-socket "$SOCK" -X POST "http://localhost/event"
          set -- "$@" --url-query "state=${_state}"
          set -- "$@" --url-query "agent=${_agent}"
          [ -n "$_id" ] && set -- "$@" --url-query "id=${_id}"
          [ -n "$_project" ] && set -- "$@" --url-query "project=${_project}"
          [ -n "$_label" ] && set -- "$@" --url-query "label=${_label}"
          [ -n "$_pid" ] && set -- "$@" --url-query "pid=${_pid}"
          [ -n "$_ttl" ] && set -- "$@" --url-query "ttl=${_ttl}"
          [ -n "$_message" ] && set -- "$@" --url-query "message=${_message}"
          [ -n "$_space" ] && set -- "$@" --url-query "space=${_space}"
          [ -n "$_tab" ] && set -- "$@" --url-query "tab=${_tab}"
          set -- "$@" -H "Expect:" -H "Content-Type: application/json" --data '{}'

          "$@" >/dev/null 2>&1 || true
        }

        if [ $# -lt 1 ]; then
          usage
          exit 1
        fi

        CMD="$1"
        shift

        if [ "$CMD" = "health" ]; then
          [ -S "$SOCK" ] || { echo "NotchPing socket not found at $SOCK"; exit 1; }
          /usr/bin/curl -sS --max-time 0.5 --unix-socket "$SOCK" "http://localhost/health"
          echo ""
          exit 0
        fi

        if [ "$CMD" = "-h" ] || [ "$CMD" = "--help" ] || [ "$CMD" = "help" ]; then
          usage
          exit 0
        fi

        AGENT="agent"
        SESSION_ID="cli-$$"
        PROJECT="$(basename "$PWD")"
        SPACE=""
        TAB=""
        LABEL=""
        MESSAGE=""
        TTL=""

        while [ $# -gt 0 ]; do
          case "$1" in
            --agent) AGENT="$2"; shift 2 ;;
            --id|--session) SESSION_ID="$2"; shift 2 ;;
            --project) PROJECT="$2"; shift 2 ;;
            --space) SPACE="$2"; shift 2 ;;
            --tab) TAB="$2"; shift 2 ;;
            --label) LABEL="$2"; shift 2 ;;
            --message) MESSAGE="$2"; shift 2 ;;
            --ttl) TTL="$2"; shift 2 ;;
            --) shift; break ;;
            *) break ;;
          esac
        done

        if [ "$CMD" = "wrap" ]; then
          if [ $# -eq 0 ]; then
            echo "Error: missing command after --" >&2
            usage >&2
            exit 1
          fi
          [ -z "$LABEL" ] && LABEL="$1"
          cleanup_interrupt() {
            send_event "clear" "$AGENT" "$SESSION_ID" "$PROJECT" "$LABEL" "" ""
            exit 130
          }
          trap cleanup_interrupt INT TERM
          send_event "running" "$AGENT" "$SESSION_ID" "$PROJECT" "$LABEL" "$$" "$TTL"
          set +e
          "$@"
          STATUS=$?
          set -e
          trap - INT TERM
          if [ "$STATUS" -eq 0 ]; then
            send_event "done" "$AGENT" "$SESSION_ID" "$PROJECT" "$LABEL" "" ""
          else
            send_event "error" "$AGENT" "$SESSION_ID" "$PROJECT" "$LABEL" "" ""
          fi
          exit "$STATUS"
        fi

        case "$CMD" in
          running|attention|done|error|clear)
            # For one-shot invocations without explicit --id, use a stable default ID per agent.
            if [ "$SESSION_ID" = "cli-$$" ]; then
              SESSION_ID="cli-default"
            fi
            send_event "$CMD" "$AGENT" "$SESSION_ID" "$PROJECT" "$LABEL" "" "$TTL" "$MESSAGE" "$SPACE" "$TAB"
            ;;
          *)
            echo "Unknown command: $CMD" >&2
            usage >&2
            exit 1
            ;;
        esac
        """
    }

    private func _shellDoubleQuoted(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "$", with: "\\$")
            .replacingOccurrences(of: "`", with: "\\`")
    }
}
