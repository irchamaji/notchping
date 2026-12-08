import Darwin
import Foundation
import OSLog

/// Non-privileged Darwin ICMP/ICMPv6 ping client using `SOCK_DGRAM` sockets (no root required).
nonisolated struct ICMPPingClient: Sendable {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "ICMPPingClient")
    private static let POLL_SLICE_MS: Int32 = 100

    /// Performs a single ICMP echo probe off the main actor.
    @concurrent
    func ping(host: String, sequence: UInt16, timeout: Duration = .seconds(2)) async -> PingOutcome {
        do {
            let resolved = try resolveAddress(host: host)
            return performPing(resolved: resolved, sequence: sequence, timeout: timeout)
        } catch {
            Self._logger.debug("Ping resolution failed for \(host, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return .unreachable(error.localizedDescription)
        }
    }

    private struct ResolvedAddress {
        let family: Int32
        let storage: sockaddr_storage
        let length: socklen_t
    }

    private enum ResolutionError: LocalizedError {
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .failed(let message): message
            }
        }
    }

    private func resolveAddress(host: String) throws(ResolutionError) -> ResolvedAddress {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_DGRAM
        hints.ai_family = AF_UNSPEC

        var resultPointer: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &resultPointer)
        guard status == 0, let first = resultPointer else {
            let message = String(cString: gai_strerror(status))
            throw .failed("DNS error: \(message)")
        }
        defer { freeaddrinfo(resultPointer) }

        // Prefer IPv4 when available; fall back to IPv6 for IPv6-only networks/hosts.
        var fallbackIPv6: ResolvedAddress?
        var cursor: UnsafeMutablePointer<addrinfo>? = first

        while let info = cursor?.pointee {
            if info.ai_family == AF_INET, let addr = info.ai_addr {
                var storage = sockaddr_storage()
                memcpy(&storage, addr, Int(info.ai_addrlen))
                return ResolvedAddress(family: AF_INET, storage: storage, length: info.ai_addrlen)
            } else if info.ai_family == AF_INET6, fallbackIPv6 == nil, let addr = info.ai_addr {
                var storage = sockaddr_storage()
                memcpy(&storage, addr, Int(info.ai_addrlen))
                fallbackIPv6 = ResolvedAddress(family: AF_INET6, storage: storage, length: info.ai_addrlen)
            }
            cursor = info.ai_next
        }

        if let fallbackIPv6 {
            return fallbackIPv6
        }

        throw .failed("No IPv4/IPv6 address found for \(host)")
    }

    private func performPing(
        resolved: ResolvedAddress,
        sequence: UInt16,
        timeout: Duration
    ) -> PingOutcome {
        let isIPv6 = resolved.family == AF_INET6
        let proto = isIPv6 ? IPPROTO_ICMPV6 : IPPROTO_ICMP
        let fd = socket(resolved.family, SOCK_DGRAM, proto)
        guard fd >= 0 else {
            return .unreachable("Socket error (\(errno))")
        }
        defer { close(fd) }

        let identifier = UInt16.random(in: 1...UInt16.max)
        let nonce = UInt64.random(in: 1...UInt64.max)
        let packet = ICMPPacketCodec.makeEchoRequest(
            isIPv6: isIPv6,
            identifier: identifier,
            sequence: sequence,
            nonce: nonce
        )

        var destination = resolved.storage
        let clock = ContinuousClock()
        let startTime = clock.now
        let deadline = startTime.advanced(by: timeout)

        let bytesSent: ssize_t = packet.withUnsafeBytes { rawBuffer in
            withUnsafePointer(to: &destination) { storagePointer in
                storagePointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(
                        fd,
                        rawBuffer.baseAddress,
                        rawBuffer.count,
                        0,
                        sockaddrPointer,
                        resolved.length
                    )
                }
            }
        }

        guard bytesSent == packet.count else {
            return .unreachable("Send failed (\(errno))")
        }

        var receiveBuffer = [UInt8](repeating: 0, count: 1024)

        while !Task.isCancelled {
            let now = clock.now
            guard now < deadline else {
                return .timeout
            }

            let remaining = now.duration(to: deadline)
            let remainingMs = max(1, Int32(remaining.totalMilliseconds.rounded(.up)))
            let pollTimeout = min(Self.POLL_SLICE_MS, remainingMs)

            var pollDescriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pollDescriptor, 1, pollTimeout)

            if ready < 0 {
                if errno == EINTR { continue }
                return .unreachable("Poll error (\(errno))")
            }

            if ready == 0 {
                continue
            }

            var senderStorage = sockaddr_storage()
            var senderLength = socklen_t(MemoryLayout<sockaddr_storage>.size)

            let receivedCount: ssize_t = receiveBuffer.withUnsafeMutableBytes { rawBuffer in
                withUnsafeMutablePointer(to: &senderStorage) { storagePointer in
                    storagePointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                        recvfrom(
                            fd,
                            rawBuffer.baseAddress,
                            rawBuffer.count,
                            0,
                            sockaddrPointer,
                            &senderLength
                        )
                    }
                }
            }

            guard receivedCount > 0 else { continue }

            let replyBytes = Array(receiveBuffer.prefix(Int(receivedCount)))
            let matched = isIPv6
                ? ICMPPacketCodec.matchesIPv6EchoReply(replyBytes, expectedSequence: sequence, expectedNonce: nonce)
                : ICMPPacketCodec.matchesIPv4EchoReply(replyBytes, expectedSequence: sequence, expectedNonce: nonce)

            if matched {
                let elapsed = startTime.duration(to: clock.now)
                return .success(latencyMs: elapsed.totalMilliseconds)
            }
        }

        return .timeout
    }
}

private nonisolated extension Duration {
    var totalMilliseconds: Double {
        let components = self.components
        let secondsMs = Double(components.seconds) * 1000.0
        let attosecondsMs = Double(components.attoseconds) / 1_000_000_000_000_000.0
        return secondsMs + attosecondsMs
    }
}
