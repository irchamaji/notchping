import Foundation
import Testing
@testable import NotchPing

@Suite("Battery Module")
struct BatteryModuleTests {
    @Test("Emits 3x slow inward burst on charger plug-in without activating milestone hover badge")
    func plugInEmitsChargingStartedWithoutMilestoneBadge() {
        var sm = BatteryStateMachine()
        let t0 = Date(timeIntervalSince1970: 1_000)

        // Initial baseline unplugged at 62%
        let initial = sm.update(
            snapshot: BatterySnapshot(percentage: 62, isPluggedIn: false, isCharging: false, isFullyCharged: false),
            now: t0
        )
        #expect(initial == .none)
        #expect(sm.activeMilestonePercentage == nil)

        // Plug in at 62%
        let plugged = sm.update(
            snapshot: BatterySnapshot(percentage: 62, isPluggedIn: true, isCharging: true, isFullyCharged: false),
            now: t0.addingTimeInterval(5)
        )
        if case .chargingStarted(let pct, _, _) = plugged {
            #expect(pct == 62)
        } else {
            Issue.record("Expected chargingStarted on plug-in")
        }
        #expect(sm.activeMilestonePercentage == nil)

        // After burst expiry, returns to .none
        let expired = sm.tick(now: t0.addingTimeInterval(5 + BatteryStateMachine.CHARGING_STARTED_EXPIRY_SECONDS + 0.5))
        #expect(expired == .none)
    }

    @Test("Emits 5x slow inward burst on every 5% milestone and keeps hover badge only while on that percentage")
    func fivePercentMilestoneAndHoverBadgeLifecycle() {
        var sm = BatteryStateMachine()
        let t0 = Date(timeIntervalSince1970: 2_000)

        // Start plugged in at 64%
        sm.update(
            snapshot: BatterySnapshot(percentage: 64, isPluggedIn: true, isCharging: true, isFullyCharged: false),
            now: t0
        )
        #expect(sm.activeMilestonePercentage == nil)

        // Rise to 65% -> triggers 5% milestone + activates hover badge
        let milestone = sm.update(
            snapshot: BatterySnapshot(percentage: 65, isPluggedIn: true, isCharging: true, isFullyCharged: false),
            now: t0.addingTimeInterval(60)
        )
        if case .chargingMilestone(let pct, _, _) = milestone {
            #expect(pct == 65)
        } else {
            Issue.record("Expected chargingMilestone at 65%")
        }
        #expect(sm.activeMilestonePercentage == 65)

        // After burst fades out, hover badge stays active because battery is still at 65%
        let afterFade = sm.tick(now: t0.addingTimeInterval(70))
        #expect(afterFade == .none)
        #expect(sm.activeMilestonePercentage == 65)

        // As soon as battery moves to 66%, milestone hover badge clears
        let nextPct = sm.update(
            snapshot: BatterySnapshot(percentage: 66, isPluggedIn: true, isCharging: true, isFullyCharged: false),
            now: t0.addingTimeInterval(120)
        )
        #expect(nextPct == .none)
        #expect(sm.activeMilestonePercentage == nil)
    }

    @Test("Triggers low battery amber (<=20%) and red (<=10%) when unplugged, clearing on plug-in")
    func lowBatteryThresholdsAndPlugInClear() {
        var sm = BatteryStateMachine()
        let t0 = Date(timeIntervalSince1970: 3_000)

        // Unplugged at 25% -> healthy
        #expect(sm.update(
            snapshot: BatterySnapshot(percentage: 25, isPluggedIn: false, isCharging: false, isFullyCharged: false),
            now: t0
        ) == .none)

        // Drops to 20% -> amber warning
        #expect(sm.update(
            snapshot: BatterySnapshot(percentage: 20, isPluggedIn: false, isCharging: false, isFullyCharged: false),
            now: t0.addingTimeInterval(60)
        ) == .lowBattery(percentage: 20, isCritical: false))

        // Drops to 10% -> red critical
        #expect(sm.update(
            snapshot: BatterySnapshot(percentage: 10, isPluggedIn: false, isCharging: false, isFullyCharged: false),
            now: t0.addingTimeInterval(120)
        ) == .lowBattery(percentage: 10, isCritical: true))

        // Plug in -> immediately clears low battery into chargingStarted
        let plugged = sm.update(
            snapshot: BatterySnapshot(percentage: 10, isPluggedIn: true, isCharging: true, isFullyCharged: false),
            now: t0.addingTimeInterval(130)
        )
        if case .chargingStarted(let pct, _, _) = plugged {
            #expect(pct == 10)
        } else {
            Issue.record("Expected chargingStarted after plugging in at low battery")
        }
    }

    @Test("Detects charging stall at 10m (amber) and 15m (red), clearing on +1% or raw mAh increase or 100% full")
    func chargingStallTenAndFifteenMinuteAlerts() {
        var sm = BatteryStateMachine()
        let t0 = Date(timeIntervalSince1970: 4_000)

        // Plugged in at 92% (3470 / 3771 mAh = ~92.0180%)
        sm.update(
            snapshot: BatterySnapshot(
                percentage: 92,
                isPluggedIn: true,
                isCharging: true,
                isFullyCharged: false,
                rawCurrentCapacity: 3470,
                rawMaxCapacity: 3771
            ),
            now: t0
        )

        // 9m 59s -> no warning yet
        #expect(sm.tick(now: t0.addingTimeInterval(599)) == .none)

        // 10m 00s -> Amber warning
        #expect(sm.tick(now: t0.addingTimeInterval(600)) == .chargingStalled(percentage: 92, stalledMinutes: 10, isCritical: false))

        // 15m 00s -> Red critical
        #expect(sm.tick(now: t0.addingTimeInterval(900)) == .chargingStalled(percentage: 92, stalledMinutes: 15, isCritical: true))

        // Trickle charge rises by +1 mAh (~0.0265%) while integer % stays at 92% -> immediately resets stall timer
        let microProgress = sm.update(
            snapshot: BatterySnapshot(
                percentage: 92,
                isPluggedIn: true,
                isCharging: true,
                isFullyCharged: false,
                rawCurrentCapacity: 3471,
                rawMaxCapacity: 3771
            ),
            now: t0.addingTimeInterval(910)
        )
        #expect(microProgress == .none)
        #expect(abs((microProgress == .none ? (sm.currentSnapshot?.precisePercentage ?? 0) : 0) - (3471.0 / 3771.0 * 100.0)) < 1e-6)

        // 9m later -> still no stall because raw mAh reset reference at t+910
        #expect(sm.tick(now: t0.addingTimeInterval(910 + 540)) == .none)

        // Integer battery rise to 93% also clears stall timer
        sm.tick(now: t0.addingTimeInterval(910 + 600))
        #expect(sm.update(
            snapshot: BatterySnapshot(percentage: 93, isPluggedIn: true, isCharging: true, isFullyCharged: false),
            now: t0.addingTimeInterval(1_520)
        ) == .none)

        // Reaching 100% never triggers stall even after 20 minutes
        sm.update(
            snapshot: BatterySnapshot(percentage: 100, isPluggedIn: true, isCharging: false, isFullyCharged: true),
            now: t0.addingTimeInterval(1_600)
        )
        #expect(sm.tick(now: t0.addingTimeInterval(2_800)) == .none)
    }
}
