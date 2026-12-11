import Foundation

/// Immutable point-in-time reading from macOS power sources (`IOKit.ps` + `AppleSmartBattery`).
nonisolated struct BatterySnapshot: Equatable, Sendable {
    let percentage: Int
    let isPluggedIn: Bool
    let isCharging: Bool
    let isFullyCharged: Bool
    let rawCurrentCapacity: Int?
    let rawMaxCapacity: Int?

    init(
        percentage: Int,
        isPluggedIn: Bool,
        isCharging: Bool,
        isFullyCharged: Bool,
        rawCurrentCapacity: Int? = nil,
        rawMaxCapacity: Int? = nil
    ) {
        self.percentage = percentage
        self.isPluggedIn = isPluggedIn
        self.isCharging = isCharging
        self.isFullyCharged = isFullyCharged
        self.rawCurrentCapacity = rawCurrentCapacity
        self.rawMaxCapacity = rawMaxCapacity
    }

    var clampedPercentage: Int {
        min(100, max(0, percentage))
    }

    /// High-resolution percentage derived from `AppleRawCurrentCapacity / AppleRawMaxCapacity` when available.
    var precisePercentage: Double? {
        guard let current = rawCurrentCapacity,
              let maxCap = rawMaxCapacity,
              maxCap > 0 else {
            return nil
        }
        return min(100.0, max(0.0, (Double(current) / Double(maxCap)) * 100.0))
    }
}

/// Active battery signal emitted by `BatteryStateMachine` into the unified notch compositor.
nonisolated enum BatterySignalState: Equatable, Sendable {
    case none
    /// Charger just connected: 3x slow inward green burst.
    case chargingStarted(percentage: Int, token: UInt64, startedAt: Date)
    /// Charging crossed a 5% milestone (5%, 10%, ..., 100%): 5x slow inward green burst.
    case chargingMilestone(percentage: Int, token: UInt64, startedAt: Date)
    /// Unplugged and battery is low (<= 20% amber, <= 10% red): full-stroke glow pulse.
    case lowBattery(percentage: Int, isCritical: Bool)
    /// Plugged in (< 100%) with no charge increase for >= 10m (amber) or >= 15m (red): full-stroke glow pulse.
    case chargingStalled(percentage: Int, stalledMinutes: Int, isCritical: Bool)

    var isOneShot: Bool {
        switch self {
        case .chargingStarted, .chargingMilestone:
            true
        case .none, .lowBattery, .chargingStalled:
            false
        }
    }

    var pillText: String? {
        switch self {
        case .none, .chargingStarted:
            nil
        case .chargingMilestone(let percentage, _, _):
            "⚡ \(percentage)%"
        case .lowBattery(let percentage, let isCritical):
            isCritical ? "Critical Battery · \(percentage)%" : "Low Battery · \(percentage)%"
        case .chargingStalled(let percentage, let stalledMinutes, _):
            "Not Charging (\(stalledMinutes)m) · \(percentage)%"
        }
    }
}

