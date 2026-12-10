import Darwin
import Foundation
import Testing
@testable import NotchPing

@Suite("AI Agent Module")
struct AgentModuleTests {
    @Test("Parses Claude Code hook JSON with query parameters and extracts project from cwd")
    func parsesClaudeHookPayload() {
        let body = Data("""
        {
          "session_id": "sess-42",
          "cwd": "/Users/dev/projects/notchping",
          "tool_name": "Bash",
          "hook_event_name": "PreToolUse"
        }
        """.utf8)

        let parsed = AgentEventPayload.parse(
            body: body,
            query: ["agent": "claude", "state": "running"]
        )
        #expect(parsed != nil)
        #expect(parsed?.sessionID == "sess-42")
        #expect(parsed?.agent == .claude)
        #expect(parsed?.state == .running)
        #expect(parsed?.project == "notchping")
        #expect(parsed?.label == "Bash")
    }

    @Test("Ignores idle_prompt notifications to avoid false approval alerts")
    func ignoresIdlePromptNotifications() {
        let body = Data("""
        {
          "session_id": "sess-42",
          "notification_type": "idle_prompt",
          "message": "Claude is waiting for your input"
        }
        """.utf8)

        let parsed = AgentEventPayload.parse(
            body: body,
            query: ["agent": "claude", "state": "attention"]
        )
        #expect(parsed == nil)
    }

    @Test("Parses both HTTP POST and raw JSON requests on the socket server")
    func parsesHTTPAndRawJSONRequests() {
        let httpBody = #"{"session_id":"g1","cwd":"/tmp/demo","notification_type":"ToolPermission"}"#
        let httpRequest = Data(
            """
            POST /hook?agent=gemini&state=attention HTTP/1.1\r
            Host: localhost\r
            Content-Type: application/json\r
            Content-Length: \(httpBody.utf8.count)\r
            \r
            \(httpBody)
            """.utf8
        )

        let httpParsed = AgentSocketServer.parseIncomingRequest(httpRequest)
        #expect(httpParsed.isHTTP)
        #expect(!httpParsed.isHealthCheck)
        #expect(httpParsed.event?.agent == .gemini)
        #expect(httpParsed.event?.state == .attention)
        #expect(httpParsed.event?.project == "demo")

        let healthParsed = AgentSocketServer.parseIncomingRequest(
            Data("GET /health HTTP/1.1\r\nHost: localhost\r\n\r\n".utf8)
        )
        #expect(healthParsed.isHTTP)
        #expect(healthParsed.isHealthCheck)

        let rawJSON = Data("{\"agent\":\"codex\",\"id\":\"c1\",\"state\":\"done\",\"project\":\"api\"}\n".utf8)
        let rawParsed = AgentSocketServer.parseIncomingRequest(rawJSON)
        #expect(!rawParsed.isHTTP)
        #expect(rawParsed.event?.agent == .codex)
        #expect(rawParsed.event?.state == .done)
        #expect(rawParsed.event?.project == "api")
    }

    @Test("Accepts live Unix domain socket connections for HTTP POST and raw JSON")
    func unixSocketEndToEndDelivery() async throws {
        let socketPath = "/tmp/np-test-\(UUID().uuidString.prefix(8)).sock"
        defer { unlink(socketPath) }

        let received = _LockedBox<[AgentEventPayload]>([])
        let server = AgentSocketServer(socketPath: socketPath) { event in
            received.withLock { $0.append(event) }
        }
        #expect(server.start())
        defer { server.stop() }

        let body = #"{"session_id":"live-1","cwd":"/Users/dev/myrepo"}"#
        let request = "POST /hook?agent=claude&state=running HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        let response = try _sendOverUnixSocket(path: socketPath, payload: Data(request.utf8), expectReply: true)
        #expect(response.contains("200 OK"))

        try await Task.sleep(for: .milliseconds(80))
        let events = received.withLock { $0 }
        #expect(events.count == 1)
        #expect(events.first?.sessionID == "live-1")
        #expect(events.first?.agent == .claude)
        #expect(events.first?.state == .running)
        #expect(events.first?.project == "myrepo")
    }

