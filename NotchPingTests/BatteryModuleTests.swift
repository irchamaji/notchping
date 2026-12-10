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

    @Test("Detects charging stall at 5m (amber) and 10m (red), clearing on +1% charge or 100% full")
    func chargingStallFiveAndTenMinuteAlerts() {
        var sm = BatteryStateMachine()
        let t0 = Date(timeIntervalSince1970: 4_000)

        // Plugged in at 52%
        sm.update(
            snapshot: BatterySnapshot(percentage: 52, isPluggedIn: true, isCharging: false, isFullyCharged: false),
            now: t0
        )

        // 4m 59s -> no warning yet
        #expect(sm.tick(now: t0.addingTimeInterval(299)) == .none)

        // 5m 00s -> Amber warning
        #expect(sm.tick(now: t0.addingTimeInterval(300)) == .chargingStalled(percentage: 52, stalledMinutes: 5, isCritical: false))

        // 10m 00s -> Red critical
        #expect(sm.tick(now: t0.addingTimeInterval(600)) == .chargingStalled(percentage: 52, stalledMinutes: 10, isCritical: true))

        // Battery rises to 53% -> immediately clears stall timer
        #expect(sm.update(
            snapshot: BatterySnapshot(percentage: 53, isPluggedIn: true, isCharging: true, isFullyCharged: false),
            now: t0.addingTimeInterval(610)
        ) == .none)

        // 4m later -> still no stall because reference reset at t+610
        #expect(sm.tick(now: t0.addingTimeInterval(610 + 240)) == .none)

        // Reaching 100% never triggers stall even after 20 minutes
        sm.update(
            snapshot: BatterySnapshot(percentage: 100, isPluggedIn: true, isCharging: false, isFullyCharged: true),
            now: t0.addingTimeInterval(1_000)
        )
        #expect(sm.tick(now: t0.addingTimeInterval(2_200)) == .none)
    }
}
