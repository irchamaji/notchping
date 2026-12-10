import Foundation
import Testing
@testable import NotchPing

@Suite("Notch Signal Compositor")
struct NotchSignalCompositorTests {
    private static func _makeSession(
        id: String = "claude:s1",
        agent: AgentKind = .claude,
        state: AgentState,
        project: String? = "ping",
        updatedAt: Date = Date(timeIntervalSince1970: 1_000),
        expiresAt: Date = Date(timeIntervalSince1970: 2_000),
        transitionID: UInt64 = 1
    ) -> AgentSession {
        AgentSession(
            id: id,
            agent: agent,
            state: state,
            project: project,
            label: nil,
            pid: nil,
            updatedAt: updatedAt,
            expiresAt: expiresAt,
            transitionID: transitionID
        )
    }

    @Test("Enforces exact priority order: Ping Alert > AI Approval > AI Running > Ping Moderate > AI Done > Ping Good")
    func enforcesPriorityHierarchy() {
        let now = Date(timeIntervalSince1970: 1_001)
        let recentPing = Date(timeIntervalSince1970: 1_000)

        let attention = Self._makeSession(id: "claude:a", state: .attention)
        let running = Self._makeSession(id: "gemini:r", agent: .gemini, state: .running)
        let done = Self._makeSession(id: "claude:d", state: .done, transitionID: 7)

        // 1. Ping Alert beats AI Attention
        let alertWins = NotchSignalCompositor.resolve(
            pingStatus: .timeout,
            pingCategoryChangedAt: recentPing,
            pingTransitionToken: 1,
            agentSessions: [attention, running],
            now: now
        )
        #expect(alertWins.priority == NotchSignalPriority.PING_ALERT)
        #expect(alertWins.color == .red)
        #expect(alertWins.primaryPill.text == "RTO")
        #expect(alertWins.secondaryPillText == "Claude · ping · Approval (+1)")

        // 2. AI Attention beats AI Running and Ping Moderate (uses 2-wave burst)
        let attentionWins = NotchSignalCompositor.resolve(
            pingStatus: .moderate(latencyMs: 88),
            pingCategoryChangedAt: recentPing,
            pingTransitionToken: 2,
            agentSessions: [running, attention],
            now: now
        )
        #expect(attentionWins.priority == NotchSignalPriority.AGENT_ATTENTION)
        #expect(attentionWins.color == .amber)
        #expect(attentionWins.behavior.pulseCount == 2)
        #expect(attentionWins.primaryPill.text == "Claude · ping · Approval (+1)")
        #expect(attentionWins.secondaryPillText == "88 ms")

        // 3. AI Running beats Ping Moderate (Yellow) (uses single calm beat)
        let runningWins = NotchSignalCompositor.resolve(
            pingStatus: .moderate(latencyMs: 74),
            pingCategoryChangedAt: recentPing,
            pingTransitionToken: 3,
            agentSessions: [running],
            now: now
        )
        #expect(runningWins.priority == NotchSignalPriority.AGENT_RUNNING)
        #expect(runningWins.color == .cyan)
        #expect(runningWins.behavior.pulseCount == 1)
        #expect(runningWins.primaryPill.text == "Gemini · ping")
        #expect(runningWins.secondaryPillText == "74 ms")

        // 4. Ping Moderate (Yellow) beats AI Done (Green sweep)
        let moderateWins = NotchSignalCompositor.resolve(
            pingStatus: .moderate(latencyMs: 92),
            pingCategoryChangedAt: recentPing,
            pingTransitionToken: 4,
            agentSessions: [done],
            now: now
        )
        #expect(moderateWins.priority == NotchSignalPriority.PING_MODERATE)
        #expect(moderateWins.color == .yellow)
        #expect(moderateWins.primaryPill.text == "92 ms")

        // 5. AI Done beats Ping Good (uses 2-wave burst then fade)
        let doneWins = NotchSignalCompositor.resolve(
            pingStatus: .good(latencyMs: 22),
            pingCategoryChangedAt: Date(timeIntervalSince1970: 500),
            pingTransitionToken: 5,
            agentSessions: [done],
            now: now
        )
        #expect(doneWins.priority == NotchSignalPriority.AGENT_DONE)
        #expect(doneWins.color == .green)
        #expect(doneWins.behavior.pulseCount == 2)
        #expect(doneWins.identity.transitionToken == 7)
        #expect(doneWins.primaryPill.text == "Claude · ping · Done")
        #expect(doneWins.secondaryPillText == "22 ms")
    }

    @Test("Does not re-trigger Ping green sweep once healthy Ping has already faded out")
    func avoidsDoubleGreenSweepAfterAgentExpires() {
        let now = Date(timeIntervalSince1970: 1_020)

        // Fresh Ping recovery (< 5.5s) emits sweepThenFade
        let freshGood = NotchSignalCompositor.resolve(
            pingStatus: .good(latencyMs: 20),
            pingCategoryChangedAt: Date(timeIntervalSince1970: 1_019),
            pingTransitionToken: 3,
            agentSessions: [],
            now: now
        )
        #expect(freshGood.color == .green)
        if case .sweepThenFade = freshGood.behavior {
            // Expected
        } else {
            Issue.record("Expected fresh Ping good status to emit sweepThenFade")
        }

        // Long-healthy Ping (> 5.5s) resolves to silentHoverable after an AI session expires
        let expiredDone = Self._makeSession(
            state: .done,
            expiresAt: Date(timeIntervalSince1970: 1_015)
        )
        let staleGood = NotchSignalCompositor.resolve(
            pingStatus: .good(latencyMs: 20),
            pingCategoryChangedAt: Date(timeIntervalSince1970: 900),
            pingTransitionToken: 3,
            agentSessions: [expiredDone],
            now: now
        )
        #expect(staleGood.behavior == .silentHoverable)
        #expect(staleGood.showsStrokeOnHover)
        #expect(staleGood.primaryPill.text == "20 ms")
        #expect(staleGood.secondaryPillText == nil)
    }

