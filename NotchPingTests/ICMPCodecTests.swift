import Testing
@testable import NotchPing

@Suite("ICMP Packet Codec & Loopback Ping")
struct ICMPCodecTests {
    @Test("RFC 1071 checksum validates to zero over complete packet")
    func checksumRoundTrip() {
        let packet = ICMPPacketCodec.makeEchoRequest(
            isIPv6: false,
            identifier: 0x1234,
            sequence: 42,
            nonce: 0x0102_0304_0506_0708
        )
        #expect(packet.count == ICMPPacketCodec.PACKET_SIZE)
        #expect(ICMPPacketCodec.checksum(for: packet) == 0)
    }

    @Test("Matches IPv4 echo reply with prepended 20-byte IPv4 header")
    func ipv4ReplyWithIPHeader() {
        let sequence: UInt16 = 7
        let nonce: UInt64 = 0xCAFE_BABE_1234_5678
        var icmpReply = ICMPPacketCodec.makeEchoRequest(
            isIPv6: false,
            identifier: 0x9999, // Different identifier to verify Darwin rewrite tolerance
            sequence: sequence,
            nonce: nonce
        )
        icmpReply[0] = ICMPPacketCodec.IPV4_ECHO_REPLY

        // Minimal 20-byte IPv4 header (version 4, IHL 5)
        var ipHeader = [UInt8](repeating: 0, count: 20)
        ipHeader[0] = 0x45
        let combined = ipHeader + icmpReply

        #expect(ICMPPacketCodec.matchesIPv4EchoReply(combined, expectedSequence: sequence, expectedNonce: nonce))
        #expect(!ICMPPacketCodec.matchesIPv4EchoReply(combined, expectedSequence: sequence + 1, expectedNonce: nonce))
        #expect(!ICMPPacketCodec.matchesIPv4EchoReply(combined, expectedSequence: sequence, expectedNonce: nonce ^ 1))
    }

    @Test("Matches IPv6 echo reply directly")
    func ipv6ReplyMatch() {
        let sequence: UInt16 = 3
        let nonce: UInt64 = 0x1122_3344_5566_7788
        var icmpReply = ICMPPacketCodec.makeEchoRequest(
            isIPv6: true,
            identifier: 1,
            sequence: sequence,
            nonce: nonce
        )
        icmpReply[0] = ICMPPacketCodec.IPV6_ECHO_REPLY

        #expect(ICMPPacketCodec.matchesIPv6EchoReply(icmpReply, expectedSequence: sequence, expectedNonce: nonce))
        #expect(!ICMPPacketCodec.matchesIPv6EchoReply(icmpReply, expectedSequence: 99, expectedNonce: nonce))
    }

    @Test("Live non-privileged ICMP loopback ping to 127.0.0.1 succeeds")
    func loopbackPing() async {
        let client = ICMPPingClient()
        let outcome = await client.ping(host: "127.0.0.1", sequence: 1, timeout: .seconds(1))

        if case .success(let latencyMs) = outcome {
            #expect(latencyMs >= 0 && latencyMs < 500)
        } else {
            Issue.record("Expected loopback ping to succeed, got \(outcome)")
        }
    }
}