/// Pure, deterministic state machine tracking charging milestones, low battery, and charging stalls.
nonisolated struct BatteryStateMachine: Sendable {
    static let MILESTONE_STEP = 5
    static let LOW_BATTERY_WARNING_THRESHOLD = 20
    static let LOW_BATTERY_CRITICAL_THRESHOLD = 10
    static let STALL_WARNING_SECONDS: TimeInterval = 10 * 60
    static let STALL_CRITICAL_SECONDS: TimeInterval = 15 * 60
    static let CHARGING_STARTED_EXPIRY_SECONDS: TimeInterval = 4.2
    static let CHARGING_MILESTONE_EXPIRY_SECONDS: TimeInterval = 5.2

    private(set) var currentSnapshot: BatterySnapshot?
    private(set) var activeSignal: BatterySignalState = .none
    /// Non-nil only while charging and the battery remains on the exact 5% milestone percentage.
    private(set) var activeMilestonePercentage: Int?
    private(set) var stallReferencePercentage: Int?
    private(set) var stallReferenceRawCapacity: Int?
    private(set) var stallReferenceDate: Date?

    private var _lastMilestoneTriggered: Int?
    private var _transitionToken: UInt64 = 0

    /// Processes a new battery snapshot from IOKit and returns the updated signal state.
    @discardableResult
    mutating func update(snapshot: BatterySnapshot, now: Date = .now) -> BatterySignalState {
        let normalized = BatterySnapshot(
            percentage: snapshot.clampedPercentage,
            isPluggedIn: snapshot.isPluggedIn,
            isCharging: snapshot.isCharging,
            isFullyCharged: snapshot.isFullyCharged || snapshot.clampedPercentage >= 100,
            rawCurrentCapacity: snapshot.rawCurrentCapacity,
            rawMaxCapacity: snapshot.rawMaxCapacity
        )

        guard let previous = currentSnapshot else {
            currentSnapshot = normalized
            if normalized.isPluggedIn {
                if !normalized.isFullyCharged {
                    stallReferencePercentage = normalized.percentage
                    stallReferenceRawCapacity = normalized.rawCurrentCapacity
                    stallReferenceDate = now
                }
            } else {
                activeSignal = _lowBatteryState(for: normalized.percentage)
            }
            return activeSignal
        }

        currentSnapshot = normalized

        // 1. Plugged in transition
        if !previous.isPluggedIn && normalized.isPluggedIn {
            _lastMilestoneTriggered = nil
            activeMilestonePercentage = nil
            if normalized.isFullyCharged {
                stallReferencePercentage = nil
                stallReferenceRawCapacity = nil
                stallReferenceDate = nil
            } else {
                stallReferencePercentage = normalized.percentage
                stallReferenceRawCapacity = normalized.rawCurrentCapacity
                stallReferenceDate = now
            }
            _transitionToken &+= 1
            activeSignal = .chargingStarted(
                percentage: normalized.percentage,
                token: _transitionToken,
                startedAt: now
            )
            return activeSignal
        }

        // 2. Unplugged transition
        if previous.isPluggedIn && !normalized.isPluggedIn {
            _lastMilestoneTriggered = nil
            activeMilestonePercentage = nil
            stallReferencePercentage = nil
            stallReferenceRawCapacity = nil
            stallReferenceDate = nil
            activeSignal = _lowBatteryState(for: normalized.percentage)
            return activeSignal
        }

        // 3. Steady plugged-in updates
        if normalized.isPluggedIn {
            let percentageIncreased = normalized.percentage > previous.percentage

            if let refPct = stallReferencePercentage {
                let rawIncreased: Bool = {
                    guard let newRaw = normalized.rawCurrentCapacity,
                          let refRaw = stallReferenceRawCapacity else {
                        return false
                    }
                    return newRaw > refRaw
                }()

                if normalized.percentage > refPct || rawIncreased {
                    stallReferencePercentage = max(refPct, normalized.percentage)
                    if let newRaw = normalized.rawCurrentCapacity {
                        stallReferenceRawCapacity = max(stallReferenceRawCapacity ?? newRaw, newRaw)
                    }
                    stallReferenceDate = now
                } else if stallReferenceRawCapacity == nil, let newRaw = normalized.rawCurrentCapacity {
                    stallReferenceRawCapacity = newRaw
                }
            } else if !normalized.isFullyCharged {
                stallReferencePercentage = normalized.percentage
                stallReferenceRawCapacity = normalized.rawCurrentCapacity
                stallReferenceDate = now
            }

            if normalized.isFullyCharged {
                stallReferencePercentage = nil
                stallReferenceRawCapacity = nil
                stallReferenceDate = nil
            }

            // Clear milestone hover badge as soon as percentage moves off the milestone number
            if let milestone = activeMilestonePercentage, normalized.percentage != milestone {
                activeMilestonePercentage = nil
            }

            // Trigger 5x slow inward burst when charging increases onto a new 5% milestone
            if percentageIncreased,
               normalized.percentage % Self.MILESTONE_STEP == 0,
               normalized.percentage != _lastMilestoneTriggered {
                _lastMilestoneTriggered = normalized.percentage
                activeMilestonePercentage = normalized.percentage
                _transitionToken &+= 1
                activeSignal = .chargingMilestone(
                    percentage: normalized.percentage,
                    token: _transitionToken,
                    startedAt: now
                )
                return activeSignal
            }

            return _evaluatePluggedInState(for: normalized, now: now)
        }

        // 4. Steady unplugged updates
        activeMilestonePercentage = nil
        activeSignal = _lowBatteryState(for: normalized.percentage)
        return activeSignal
    }

    /// Evaluates time-based transitions (one-shot burst expiry and 10m/15m charging stall warnings).
    @discardableResult
    mutating func tick(now: Date = .now) -> BatterySignalState {
        guard let snapshot = currentSnapshot else { return activeSignal }
        if snapshot.isPluggedIn {
            return _evaluatePluggedInState(for: snapshot, now: now)
        } else {
            activeSignal = _lowBatteryState(for: snapshot.percentage)
            return activeSignal
        }
    }

    /// Duration in seconds since the last battery percentage increase while plugged in (and < 100%).
    func stalledSeconds(now: Date = .now) -> TimeInterval? {
        guard let snapshot = currentSnapshot,
              snapshot.isPluggedIn,
              !snapshot.isFullyCharged,
              let refDate = stallReferenceDate else {
            return nil
        }
        return max(0, now.timeIntervalSince(refDate))
    }

    private mutating func _evaluatePluggedInState(for snapshot: BatterySnapshot, now: Date) -> BatterySignalState {
        // Expire transient charging bursts once their animation finishes
        switch activeSignal {
        case .chargingStarted(_, _, let startedAt):
            if now.timeIntervalSince(startedAt) < Self.CHARGING_STARTED_EXPIRY_SECONDS {
                return activeSignal
            }
            activeSignal = .none
        case .chargingMilestone(_, _, let startedAt):
            if now.timeIntervalSince(startedAt) < Self.CHARGING_MILESTONE_EXPIRY_SECONDS {
                return activeSignal
            }
            activeSignal = .none
        case .lowBattery, .chargingStalled, .none:
            break
        }

        // Evaluate 10m / 15m charging stall warning when plugged in and not full
        if !snapshot.isFullyCharged, let refDate = stallReferenceDate {
            let elapsed = now.timeIntervalSince(refDate)
            if elapsed >= Self.STALL_CRITICAL_SECONDS {
                activeSignal = .chargingStalled(
                    percentage: snapshot.percentage,
                    stalledMinutes: 15,
                    isCritical: true
                )
                return activeSignal
            } else if elapsed >= Self.STALL_WARNING_SECONDS {
                activeSignal = .chargingStalled(
                    percentage: snapshot.percentage,
                    stalledMinutes: 10,
                    isCritical: false
                )
                return activeSignal
            }
        }

        activeSignal = .none
        return activeSignal
    }

    private func _lowBatteryState(for percentage: Int) -> BatterySignalState {
        if percentage <= Self.LOW_BATTERY_CRITICAL_THRESHOLD {
            return .lowBattery(percentage: percentage, isCritical: true)
        }
        if percentage <= Self.LOW_BATTERY_WARNING_THRESHOLD {
            return .lowBattery(percentage: percentage, isCritical: false)
        }
        return .none
    }
}
