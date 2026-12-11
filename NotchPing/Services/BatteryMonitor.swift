import Foundation
import IOKit
import IOKit.ps
import Observation
import OSLog

/// Event-driven macOS battery monitor backed by `IOKit.ps` notifications and `AppleSmartBattery`
/// raw mAh capacity readings, plus a lightweight stall-check timer for 10m/15m alerts.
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

    /// High-resolution raw charge readout (`0.0000% · current / max mAh`) for Settings diagnostics.
    var preciseChargeSummary: String? {
        guard hasBattery,
              let snapshot,
              let precise = snapshot.precisePercentage,
              let current = snapshot.rawCurrentCapacity,
              let maxCap = snapshot.rawMaxCapacity else {
            return nil
        }
        return String(format: "%.4f%% · %d / %d mAh", precise, current, maxCap)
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
                // Sleep briefly when a one-shot burst is playing so it clears promptly; otherwise check every 15s for 10m/15m stall and raw mAh updates.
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
                if self.snapshot?.isPluggedIn == true, self.snapshot?.isFullyCharged == false {
                    self._refreshFromPowerSources()
                } else {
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

            let rawCapacity = Self._readAppleSmartBatteryRawCapacity()

            return BatterySnapshot(
                percentage: min(100, max(0, percentage)),
                isPluggedIn: isPluggedIn,
                isCharging: isCharging,
                isFullyCharged: isCharged || percentage >= 100,
                rawCurrentCapacity: rawCapacity?.current,
                rawMaxCapacity: rawCapacity?.max
            )
        }

        return nil
    }

    private static func _readAppleSmartBatteryRawCapacity() -> (current: Int, max: Int)? {
        guard let matching = IOServiceMatching("AppleSmartBattery") else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var propertiesRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propertiesRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let properties = propertiesRef?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

        let batteryData = properties["BatteryData"] as? [String: Any]
        let current = (properties["AppleRawCurrentCapacity"] as? Int)
            ?? (batteryData?["AppleRawCurrentCapacity"] as? Int)
        let maxCap = (properties["AppleRawMaxCapacity"] as? Int)
            ?? (batteryData?["AppleRawMaxCapacity"] as? Int)

        guard let current, let maxCap, maxCap > 0 else {
            return nil
        }
        return (current, maxCap)
    }
}
