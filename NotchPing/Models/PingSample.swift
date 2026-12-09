import Foundation

/// Outcome of a single ICMP echo probe.
nonisolated enum PingOutcome: Equatable, Sendable {
    case success(latencyMs: Double)
    case timeout
    case unreachable(String)

    var latencyMs: Double? {
        if case .success(let ms) = self {
            return ms
        }
        return nil
    }

    var isLoss: Bool {
        switch self {
        case .success:
            false
        case .timeout, .unreachable:
            true
        }
    }
}

/// Timestamped ping measurement.
nonisolated struct PingSample: Equatable, Sendable {
    let timestamp: Date
    let outcome: PingOutcome

    init(timestamp: Date = .now, outcome: PingOutcome) {
        self.timestamp = timestamp
        self.outcome = outcome
    }
}

/// Coarse visual category used to detect meaningful status transitions on the notch stroke.
nonisolated enum PingCategory: Equatable, Sendable {
    case connecting
    case paused
    case good
    case moderate
    case alert

    /// True when the notch stroke should remain visible and emit a traveling beat pulse.
    var shouldPulse: Bool {
        switch self {
        case .moderate, .alert:
            true
        case .connecting, .paused, .good:
            false
        }
    }

    /// Traveling beat cycle duration in seconds (calmer for yellow, firmer for red/RTO).
    var pulsePeriodSeconds: Double {
        switch self {
        case .moderate:
            2.6
        case .alert:
            1.7
        case .connecting, .paused, .good:
            2.2
        }
    }
}

/// Visual status derived from latest ping sample and monitor state.
nonisolated enum PingStatus: Equatable, Sendable {
    case connecting
    case paused
    case good(latencyMs: Int)
    case moderate(latencyMs: Int)
    case high(latencyMs: Int)
    case timeout

    static let GOOD_THRESHOLD_MS = 50.0
    static let MODERATE_THRESHOLD_MS = 120.0

    var category: PingCategory {
        switch self {
        case .connecting:
            .connecting
        case .paused:
            .paused
        case .good:
            .good
        case .moderate:
            .moderate
        case .high, .timeout:
            .alert
        }
    }

    /// True when the notch stroke should remain visible and emit a breathing pulse.
    var shouldPulse: Bool {
        category.shouldPulse
    }

    /// Traveling beat cycle duration in seconds (calmer for yellow, firmer for red/RTO).
    var pulsePeriodSeconds: Double {
        category.pulsePeriodSeconds
    }

    /// Compact label displayed on hover pill beneath the notch.
    var pillText: String {
        switch self {
        case .connecting:
            "..."
        case .paused:
            "Paused"
        case .good(let ms), .moderate(let ms), .high(let ms):
            "\(ms) ms"
        case .timeout:
            "RTO"
        }
    }

    static func from(outcome: PingOutcome) -> PingStatus {
        switch outcome {
        case .success(let latencyMs):
            let rounded = max(1, Int(latencyMs.rounded()))
            if latencyMs < GOOD_THRESHOLD_MS {
                return .good(latencyMs: rounded)
            } else if latencyMs <= MODERATE_THRESHOLD_MS {
                return .moderate(latencyMs: rounded)
            } else {
                return .high(latencyMs: rounded)
            }
        case .timeout, .unreachable:
            return .timeout
        }
    }
}
