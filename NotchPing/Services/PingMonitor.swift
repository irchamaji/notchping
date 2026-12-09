import Foundation
import Observation
import OSLog

/// Main-actor observable state machine driving periodic ICMP pings and rolling statistics.
@Observable
final class PingMonitor {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "PingMonitor")
    private static let MAX_SAMPLES = 60

    private static let TARGET_KEY = "notchping.target"
    private static let CUSTOM_HOST_KEY = "notchping.customHost"
    private static let INTERVAL_KEY = "notchping.interval"

    private let _client: ICMPPingClient
    private let _defaults: UserDefaults
    private var _loopTask: Task<Void, Never>?
    private var _sequence: UInt16 = 0
    private var _samples: [PingSample] = []

    private(set) var target: PingTarget
    private(set) var lastCustomHost: String?
    private(set) var interval: PingInterval
    private(set) var isPaused = false
    private(set) var status: PingStatus = .connecting {
        didSet {
            if oldValue.category != status.category {
                categoryChangedAt = .now
                categoryTransitionToken &+= 1
            }
        }
    }
    private(set) var categoryChangedAt: Date = .now
    private(set) var categoryTransitionToken: UInt64 = 0
    private(set) var statistics: PingStatistics = .empty

    init(client: ICMPPingClient = ICMPPingClient(), defaults: UserDefaults = .standard) {
        self._client = client
        self._defaults = defaults
        self.lastCustomHost = defaults.string(forKey: Self.CUSTOM_HOST_KEY)

        if let data = defaults.data(forKey: Self.TARGET_KEY),
           let savedTarget = try? JSONDecoder().decode(PingTarget.self, from: data) {
            self.target = savedTarget
        } else {
            self.target = .cloudflare
        }

        let savedInterval = defaults.double(forKey: Self.INTERVAL_KEY)
        self.interval = PingInterval(rawValue: savedInterval) ?? .oneAndHalfSeconds
    }

    func start() {
        guard !isPaused else { return }
        _loopTask?.cancel()
        status = _samples.isEmpty ? .connecting : status
        _loopTask = Task { [weak self] in
            await self?._runLoop()
        }
    }

    func stop() {
        _loopTask?.cancel()
        _loopTask = nil
    }

    func selectTarget(_ newTarget: PingTarget) {
        guard newTarget != target else { return }
        target = newTarget
        if case .custom(let host) = newTarget {
            lastCustomHost = host
            _defaults.set(host, forKey: Self.CUSTOM_HOST_KEY)
        }
        if let encoded = try? JSONEncoder().encode(newTarget) {
            _defaults.set(encoded, forKey: Self.TARGET_KEY)
        }
        resetStatistics()
        if !isPaused {
            start()
        }
    }

    func selectInterval(_ newInterval: PingInterval) {
        guard newInterval != interval else { return }
        interval = newInterval
        _defaults.set(newInterval.rawValue, forKey: Self.INTERVAL_KEY)
        if !isPaused {
            start()
        }
    }

    func togglePause() {
        isPaused.toggle()
        if isPaused {
            stop()
            status = .paused
        } else {
            status = .connecting
            start()
        }
    }

    func resetStatistics() {
        _samples.removeAll()
        statistics = .empty
        if !isPaused {
            status = .connecting
        }
    }

    var menuHeader: String {
        switch status {
        case .connecting:
            "Ping to \(target.displayName): ..."
        case .paused:
            "Ping to \(target.displayName): Paused"
        case .good(let ms), .moderate(let ms), .high(let ms):
            "Ping to \(target.displayName): \(ms) ms"
        case .timeout:
            "Ping to \(target.displayName): RTO"
        }
    }

    private func _runLoop() async {
        Self._logger.info("Starting ping loop for \(self.target.host, privacy: .public) every \(self.interval.label, privacy: .public)")
        while !Task.isCancelled {
            let currentTarget = target
            let currentInterval = interval
            _sequence &+= 1
            let sequence = _sequence

            let timeout = Duration.milliseconds(min(2000, max(900, Int(currentInterval.rawValue * 900))))
            let outcome = await _client.ping(host: currentTarget.host, sequence: sequence, timeout: timeout)

            guard !Task.isCancelled, !isPaused, currentTarget == target else {
                break
            }

            _record(outcome: outcome)

            do {
                try await Task.sleep(for: currentInterval.duration)
            } catch {
                break
            }
        }
    }

    private func _record(outcome: PingOutcome) {
        _samples.append(PingSample(outcome: outcome))
        if _samples.count > Self.MAX_SAMPLES {
            _samples.removeFirst(_samples.count - Self.MAX_SAMPLES)
        }
        status = PingStatus.from(outcome: outcome)
        statistics = PingStatistics.compute(from: _samples)
    }
}