    @Test("Renders AI Agent cleanly even when Ping is paused")
    func rendersAgentWhenPingIsPaused() {
        let now = Date(timeIntervalSince1970: 1_001)
        let running = Self._makeSession(state: .running)

        let resolved = NotchSignalCompositor.resolve(
            pingStatus: .paused,
            pingCategoryChangedAt: now,
            pingTransitionToken: 1,
            agentSessions: [running],
            now: now
        )
        #expect(resolved.priority == NotchSignalPriority.AGENT_RUNNING)
        #expect(resolved.color == .cyan)
        #expect(resolved.showsStrokeOnHover)
        #expect(resolved.primaryPill.text == "Claude · ping")
        #expect(resolved.secondaryPillText == nil)
    }

    @Test("Overrides live signals cleanly when any Settings preview state is active")
    func previewStateOverridesLiveSignals() {
        let now = Date(timeIntervalSince1970: 1_001)

        for state in NotchPreviewState.allCases {
            let resolved = NotchSignalCompositor.resolve(
                pingStatus: .good(latencyMs: 20),
                pingCategoryChangedAt: Date(timeIntervalSince1970: 500),
                pingTransitionToken: 1,
                agentSessions: [],
                previewState: state,
                previewToken: 42,
                now: now
            )
            #expect(resolved.color == state.color)
            #expect(resolved.identity.transitionToken == 42)
            #expect(resolved.showsStrokeOnHover)
        }
    }

    @Test("Integrates battery charging milestones, glow pulse alerts, and milestone-only hover pill")
    func integratesBatterySignalsAndMilestonePill() {
        let now = Date(timeIntervalSince1970: 5_000)

        // 1. Plug-in (3x slow inward) beats AI Running and Ping Moderate, and emits no battery pill
        let running = Self._makeSession(state: .running, updatedAt: now, expiresAt: now.addingTimeInterval(600))
        let plugInResolved = NotchSignalCompositor.resolve(
            pingStatus: .moderate(latencyMs: 88),
            pingCategoryChangedAt: Date(timeIntervalSince1970: 4_000),
            pingTransitionToken: 1,
            agentSessions: [running],
            batterySignal: .chargingStarted(percentage: 62, token: 9, startedAt: now),
            batteryMilestonePercentage: nil,
            now: now
        )
        #expect(plugInResolved.priority == NotchSignalPriority.BATTERY_CHARGING)
        #expect(plugInResolved.color == .green)
        #expect(plugInResolved.behavior.pulseCount == 3)
        #expect(plugInResolved.behavior.waveDirection == .inward)
        #expect(plugInResolved.primaryPill.text == "Claude · ping")
        #expect(plugInResolved.secondaryPillText == "88 ms")

        // 2. 5% Milestone (5x slow inward) shows ⚡ 75% in hover pill even after burst fades while still at 75%
        let milestoneBurst = NotchSignalCompositor.resolve(
            pingStatus: .good(latencyMs: 18),
            pingCategoryChangedAt: Date(timeIntervalSince1970: 4_000),
            pingTransitionToken: 1,
            agentSessions: [],
            batterySignal: .chargingMilestone(percentage: 75, token: 10, startedAt: now),
            batteryMilestonePercentage: 75,
            now: now
        )
        #expect(milestoneBurst.behavior.pulseCount == 5)
        #expect(milestoneBurst.behavior.waveDirection == .inward)
        #expect(milestoneBurst.primaryPill.text == "⚡ 75%")
        #expect(milestoneBurst.secondaryPillText == "18 ms")

        let milestoneHoverAfterFade = NotchSignalCompositor.resolve(
            pingStatus: .good(latencyMs: 18),
            pingCategoryChangedAt: Date(timeIntervalSince1970: 4_000),
            pingTransitionToken: 1,
            agentSessions: [],
            batterySignal: .none,
            batteryMilestonePercentage: 75,
            now: now
        )
        #expect(milestoneHoverAfterFade.primaryPill.text == "18 ms")
        #expect(milestoneHoverAfterFade.secondaryPillText == "⚡ 75%")

        // 3. Charging stalled 10m emits red full-stroke glow pulse and beats AI Attention
        let attention = Self._makeSession(state: .attention, updatedAt: now, expiresAt: now.addingTimeInterval(600))
        let stalledCritical = NotchSignalCompositor.resolve(
            pingStatus: .good(latencyMs: 18),
            pingCategoryChangedAt: Date(timeIntervalSince1970: 4_000),
            pingTransitionToken: 1,
            agentSessions: [attention],
            batterySignal: .chargingStalled(percentage: 52, stalledMinutes: 10, isCritical: true),
            batteryMilestonePercentage: nil,
            now: now
        )
        #expect(stalledCritical.priority == NotchSignalPriority.BATTERY_CRITICAL)
        #expect(stalledCritical.color == .red)
        #expect(stalledCritical.behavior.isGlowPulse)
        #expect(stalledCritical.primaryPill.text == "Not Charging (10m) · 52%")
    }
}
