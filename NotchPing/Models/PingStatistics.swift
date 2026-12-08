import Foundation

/// Rolling window statistics computed from recent ping samples.
nonisolated struct PingStatistics: Equatable, Sendable {
    let sampleCount: Int
    let minMs: Int?
    let avgMs: Int?
    let maxMs: Int?
    let lossPercent: Int

    static let empty = PingStatistics(
        sampleCount: 0,
        minMs: nil,
        avgMs: nil,
        maxMs: nil,
        lossPercent: 0
    )

    static func compute(from samples: [PingSample]) -> PingStatistics {
        guard !samples.isEmpty else { return .empty }

        var minLatency = Double.infinity
        var maxLatency = 0.0
        var sumLatency = 0.0
        var successCount = 0
        var lossCount = 0

        for sample in samples {
            switch sample.outcome {
            case .success(let ms):
                successCount += 1
                sumLatency += ms
                if ms < minLatency { minLatency = ms }
                if ms > maxLatency { maxLatency = ms }
            case .timeout, .unreachable:
                lossCount += 1
            }
        }

        let lossPercent = Int(((Double(lossCount) / Double(samples.count)) * 100.0).rounded())

        guard successCount > 0 else {
            return PingStatistics(
                sampleCount: samples.count,
                minMs: nil,
                avgMs: nil,
                maxMs: nil,
                lossPercent: lossPercent
            )
        }

        let avgLatency = sumLatency / Double(successCount)
        return PingStatistics(
            sampleCount: samples.count,
            minMs: max(1, Int(minLatency.rounded())),
            avgMs: max(1, Int(avgLatency.rounded())),
            maxMs: max(1, Int(maxLatency.rounded())),
            lossPercent: lossPercent
        )
    }

    var menuSummary: String {
        guard let minMs, let avgMs, let maxMs else {
            return sampleCount == 0 ? "Waiting for ping..." : "Loss \(lossPercent)%"
        }
        return "Min \(minMs) · Avg \(avgMs) · Max \(maxMs) ms · Loss \(lossPercent)%"
    }
}