    @Test("Accepts delayed and split writes without EAGAIN broken-pipe drops")
    func unixSocketDelayedSplitWrites() async throws {
        let socketPath = "/tmp/np-split-\(UUID().uuidString.prefix(8)).sock"
        defer { unlink(socketPath) }

        let received = _LockedBox<[AgentEventPayload]>([])
        let server = AgentSocketServer(socketPath: socketPath) { event in
            received.withLock { $0.append(event) }
        }
        #expect(server.start())
        defer { server.stop() }

        let body = #"{"session_id":"split-1","cwd":"/Users/dev/ping","hook_event_name":"PreToolUse"}"#
        let header = "POST /hook?agent=claude&state=running HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(body.utf8.count)\r\n\r\n"

        // Connect first, pause so server `accept()` runs before any bytes arrive, then split header and body.
        let response = try _sendSplitOverUnixSocket(
            path: socketPath,
            chunks: [Data(header.utf8), Data(body.utf8)],
            delayBetweenChunksMs: 25
        )
        #expect(response.contains("200 OK"))

        try await Task.sleep(for: .milliseconds(80))
        let events = received.withLock { $0 }
        #expect(events.count == 1)
        #expect(events.first?.sessionID == "split-1")
        #expect(events.first?.agent == .claude)
        #expect(events.first?.state == .running)
        #expect(events.first?.project == "ping")
    }

    @Test("Tracks multi-session priorities, preserves project context, and prunes expired sessions")
    @MainActor
    func agentMonitorLifecycle() {
        let monitor = AgentMonitor(socketPath: "/tmp/np-unused-\(UUID().uuidString.prefix(8)).sock")
        let t0 = Date(timeIntervalSince1970: 10_000)

        monitor.ingest(
            AgentEventPayload(
                sessionID: "s1",
                agent: .claude,
                state: .running,
                project: "ping",
                label: "Edit",
                pid: nil,
                ttlSeconds: 60
            ),
            now: t0
        )

        // Follow-up attention event without project preserves "ping" from the same session.
        monitor.ingest(
            AgentEventPayload(
                sessionID: "s1",
                agent: .claude,
                state: .attention,
                project: nil,
                label: nil,
                pid: nil,
                ttlSeconds: 30
            ),
            now: t0.addingTimeInterval(2)
        )

        #expect(monitor.sessions["claude:s1"]?.project == "ping")
        #expect(monitor.sessions["claude:s1"]?.state == .attention)

        // Expire after TTL
        monitor.pruneExpired(now: t0.addingTimeInterval(40))
        #expect(monitor.sessions.isEmpty)
    }

