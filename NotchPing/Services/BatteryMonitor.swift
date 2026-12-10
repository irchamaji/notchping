import Foundation
import IOKit.ps
import Observation
import OSLog

/// Event-driven macOS battery monitor backed by `IOKit.ps` notifications plus a lightweight
/// stall-check timer so 5m/10m "not charging" alerts fire promptly without polling.
@Observable
final class BatteryMonitor {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "BatteryMonitor")

    private(set) var snapshot: BatterySnapshot?
    private(set) var signalState: BatterySignalState = .none
    private(set) var activeMilestonePercentage: Int?
    private(set) var hasBattery: Bool = false
    private(set) var isMonitoring: Bool = false

    private var _stateMachine = BatteryStateMachine()
    private var _runLoopSource: CFRunLoopSource?
    private var _tickTask: Task<Void, Never>?

    var stalledMinutes: Int? {
        guard let seconds = _stateMachine.stalledSeconds() else { return nil }
        return Int(seconds / 60)
    }

    var statusSummary: String {
        guard hasBattery, let snapshot else {
            return "No internal battery detected"
        }
        if snapshot.isPluggedIn {
            if snapshot.isFullyCharged {
                return "Fully Charged · 100%"
            }
            if case .chargingStalled(_, let minutes, _) = signalState {
                return "Not Charging (\(minutes)m+) · \(snapshot.percentage)%"
            }
            let stateWord = snapshot.isCharging ? "Charging" : "Plugged In"
            return "\(stateWord) · \(snapshot.percentage)%"
        }
        return "On Battery · \(snapshot.percentage)%"
    }

    func start() {
        guard !isMonitoring else { return }
        isMonitoring = true

        _refreshFromPowerSources()

        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                monitor._refreshFromPowerSources()
            }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            _runLoopSource = source
        }

        _startTickLoop()
    }

    func stop() {
        isMonitoring = false
        _tickTask?.cancel()
        _tickTask = nil

        if let source = _runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            _runLoopSource = nil
        }

        signalState = .none
        activeMilestonePercentage = nil
    }

    private func _startTickLoop() {
        _tickTask?.cancel()
        _tickTask = Task { [weak self] in
            while !Task.isCancelled {
                // Sleep briefly when a one-shot burst is playing so it clears promptly; otherwise check every 15s for 5m/10m stall.
                let intervalSeconds: Double = {
                    guard let self else { return 15.0 }
                    return self.signalState.isOneShot ? 0.5 : 15.0
                }()
                do {
                    try await Task.sleep(for: .seconds(intervalSeconds))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled, self.isMonitoring else { return }
                let updated = self._stateMachine.tick(now: .now)
                if updated != self.signalState {
                    self.signalState = updated
                }
                if self.activeMilestonePercentage != self._stateMachine.activeMilestonePercentage {
                    self.activeMilestonePercentage = self._stateMachine.activeMilestonePercentage
                }
            }
        }
    }

    private func _refreshFromPowerSources() {
        guard let reading = Self._readInternalBattery() else {
            hasBattery = false
            snapshot = nil
            signalState = .none
            activeMilestonePercentage = nil
            return
        }

        hasBattery = true
        snapshot = reading
        let nextState = _stateMachine.update(snapshot: reading, now: .now)
        signalState = nextState
        activeMilestonePercentage = _stateMachine.activeMilestonePercentage
    }

    private static func _readInternalBattery() -> BatterySnapshot? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }

            let type = description[kIOPSTypeKey as String] as? String
            guard type == kIOPSInternalBatteryType as String else { continue }

            let currentCapacity = description[kIOPSCurrentCapacityKey as String] as? Int ?? 0
            let maxCapacity = max(1, description[kIOPSMaxCapacityKey as String] as? Int ?? 100)
            let percentage = Int((Double(currentCapacity) / Double(maxCapacity) * 100.0).rounded())

            let powerState = description[kIOPSPowerSourceStateKey as String] as? String
            let isPluggedIn = powerState == kIOPSACPowerValue as String
            let isCharging = (description[kIOPSIsChargingKey as String] as? Bool) ?? false
            let isCharged = (description[kIOPSIsChargedKey as String] as? Bool) ?? false

            return BatterySnapshot(
                percentage: min(100, max(0, percentage)),
                isPluggedIn: isPluggedIn,
                isCharging: isCharging,
                isFullyCharged: isCharged || percentage >= 100
            )
        }

        return nil
    }
}
