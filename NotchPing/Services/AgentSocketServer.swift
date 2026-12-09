import Darwin
import Foundation
import OSLog

/// Lightweight local Unix domain socket server (`0600`) accepting both HTTP POST requests
/// (`curl --unix-socket`) and raw JSON lines (`nc -U`) for AI agent lifecycle events.
nonisolated final class AgentSocketServer: @unchecked Sendable {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "AgentSocketServer")
    private static let MAX_PAYLOAD_BYTES = 512 * 1024
    private static let READ_TIMEOUT_USEC: Int32 = 300_000 // 300ms

    let socketPath: String
    private let _queue = DispatchQueue(label: "dev.ircham.NotchPing.agent-socket", qos: .utility)
    private let _onEvent: @Sendable (AgentEventPayload) -> Void

    private var _listenFD: Int32 = -1
    private var _acceptSource: DispatchSourceRead?

    static func defaultSocketPath(fileManager: FileManager = .default) -> String {
        let supportDir = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let primary = supportDir
            .appendingPathComponent("NotchPing", isDirectory: true)
            .appendingPathComponent("agent.sock")
            .path

        // POSIX `sockaddr_un.sun_path` is limited to 104 bytes on macOS.
        if primary.utf8.count < 100 {
            return primary
        }
        return "/tmp/notchping-\(getuid()).sock"
    }

    init(
        socketPath: String = AgentSocketServer.defaultSocketPath(),
        onEvent: @escaping @Sendable (AgentEventPayload) -> Void
    ) {
        self.socketPath = socketPath
        self._onEvent = onEvent
    }

    deinit {
        stop()
    }

    /// Starts listening on the Unix domain socket. Returns `true` when bound and accepting connections.
    @discardableResult
    func start() -> Bool {
        _queue.sync {
            if _listenFD >= 0 {
                return true
            }

            let parentDir = URL(fileURLWithPath: socketPath).deletingLastPathComponent()
            do {
                try FileManager.default.createDirectory(
                    at: parentDir,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                Self._logger.error("Failed to create socket directory: \(error.localizedDescription, privacy: .public)")
                return false
            }

            unlink(socketPath)

            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else {
                Self._logger.error("Failed to create Unix socket: errno=\(errno)")
                return false
            }

            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            let pathBytes = Array(socketPath.utf8)
            let maxPathLen = MemoryLayout.size(ofValue: addr.sun_path)
            guard pathBytes.count < maxPathLen else {
                Self._logger.error("Unix socket path exceeds sun_path limit: \(self.socketPath, privacy: .public)")
                close(fd)
                return false
            }

            withUnsafeMutableBytes(of: &addr.sun_path) { rawBuffer in
                rawBuffer.initializeMemory(as: UInt8.self, repeating: 0)
                for (index, byte) in pathBytes.enumerated() {
                    rawBuffer[index] = byte
                }
            }

            let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
            let bindResult = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    bind(fd, sockPtr, addrLen)
                }
            }
            guard bindResult == 0 else {
                Self._logger.error("Failed to bind Unix socket at \(self.socketPath, privacy: .public): errno=\(errno)")
                close(fd)
                return false
            }

            // Restrict socket access strictly to the current user.
            chmod(socketPath, 0o600)

            guard listen(fd, 16) == 0 else {
                Self._logger.error("Failed to listen on Unix socket: errno=\(errno)")
                close(fd)
                unlink(socketPath)
                return false
            }

            // Non-blocking listen socket so accept loop drains cleanly.
            let flags = fcntl(fd, F_GETFL, 0)
            if flags >= 0 {
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
            }

            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: _queue)
            source.setEventHandler { [weak self] in
                self?._acceptPendingConnections()
            }
            source.setCancelHandler {
                close(fd)
            }

            _listenFD = fd
            _acceptSource = source
            source.resume()

            Self._logger.info("Listening for AI agent signals at \(self.socketPath, privacy: .public)")
            return true
        }
    }

    func stop() {
        _queue.sync {
            guard let source = _acceptSource else { return }
            _acceptSource = nil
            _listenFD = -1
            unlink(socketPath)
            source.cancel()
        }
    }

    private func _acceptPendingConnections() {
        guard _listenFD >= 0 else { return }
        while true {
            let clientFD = accept(_listenFD, nil, nil)
            if clientFD < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK {
                    break
                }
                break
            }
            _handleClient(fd: clientFD)
        }
    }

    private func _handleClient(fd: Int32) {
        defer { close(fd) }

        // On macOS/BSD, `accept()` inherits `O_NONBLOCK` from `_listenFD`.
        // Clear it on the client socket so `SO_RCVTIMEO` applies instead of failing immediately with `EAGAIN`.
        let clientFlags = fcntl(fd, F_GETFL, 0)
        if clientFlags >= 0 && (clientFlags & O_NONBLOCK) != 0 {
            _ = fcntl(fd, F_SETFL, clientFlags & ~O_NONBLOCK)
        }

        var timeout = timeval(tv_sec: 0, tv_usec: Self.READ_TIMEOUT_USEC)
        _ = withUnsafePointer(to: &timeout) { ptr in
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, ptr, socklen_t(MemoryLayout<timeval>.size))
        }

        var noSigPipe: Int32 = 1
        _ = withUnsafePointer(to: &noSigPipe) { ptr in
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, ptr, socklen_t(MemoryLayout<Int32>.size))
        }

        let payloadData = _readRequestBytes(from: fd)
        guard !payloadData.isEmpty else { return }

        let parsed = Self.parseIncomingRequest(payloadData)
        if let event = parsed.event {
            _onEvent(event)
        }

        if parsed.isHTTP {
            let response: String
            if parsed.isHealthCheck {
                response = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK"
            } else if parsed.event != nil || parsed.wasIgnoredNotification {
                response = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK"
            } else {
                response = "HTTP/1.1 400 Bad Request\r\nContent-Type: text/plain\r\nContent-Length: 11\r\nConnection: close\r\n\r\nBad Request"
            }
            let bytes = Array(response.utf8)
            _ = bytes.withUnsafeBytes { ptr in
                send(fd, ptr.baseAddress, ptr.count, 0)
            }
        }
    }

    private func _readRequestBytes(from fd: Int32) -> Data {
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        let headerDelimiter = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
        var expectedTotalLength: Int?

        while data.count < Self.MAX_PAYLOAD_BYTES {
            let bytesRead = read(fd, &chunk, chunk.count)
            if bytesRead > 0 {
                data.append(contentsOf: chunk[0..<bytesRead])

                // Once HTTP headers arrive, stop reading as soon as Content-Length bytes of body are received
                // so `curl --unix-socket` receives an immediate response without waiting for timeout.
                if expectedTotalLength == nil, let range = data.range(of: headerDelimiter) {
                    let headerData = data[..<range.lowerBound]
                    if let headerText = String(data: headerData, encoding: .utf8),
                       headerText.hasPrefix("POST ") || headerText.hasPrefix("GET ") {
                        let contentLength = Self._extractContentLength(from: headerText)
                        expectedTotalLength = range.upperBound + contentLength
                    }
                }

                if let expectedTotalLength, data.count >= expectedTotalLength {
                    break
                }

                // For newline-delimited raw JSON (e.g. `nc -U`), finish immediately once newline arrives.
                if expectedTotalLength == nil,
                   !data.starts(with: Array("POST ".utf8)),
                   !data.starts(with: Array("GET ".utf8)),
                   data.contains(0x0A) {
                    break
                }
            } else if bytesRead < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }

        return data
    }

    struct ParsedRequest: Equatable, Sendable {
        let event: AgentEventPayload?
        let isHTTP: Bool
        let isHealthCheck: Bool
        let wasIgnoredNotification: Bool
    }

    /// Parses either an HTTP/1.x request or a raw JSON line into a normalized `AgentEventPayload`.
    static func parseIncomingRequest(_ data: Data) -> ParsedRequest {
        let headerDelimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])

        if let delimiterRange = data.range(of: headerDelimiter),
           let headerText = String(data: data[..<delimiterRange.lowerBound], encoding: .utf8),
           let firstLine = headerText.components(separatedBy: "\r\n").first,
           firstLine.hasPrefix("POST ") || firstLine.hasPrefix("GET ") {
            let parts = firstLine.split(separator: " ")
            let target = parts.count >= 2 ? String(parts[1]) : "/"

            if firstLine.hasPrefix("GET "), target.hasPrefix("/health") {
                return ParsedRequest(event: nil, isHTTP: true, isHealthCheck: true, wasIgnoredNotification: false)
            }

            let query = _parseQueryItems(fromRequestTarget: target)
            let body = Data(data[delimiterRange.upperBound...])
            let event = AgentEventPayload.parse(body: body, query: query)
            let ignored = (event == nil) && _isIgnoredNotification(body: body, query: query)
            return ParsedRequest(
                event: event,
                isHTTP: true,
                isHealthCheck: false,
                wasIgnoredNotification: ignored
            )
        }

        // Raw JSON fallback (e.g. `nc -U`).
        let trimmed = _trimWhitespace(data)
        let event = AgentEventPayload.parse(body: trimmed)
        let ignored = (event == nil) && _isIgnoredNotification(body: trimmed, query: [:])
        return ParsedRequest(
            event: event,
            isHTTP: false,
            isHealthCheck: false,
            wasIgnoredNotification: ignored
        )
    }

    private static func _extractContentLength(from headerText: String) -> Int {
        for line in headerText.components(separatedBy: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let value = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                if let length = Int(value), length >= 0 {
                    return min(length, MAX_PAYLOAD_BYTES)
                }
            }
        }
        return 0
    }

    private static func _parseQueryItems(fromRequestTarget target: String) -> [String: String] {
        guard let components = URLComponents(string: "http://localhost" + target),
              let items = components.queryItems else {
            return [:]
        }
        var dict: [String: String] = [:]
        for item in items {
            if let value = item.value {
                dict[item.name] = value
            }
        }
        return dict
    }

    private static func _isIgnoredNotification(body: Data, query: [String: String]) -> Bool {
        if let queryType = query["notification_type"]?.lowercased(),
           queryType == "idle_prompt" || queryType == "auth_success" {
            return true
        }
        guard !body.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return false
        }
        let type = ((json["notification_type"] as? String) ?? (json["type"] as? String))?.lowercased()
        return type == "idle_prompt" || type == "auth_success"
    }

    private static func _trimWhitespace(_ data: Data) -> Data {
        guard let str = String(data: data, encoding: .utf8) else { return data }
        return Data(str.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
    }
}