    @Test("Installs and removes Claude Code and Gemini CLI hooks without disturbing user settings")
    func hookInstallerPreservesExistingSettings() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotchPingHookTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let supportDir = tempRoot.appendingPathComponent("Support", isDirectory: true)
        let homeDir = tempRoot.appendingPathComponent("Home", isDirectory: true)
        let claudeDir = homeDir.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)

        // Seed an existing ~/.claude/settings.json with user settings + existing hook
        let existingSettings: [String: Any] = [
            "model": "claude-opus-4-6",
            "hooks": [
                "Stop": [
                    [
                        "hooks": [
                            ["type": "command", "command": "echo user-hook"]
                        ]
                    ]
                ]
            ],
        ]
        let claudeURL = claudeDir.appendingPathComponent("settings.json")
        let seedData = try JSONSerialization.data(withJSONObject: existingSettings, options: [.prettyPrinted])
        try seedData.write(to: claudeURL)

        let installer = AgentHookInstaller(
            supportDirectory: supportDir,
            homeDirectory: homeDir,
            socketPath: "/tmp/test-agent.sock"
        )

        #expect(installer.status(for: .claudeCode) == .notInstalled)
        #expect(installer.status(for: .geminiCLI) == .notInstalled)
        #expect(installer.status(for: .antigravity) == .notInstalled)
        #expect(installer.status(for: .codex) == .notInstalled)

        // Seed an existing ~/.gemini/config/hooks.json with an unrelated user hook
        let agyConfigDir = homeDir
            .appendingPathComponent(".gemini", isDirectory: true)
            .appendingPathComponent("config", isDirectory: true)
        try FileManager.default.createDirectory(at: agyConfigDir, withIntermediateDirectories: true)
        let agyURL = agyConfigDir.appendingPathComponent("hooks.json")
        let existingAgyHooks: [String: Any] = [
            "lint-checker": [
                "PostToolUse": [
                    [
                        "matcher": "run_command",
                        "hooks": [
                            ["type": "command", "command": "./lint.sh"]
                        ]
                    ]
                ]
            ]
        ]
        try JSONSerialization.data(withJSONObject: existingAgyHooks, options: [.prettyPrinted]).write(to: agyURL)

        try installer.install(for: .claudeCode)
        try installer.install(for: .geminiCLI)
        try installer.install(for: .antigravity)
        try installer.install(for: .codex)
        try installer.install(for: .cursor)

        #expect(installer.status(for: .claudeCode) == .installed)
        #expect(installer.status(for: .geminiCLI) == .installed)
        #expect(installer.status(for: .antigravity) == .installed)
        #expect(installer.status(for: .codex) == .installed)
        #expect(installer.status(for: .cursor) == .installed)
        #expect(FileManager.default.isExecutableFile(atPath: installer.hookScriptURL.path))
        #expect(FileManager.default.isExecutableFile(atPath: installer.cliScriptURL.path))

        let agyJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: agyURL)) as? [String: Any]
        #expect(agyJSON?["lint-checker"] != nil)
        let agyNotchPing = agyJSON?["notchping"] as? [String: Any]
        let preInvocation = agyNotchPing?["PreInvocation"] as? [[String: Any]]
        let postToolUse = agyNotchPing?["PostToolUse"] as? [[String: Any]]
        let agyStop = agyNotchPing?["Stop"] as? [[String: Any]]
        #expect(preInvocation?.first?["command"] != nil)
        #expect(postToolUse?.first?["matcher"] as? String == "*")
        #expect((postToolUse?.first?["hooks"] as? [[String: Any]])?.first?["command"] != nil)
        #expect(agyStop?.first?["command"] != nil)

        let codexURL = homeDir
            .appendingPathComponent(".codex", isDirectory: true)
            .appendingPathComponent("hooks.json")
        let codexJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: codexURL)) as? [String: Any]
        let codexHooks = codexJSON?["hooks"] as? [String: Any]
        #expect(codexHooks?["UserPromptSubmit"] != nil)
        #expect(codexHooks?["PreToolUse"] != nil)
        #expect(codexHooks?["PermissionRequest"] != nil)
        #expect(codexHooks?["Stop"] != nil)
        #expect(codexHooks?["Interrupt"] != nil)
        #expect(codexHooks?["SessionEnd"] != nil)

        // Verify existing user keys and user Stop hook were preserved
        let installedJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: claudeURL)) as? [String: Any]
        #expect(installedJSON?["model"] as? String == "claude-opus-4-6")
        let stopGroups = (installedJSON?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        #expect(stopGroups?.count == 2)

        // Uninstall removes ONLY NotchPing entries, keeping user Stop hook and Antigravity lint-checker intact
        try installer.uninstall(for: .claudeCode)
        try installer.uninstall(for: .antigravity)
        try installer.uninstall(for: .codex)
        #expect(installer.status(for: .claudeCode) == .notInstalled)
        #expect(installer.status(for: .antigravity) == .notInstalled)
        #expect(installer.status(for: .codex) == .notInstalled)

        let agyAfterRemove = try JSONSerialization.jsonObject(with: Data(contentsOf: agyURL)) as? [String: Any]
        #expect(agyAfterRemove?["lint-checker"] != nil)
        #expect(agyAfterRemove?["notchping"] == nil)

        let afterRemoveJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: claudeURL)) as? [String: Any]
        #expect(afterRemoveJSON?["model"] as? String == "claude-opus-4-6")
        let remainingStopGroups = (afterRemoveJSON?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        #expect(remainingStopGroups?.count == 1)
    }

    @Test("Parses Antigravity camelCase hook payloads and Stop terminationReason")
    func parsesAntigravityHookPayloads() {
        let preInvocationBody = Data("""
        {
          "conversationId": "ab6d9fa9-1a7b-41c7-821a-0aab6e1eaec3",
          "workspacePaths": ["/Users/dev/projects/ping"],
          "hookEventName": "PreInvocation",
          "cwd": "/Users/dev/projects/ping"
        }
        """.utf8)
        let preInvocation = AgentEventPayload.parse(
            body: preInvocationBody,
            query: ["agent": "antigravity", "state": "running"]
        )
        #expect(preInvocation?.agent == .antigravity)
        #expect(preInvocation?.sessionID == "ab6d9fa9-1a7b-41c7-821a-0aab6e1eaec3")
        #expect(preInvocation?.project == "ping")
        #expect(preInvocation?.state == .running)

        let postToolBody = Data("""
        {
          "conversationId": "ab6d9fa9-1a7b-41c7-821a-0aab6e1eaec3",
          "workspacePaths": ["/Users/dev/projects/ping"],
          "hookEventName": "PostToolUse",
          "toolCall": {
            "id": "toolu_01",
            "name": "run_command"
          }
        }
        """.utf8)
        let postTool = AgentEventPayload.parse(
            body: postToolBody,
            query: ["agent": "antigravity"]
        )
        #expect(postTool?.agent == .antigravity)
        #expect(postTool?.project == "ping")
        #expect(postTool?.label == "run_command")
        #expect(postTool?.state == .running)

        let errorStopBody = Data("""
        {
          "conversationId": "ab6d9fa9-1a7b-41c7-821a-0aab6e1eaec3",
          "hookEventName": "Stop",
          "terminationReason": "ERROR",
          "error": "model timeout"
        }
        """.utf8)
        let errorStop = AgentEventPayload.parse(
            body: errorStopBody,
            query: ["agent": "antigravity", "state": "done"]
        )
        #expect(errorStop?.state == .error)

        let canceledStopBody = Data("""
        {
          "conversationId": "ab6d9fa9-1a7b-41c7-821a-0aab6e1eaec3",
          "hookEventName": "Stop",
          "terminationReason": "USER_CANCELED"
        }
        """.utf8)
        let canceledStop = AgentEventPayload.parse(
            body: canceledStopBody,
            query: ["agent": "antigravity", "state": "done"]
        )
        #expect(canceledStop?.state == .clear)
    }

    @Test("Infers Codex lifecycle hook events including Interrupt")
    func parsesCodexHookEvents() {
        let interruptBody = Data("""
        {
          "session_id": "thr_123",
          "cwd": "/Users/dev/projects/ping",
          "hook_event_name": "Interrupt"
        }
        """.utf8)
        let parsedInterrupt = AgentEventPayload.parse(body: interruptBody, query: ["agent": "codex"])
        #expect(parsedInterrupt?.agent == .codex)
        #expect(parsedInterrupt?.sessionID == "thr_123")
        #expect(parsedInterrupt?.project == "ping")
        #expect(parsedInterrupt?.state == .clear)

        let permissionBody = Data("""
        {
          "session_id": "thr_123",
          "cwd": "/Users/dev/projects/ping",
          "tool_name": "Bash",
          "hook_event_name": "PermissionRequest"
        }
        """.utf8)
        let parsedPermission = AgentEventPayload.parse(body: permissionBody, query: ["agent": "codex"])
        #expect(parsedPermission?.agent == .codex)
        #expect(parsedPermission?.state == .attention)
        #expect(parsedPermission?.label == "Bash")

        let truncatedBody = Data("{\"session_id\":\"big\",\"truncated\":".utf8)
        let queryFallback = AgentEventPayload.parse(
            body: truncatedBody,
            query: ["agent": "claude", "state": "running"]
        )
        #expect(queryFallback?.agent == .claude)
        #expect(queryFallback?.state == .running)
    }

    @Test("Parses rich alert fields (space, tab, message, stamp, source) and Cursor hooks")
    func parsesRichAlertFieldsAndCursorHooks() {
        let body = Data("""
        {
          "kind": "blocked",
          "agent": "Claude Code",
          "space": "herdr-notch",
          "tab": "fix-panel",
          "message": "Do you want to allow this edit?",
          "terminal": "t42",
          "source": "herdr",
          "stamp": 1796871845274
        }
        """.utf8)

        let parsed = AgentEventPayload.parse(body: body)
        #expect(parsed != nil)
        #expect(parsed?.agent == .claude)
        #expect(parsed?.state == .attention)
        #expect(parsed?.space == "herdr-notch")
        #expect(parsed?.tab == "fix-panel")
        #expect(parsed?.message == "Do you want to allow this edit?")
        #expect(parsed?.sessionID == "t42")
        #expect(parsed?.source == "herdr")
        #expect(parsed?.stamp == 1796871845274)

        let cursorBody = Data("""
        {
          "conversation_id": "cur-9",
          "workspace_roots": ["/Users/dev/projects/app"],
          "hook_event_name": "stop"
        }
        """.utf8)
        let cursorParsed = AgentEventPayload.parse(body: cursorBody, query: ["agent": "cursor"])
        #expect(cursorParsed?.agent == .cursor)
        #expect(cursorParsed?.sessionID == "cur-9")
        #expect(cursorParsed?.project == "app")
        #expect(cursorParsed?.state == .done)
    }

    @Test("Emits alert events from AgentMonitor and deduplicates by PID across sources")
    @MainActor
    func agentMonitorEmitsAlertsAndDeduplicatesPID() {
        let monitor = AgentMonitor(socketPath: "/tmp/np-alert-\(UUID().uuidString.prefix(8)).sock")
        var events: [AgentMonitorAlertEvent] = []
        monitor.onAlertEvent = { events.append($0) }

        monitor.ingest(
            AgentEventPayload(
                sessionID: "hook-1",
                agent: .claude,
                state: .attention,
                project: "ping",
                label: "Bash",
                pid: 4242,
                ttlSeconds: 60,
                source: "hook"
            )
        )
        #expect(events.count == 1)
        if case .post(let alert, _) = events.first {
            #expect(alert.blocked)
            #expect(alert.terminal == "claude:hook-1")
        } else {
            Issue.record("Expected post event")
        }

        // Herdr event for the same PID supersedes the hook session and clears the old alert.
        monitor.ingest(
            AgentEventPayload(
                sessionID: "t2",
                agent: .claude,
                state: .attention,
                project: "ping",
                label: nil,
                pid: 4242,
                ttlSeconds: 60,
                space: "ping",
                tab: "main",
                message: "Allow edit?",
                source: "herdr",
                stamp: 500
            )
        )

        #expect(monitor.sessions["claude:hook-1"] == nil)
        #expect(monitor.sessions["herdr:t2"] != nil)
        #expect(events.contains(.clear(terminal: "claude:hook-1", stamp: 500)))

        // Moving back to running clears the alert.
        monitor.ingest(
            AgentEventPayload(
                sessionID: "t2",
                agent: .claude,
                state: .running,
                project: "ping",
                label: nil,
                pid: 4242,
                ttlSeconds: 60,
                source: "herdr",
                stamp: 600
            )
        )
        #expect(events.last == .clear(terminal: "herdr:t2", stamp: 600))
    }

    private func _sendSplitOverUnixSocket(
        path: String,
        chunks: [Data],
        delayBetweenChunksMs: UInt32
    ) throws -> String {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(fd >= 0)
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in bytes.enumerated() {
                buf[index] = byte
            }
        }

        let connected = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connected == 0)

        for chunk in chunks {
            usleep(delayBetweenChunksMs * 1000)
            chunk.withUnsafeBytes { raw in
                _ = send(fd, raw.baseAddress, raw.count, 0)
            }
        }

        var replyBuf = [UInt8](repeating: 0, count: 512)
        let n = read(fd, &replyBuf, replyBuf.count)
        guard n > 0 else { return "" }
        return String(decoding: replyBuf[0..<n], as: UTF8.self)
    }

    private func _sendOverUnixSocket(path: String, payload: Data, expectReply: Bool) throws -> String {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(fd >= 0)
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in bytes.enumerated() {
                buf[index] = byte
            }
        }

        let connected = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(connected == 0)

        payload.withUnsafeBytes { raw in
            _ = send(fd, raw.baseAddress, raw.count, 0)
        }

        guard expectReply else { return "" }
        var replyBuf = [UInt8](repeating: 0, count: 512)
        let n = read(fd, &replyBuf, replyBuf.count)
        guard n > 0 else { return "" }
        return String(decoding: replyBuf[0..<n], as: UTF8.self)
    }
}

private nonisolated final class _LockedBox<Value>: @unchecked Sendable {
    private let _lock = NSLock()
    private var _value: Value

    init(_ value: Value) {
        self._value = value
    }

    func withLock<T>(_ body: (inout Value) -> T) -> T {
        _lock.lock()
        defer { _lock.unlock() }
        return body(&_value)
    }
}
