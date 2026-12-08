import Testing
@testable import NotchPing

@Suite("Ping Statistics & Status")
struct PingStatisticsTests {
    @Test("Empty samples yield empty statistics")
    func emptySamples() {
        let stats = PingStatistics.compute(from: [])
        #expect(stats == .empty)
        #expect(stats.sampleCount == 0)
        #expect(stats.lossPercent == 0)
    }

    @Test("Computes min, avg, max, and loss percentage accurately")
    func mixedSamples() {
        let samples: [PingSample] = [
            PingSample(outcome: .success(latencyMs: 10.2)),
            PingSample(outcome: .success(latencyMs: 20.0)),
            PingSample(outcome: .success(latencyMs: 30.0)),
            PingSample(outcome: .timeout),
        ]

        let stats = PingStatistics.compute(from: samples)
        #expect(stats.sampleCount == 4)
        #expect(stats.minMs == 10)
        #expect(stats.avgMs == 20)
        #expect(stats.maxMs == 30)
        #expect(stats.lossPercent == 25)
    }

    @Test("All timeouts report 100% loss with nil latency bounds")
    func allTimeouts() {
        let samples = [
            PingSample(outcome: .timeout),
            PingSample(outcome: .unreachable("No route")),
        ]
        let stats = PingStatistics.compute(from: samples)
        #expect(stats.minMs == nil)
        #expect(stats.avgMs == nil)
        #expect(stats.maxMs == nil)
        #expect(stats.lossPercent == 100)
    }

    @Test("Status thresholds, categories, and pulse rules")
    func statusClassification() {
        let good = PingStatus.from(outcome: .success(latencyMs: 26.4))
        #expect(good == .good(latencyMs: 26))
        #expect(good.category == .good)
        #expect(!good.shouldPulse)
        #expect(good.pillText == "26 ms")

        let moderate = PingStatus.from(outcome: .success(latencyMs: 85.0))
        #expect(moderate == .moderate(latencyMs: 85))
        #expect(moderate.category == .moderate)
        #expect(moderate.shouldPulse)

        let high = PingStatus.from(outcome: .success(latencyMs: 180.0))
        #expect(high == .high(latencyMs: 180))
        #expect(high.category == .alert)
        #expect(high.shouldPulse)

        let timeout = PingStatus.from(outcome: .timeout)
        #expect(timeout == .timeout)
        #expect(timeout.category == .alert)
        #expect(timeout.shouldPulse)
        #expect(timeout.pillText == "RTO")
    }

    @Test("Sanitizes custom target input")
    func targetSanitization() {
        #expect(PingTarget.sanitizedHost(from: "  1.1.1.1  ") == "1.1.1.1")
        #expect(PingTarget.sanitizedHost(from: "https://cloudflare.com/dns") == "cloudflare.com")
        #expect(PingTarget.sanitizedHost(from: "   ") == nil)
    }
}
