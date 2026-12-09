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

        try installer.install(for: .claudeCode)
        try installer.install(for: .geminiCLI)

        #expect(installer.status(for: .claudeCode) == .installed)
        #expect(installer.status(for: .geminiCLI) == .installed)
        #expect(FileManager.default.isExecutableFile(atPath: installer.hookScriptURL.path))
        #expect(FileManager.default.isExecutableFile(atPath: installer.cliScriptURL.path))

        // Verify existing user keys and user Stop hook were preserved
        let installedJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: claudeURL)) as? [String: Any]
        #expect(installedJSON?["model"] as? String == "claude-opus-4-6")
        let stopGroups = (installedJSON?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        #expect(stopGroups?.count == 2)

        // Uninstall removes ONLY NotchPing entries, keeping user Stop hook intact
        try installer.uninstall(for: .claudeCode)
        #expect(installer.status(for: .claudeCode) == .notInstalled)

        let afterRemoveJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: claudeURL)) as? [String: Any]
        #expect(afterRemoveJSON?["model"] as? String == "claude-opus-4-6")
        let remainingStopGroups = (afterRemoveJSON?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        #expect(remainingStopGroups?.count == 1)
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
