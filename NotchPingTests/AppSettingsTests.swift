import CoreGraphics
import Foundation
import Testing
@testable import NotchPing

@Suite("App Settings")
struct AppSettingsTests {
    @Test("Defaults to showing menu bar icon and persists changes")
    func menuBarIconPersistence() {
        let suiteName = "dev.ircham.NotchPingTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AppSettings(defaults: defaults)
        #expect(initial.showMenuBarIcon)
        #expect(initial.aiAgentsEnabled)
        #expect(initial.batteryEnabled)
        #expect(initial.autoShowAlertPill)

        initial.showMenuBarIcon = false
        initial.aiAgentsEnabled = false
        initial.batteryEnabled = false
        initial.autoShowAlertPill = false

        let reloaded = AppSettings(defaults: defaults)
        #expect(!reloaded.showMenuBarIcon)
        #expect(!reloaded.aiAgentsEnabled)
        #expect(!reloaded.batteryEnabled)
        #expect(!reloaded.autoShowAlertPill)
    }

    @Test("Persists, clamps, and resets stroke thickness and glow intensity")
    func appearanceSettingsPersistenceAndClamping() {
        let suiteName = "dev.ircham.NotchPingTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.strokeWidth == AppSettings.DEFAULT_STROKE_WIDTH)
        #expect(settings.glowIntensity == AppSettings.DEFAULT_GLOW_INTENSITY)
        #expect(settings.isDefaultAppearance)

        settings.strokeWidth = 1.75
        settings.glowIntensity = 1.8
        #expect(!settings.isDefaultAppearance)

        let reloaded = AppSettings(defaults: defaults)
        #expect(abs(reloaded.strokeWidth - 1.75) < 1e-9)
        #expect(abs(reloaded.glowIntensity - 1.8) < 1e-9)

        reloaded.strokeWidth = 99.0
        reloaded.glowIntensity = -5.0
        #expect(reloaded.strokeWidth == AppSettings.STROKE_WIDTH_RANGE.upperBound)
        #expect(reloaded.glowIntensity == AppSettings.GLOW_INTENSITY_RANGE.lowerBound)

        reloaded.resetAppearance()
        #expect(reloaded.isDefaultAppearance)
        #expect(reloaded.strokeWidth == AppSettings.DEFAULT_STROKE_WIDTH)
        #expect(reloaded.glowIntensity == AppSettings.DEFAULT_GLOW_INTENSITY)
    }

    @Test("Resolves stroke style accurately for default, thick, and glow-off configurations")
    func strokeStyleResolution() {
        let defaults = NotchStrokeStyle.resolve(
            strokeWidth: AppSettings.DEFAULT_STROKE_WIDTH,
            glowIntensity: AppSettings.DEFAULT_GLOW_INTENSITY
        )
        #expect(abs(defaults.coreLineWidth - 0.5) < 1e-9)
        #expect(abs(defaults.beatCoreLineWidth - 0.65) < 1e-9)
        #expect(abs(defaults.baseGlowLineWidth - 1.2) < 1e-9)
        #expect(abs(defaults.beatGlowLineWidth - 1.4) < 1e-9)
        #expect(abs(defaults.baseGlowBlur - 1.5) < 1e-9)
        #expect(abs(defaults.beatGlowBlur(baseBlur: 2.2) - 2.2) < 1e-9)
        #expect(abs(defaults.outset - 0.25) < 1e-9)
        #expect(abs(defaults.topEdgeInset - 0.5) < 1e-9)
        #expect(defaults.isGlowEnabled)

        let bold = NotchStrokeStyle.resolve(strokeWidth: 2.0, glowIntensity: 2.0)
        #expect(abs(bold.coreLineWidth - 2.0) < 1e-9)
        #expect(abs(bold.outset - 1.0) < 1e-9)
        #expect(abs(bold.topEdgeInset - 1.0) < 1e-9)
        #expect(bold.baseGlowBlur > defaults.baseGlowBlur)
        #expect(bold.baseGlowLineWidth > defaults.baseGlowLineWidth)

        let noGlow = NotchStrokeStyle.resolve(strokeWidth: 1.5, glowIntensity: 0.0)
        #expect(!noGlow.isGlowEnabled)
        #expect(abs(noGlow.coreLineWidth - 1.5) < 1e-9)
    }

