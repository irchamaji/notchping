import Foundation

/// Pure RFC 792 / RFC 4443 ICMP Echo packet builder and reply matcher.
nonisolated enum ICMPPacketCodec {
    static let IPV4_ECHO_REQUEST: UInt8 = 8
    static let IPV4_ECHO_REPLY: UInt8 = 0
    static let IPV6_ECHO_REQUEST: UInt8 = 128
    static let IPV6_ECHO_REPLY: UInt8 = 129
    static let PACKET_SIZE = 16

    /// Computes RFC 1071 16-bit one's complement internet checksum.
    static func checksum(for bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var index = 0

        while index + 1 < bytes.count {
            let word = (UInt32(bytes[index]) << 8) | UInt32(bytes[index + 1])
            sum &+= word
            index += 2
        }

        if index < bytes.count {
            sum &+= UInt32(bytes[index]) << 8
        }

        while (sum >> 16) != 0 {
            sum = (sum & 0xFFFF) &+ (sum >> 16)
        }

        return ~UInt16(sum & 0xFFFF)
    }

    /// Builds a 16-byte ICMP Echo Request packet (8-byte header + 8-byte nonce).
    static func makeEchoRequest(
        isIPv6: Bool,
        identifier: UInt16,
        sequence: UInt16,
        nonce: UInt64
    ) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: PACKET_SIZE)
        packet[0] = isIPv6 ? IPV6_ECHO_REQUEST : IPV4_ECHO_REQUEST
        packet[1] = 0
        // Checksum bytes [2...3] stay 0 until calculated
        packet[4] = UInt8(identifier >> 8)
        packet[5] = UInt8(identifier & 0xFF)
        packet[6] = UInt8(sequence >> 8)
        packet[7] = UInt8(sequence & 0xFF)

        for byteOffset in 0..<8 {
            let shift = (7 - byteOffset) * 8
            packet[8 + byteOffset] = UInt8((nonce >> shift) & 0xFF)
        }

        if !isIPv6 {
            let value = checksum(for: packet)
            packet[2] = UInt8(value >> 8)
            packet[3] = UInt8(value & 0xFF)
        }

        return packet
    }

    /// Returns true if received buffer contains an ICMPv4 Echo Reply matching sequence and nonce.
    /// Handles Darwin's SOCK_DGRAM ICMP quirk where `recvfrom` prepends the IPv4 header.
    static func matchesIPv4EchoReply(
        _ bytes: [UInt8],
        expectedSequence: UInt16,
        expectedNonce: UInt64
    ) -> Bool {
        if bytes.count >= 20, (bytes[0] >> 4) == 4 {
            let headerLength = Int(bytes[0] & 0x0F) * 4
            if headerLength >= 20, bytes.count >= headerLength + PACKET_SIZE {
                return matchesICMPBody(
                    bytes,
                    offset: headerLength,
                    expectedType: IPV4_ECHO_REPLY,
                    expectedSequence: expectedSequence,
                    expectedNonce: expectedNonce
                )
            }
        }

        return matchesICMPBody(
            bytes,
            offset: 0,
            expectedType: IPV4_ECHO_REPLY,
            expectedSequence: expectedSequence,
            expectedNonce: expectedNonce
        )
    }

    /// Returns true if received buffer contains an ICMPv6 Echo Reply matching sequence and nonce.
    static func matchesIPv6EchoReply(
        _ bytes: [UInt8],
        expectedSequence: UInt16,
        expectedNonce: UInt64
    ) -> Bool {
        matchesICMPBody(
            bytes,
            offset: 0,
            expectedType: IPV6_ECHO_REPLY,
            expectedSequence: expectedSequence,
            expectedNonce: expectedNonce
        )
    }

    private static func matchesICMPBody(
        _ bytes: [UInt8],
        offset: Int,
        expectedType: UInt8,
        expectedSequence: UInt16,
        expectedNonce: UInt64
    ) -> Bool {
        guard bytes.count >= offset + PACKET_SIZE else { return false }
        guard bytes[offset] == expectedType, bytes[offset + 1] == 0 else { return false }

        let sequence = (UInt16(bytes[offset + 6]) << 8) | UInt16(bytes[offset + 7])
        guard sequence == expectedSequence else { return false }

        var nonce: UInt64 = 0
        for byteOffset in 0..<8 {
            nonce = (nonce << 8) | UInt64(bytes[offset + 8 + byteOffset])
        }

        return nonce == expectedNonce
    }
}
