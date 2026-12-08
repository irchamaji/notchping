import Foundation

/// Destination host monitored by NotchPing.
nonisolated enum PingTarget: Equatable, Hashable, Sendable, Codable {
    case cloudflare
    case google
    case custom(String)

    var displayName: String {
        switch self {
        case .cloudflare:
            "Cloudflare"
        case .google:
            "Google"
        case .custom(let host):
            host
        }
    }

    var host: String {
        switch self {
        case .cloudflare:
            "1.1.1.1"
        case .google:
            "8.8.8.8"
        case .custom(let host):
            host
        }
    }

    /// Sanitizes user-entered host input (strips scheme, path, port, and whitespace).
    static func sanitizedHost(from rawInput: String) -> String? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let candidate: String
        if trimmed.contains("://"), let url = URL(string: trimmed), let host = url.host() {
            candidate = host
        } else {
            let withoutPath = trimmed.split(separator: "/", maxSplits: 1).first.map(String.init) ?? trimmed
            candidate = withoutPath
        }

        let cleaned = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= 253 else { return nil }
        return cleaned
    }
}

/// Supported ping polling intervals.
nonisolated enum PingInterval: Double, CaseIterable, Sendable, Identifiable {
    case oneSecond = 1.0
    case oneAndHalfSeconds = 1.5
    case twoSeconds = 2.0
    case fiveSeconds = 5.0

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .oneSecond: "1s"
        case .oneAndHalfSeconds: "1.5s"
        case .twoSeconds: "2s"
        case .fiveSeconds: "5s"
        }
    }

    var duration: Duration {
        .milliseconds(Int(rawValue * 1000))
    }
}