    @Test("Persists and clamps agent expanding alert preferences")
    func agentAlertSettingsPersistenceAndBehavior() {
        let suiteName = "dev.ircham.NotchPingTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.agentAlertsEnabled)
        #expect(settings.showBlockedAlerts)
        #expect(settings.showDoneAlerts)
        #expect(settings.blockedAlertSeconds == 12)
        #expect(settings.doneAlertSeconds == 6)
        #expect(settings.blockedAlertSound == "Submarine")
        #expect(settings.doneAlertSound == "Glass")
        #expect(abs(settings.alertSoundVolume - 0.7) < 1e-9)
        #expect(!settings.alertSoundsMuted)
        #expect(settings.herdrMonitorEnabled)
        #expect(settings.liquidGlassAlertsEnabled)

        settings.showBlockedAlerts = false
        settings.doneAlertSeconds = 20
        settings.doneAlertSound = "Ping"
        settings.alertSoundVolume = 2.5
        settings.alertSoundsMuted = true
        settings.herdrMonitorEnabled = false
        settings.liquidGlassAlertsEnabled = false

        #expect(abs(settings.alertSoundVolume - 1.0) < 1e-9)

        let reloaded = AppSettings(defaults: defaults)
        #expect(!reloaded.showBlockedAlerts)
        #expect(reloaded.doneAlertSeconds == 20)
        #expect(reloaded.doneAlertSound == "Ping")
        #expect(abs(reloaded.alertSoundVolume - 1.0) < 1e-9)
        #expect(reloaded.alertSoundsMuted)
        #expect(!reloaded.herdrMonitorEnabled)
        #expect(!reloaded.liquidGlassAlertsEnabled)

        #expect(reloaded.expandingAlertPulseEnabled)
        reloaded.expandingAlertPulseEnabled = false
        let pulseReloaded = AppSettings(defaults: defaults)
        #expect(!pulseReloaded.expandingAlertPulseEnabled)

        let blocked = AgentAlert(kind: "blocked", agent: "Claude", space: "ping", tab: "", message: "", terminal: "t1")
        let done = AgentAlert(kind: "done", agent: "Claude", space: "ping", tab: "", message: "", terminal: "t2")
        let preview = AgentAlert(kind: "blocked", agent: "Claude", space: "Preview", tab: "", message: "", terminal: "preview")
        #expect(!reloaded.showsAlert(blocked))
        #expect(reloaded.showsAlert(done))
        #expect(reloaded.showsAlert(preview))
        #expect(reloaded.alertDuration(for: done) == 20.0)
    }

    @Test("Splits Amber and Red status pill visibility per signal with persistence and legacy migration")
    func perSignalAutoShowPillSettings() {
        let suiteName = "dev.ircham.NotchPingTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.isDefaultAutoShowPillSettings)
        #expect(settings.isAutoShowPillEnabled(for: .agentApproval))
        #expect(settings.isAutoShowPillEnabled(for: .pingAlert))

        // Disable one Amber signal and one Red signal individually
        settings.setAutoShowPill(false, for: .batteryLow)
        settings.setAutoShowPill(false, for: .pingAlert)
        #expect(!settings.isDefaultAutoShowPillSettings)

        let reloaded = AppSettings(defaults: defaults)
        #expect(!reloaded.isAutoShowPillEnabled(for: .batteryLow))
        #expect(reloaded.isAutoShowPillEnabled(for: .agentApproval))
        #expect(!reloaded.isAutoShowPillEnabled(for: .pingAlert))
        #expect(reloaded.isAutoShowPillEnabled(for: .agentError))

        let pingAlertSignal = NotchPreviewState.pingAlert.resolvedSignal(token: 1)
        let agentApprovalSignal = NotchPreviewState.agentApproval.resolvedSignal(token: 1)
        let agentRunningSignal = NotchPreviewState.agentRunning.resolvedSignal(token: 1)
        #expect(!reloaded.shouldAutoShowPill(for: pingAlertSignal))
        #expect(reloaded.shouldAutoShowPill(for: agentApprovalSignal))
        #expect(!reloaded.shouldAutoShowPill(for: agentRunningSignal))

        reloaded.resetAutoShowPillSettings()
        #expect(reloaded.isDefaultAutoShowPillSettings)
        #expect(reloaded.shouldAutoShowPill(for: pingAlertSignal))

        // Verify legacy single-toggle false migrates cleanly when new key is absent
        let legacySuite = "dev.ircham.NotchPingTests.legacy.\(UUID().uuidString)"
        guard let legacyDefaults = UserDefaults(suiteName: legacySuite) else {
            Issue.record("Failed to create legacy defaults suite")
            return
        }
        defer { legacyDefaults.removePersistentDomain(forName: legacySuite) }
        legacyDefaults.set(false, forKey: "notchping.autoShowAlertPill")

        let migrated = AppSettings(defaults: legacyDefaults)
        #expect(migrated.autoShowPillSignalKinds.isEmpty)
        #expect(!migrated.autoShowAlertPill)
    }

    @Test("Expanding shape open contour stays symmetric around midpoint for trimmedPath beats")
    func expandingShapeOpenContourSymmetry() {
        let shape = NotchExpandingShape(
            width: 390,
            height: 112,
            top: 12,
            bottom: 28,
            closed: false,
            wingLength: 18,
            outset: 0.25,
            topEdgeInset: 0.5
        )
        let bounds = CGRect(x: 0, y: 0, width: 450, height: 140)
        let openPath = shape.path(in: bounds)
        let halfLeft = openPath.trimmedPath(from: 0.0, to: 0.5)
        let halfRight = openPath.trimmedPath(from: 0.5, to: 1.0)

        let leftMidDistance = abs(halfLeft.currentPoint!.x - bounds.midX)
        let rightStartDelta = abs(halfRight.boundingRect.minX - bounds.midX)
        #expect(leftMidDistance < 1.0)
        #expect(rightStartDelta < 1.0)
    }
}
