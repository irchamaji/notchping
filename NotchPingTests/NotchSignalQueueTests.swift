import Foundation
import Testing
@testable import NotchPing

@Suite("Notch Signal Queue & Custom Priority")
struct NotchSignalQueueTests {
    private static func _makeSession(
        id: String = "claude:s1",
        state: AgentState,
        updatedAt: Date,
        expiresAt: Date,
        transitionID: UInt64 = 1
    ) -> AgentSession {
        AgentSession(
            id: id,
            agent: .claude,
            state: state,
            project: "ping",
            label: nil,
            pid: nil,
            updatedAt: updatedAt,
            expiresAt: expiresAt,
            transitionID: transitionID
        )
    }

    @Test("Queues Charger Connected while AI Needs Approval is active, then plays it once approval clears")
    func queuesChargingConnectedBehindApprovalThenPlays() {
        var queue = NotchSignalQueueEngine()
        let config = NotchPriorityConfig.default
        let t0 = Date(timeIntervalSince1970: 10_000)

        let approval = Self._makeSession(
            state: .attention,
            updatedAt: t0,
            expiresAt: t0.addingTimeInterval(600)
        )

        // 1. Both AI Needs Approval and Charger Connected fire -> Approval wins, Charger Connected enters queue
        let step1Live = NotchSignalCompositor.resolveWithCandidates(
            pingStatus: .good(latencyMs: 20),
            pingCategoryChangedAt: t0.addingTimeInterval(-100),
            pingTransitionToken: 1,
            agentSessions: [approval],
            batterySignal: .chargingStarted(percentage: 62, token: 5, startedAt: t0),
            priorityConfig: config,
            now: t0
        )
        let step1Effective = queue.resolve(
            liveWinner: step1Live.winner,
            liveCandidates: step1Live.candidates,
            config: config,
            now: t0
        )
        #expect(step1Effective.identity.sourceKey == "agent.attention")
        #expect(queue.pending.count == 1)
        #expect(queue.pending.first?.kind == .batteryPluggedIn)

        // 2. 10s later, AI Approval clears (and the original live chargingStarted already expired) -> queued Charger Connected replays!
        let t1 = t0.addingTimeInterval(10)
        let step2Live = NotchSignalCompositor.resolveWithCandidates(
            pingStatus: .good(latencyMs: 20),
            pingCategoryChangedAt: t0.addingTimeInterval(-100),
            pingTransitionToken: 1,
            agentSessions: [],
            batterySignal: .none,
            priorityConfig: config,
            now: t1
        )
        let step2Effective = queue.resolve(
            liveWinner: step2Live.winner,
            liveCandidates: step2Live.candidates,
            config: config,
            now: t1
        )
        #expect(step2Effective.identity.sourceKey == "battery.charging.started")
        #expect(step2Effective.behavior.pulseCount == 3)
        #expect(step2Effective.behavior.waveDirection == .inward)
        #expect(queue.pending.isEmpty)
        #expect(queue.playing != nil)

        // 3. After playback window elapses, returns cleanly to silent healthy Ping
        let t2 = t1.addingTimeInterval(NotchSignalKind.batteryPluggedIn.queuedPlaybackSeconds + 0.2)
        let step3Effective = queue.resolve(
            liveWinner: step2Live.winner,
            liveCandidates: step2Live.candidates,
            config: config,
            now: t2
        )
        #expect(step3Effective.identity.sourceKey == "ping.good")
        #expect(step3Effective.behavior == .silentHoverable)
        #expect(queue.playing == nil)
    }

    @Test("Does not queue signals whose queue toggle is disabled (e.g. Ping by default)")
    func excludesNonQueuedSignalsFromQueue() {
        var queue = NotchSignalQueueEngine()
        let config = NotchPriorityConfig.default
        let t0 = Date(timeIntervalSince1970: 20_000)

        let approval = Self._makeSession(
            state: .attention,
            updatedAt: t0,
            expiresAt: t0.addingTimeInterval(600)
        )

        // Ping Moderate is preempted by AI Approval, and Ping is NOT in defaultQueuedKinds
        let live = NotchSignalCompositor.resolveWithCandidates(
            pingStatus: .moderate(latencyMs: 95),
            pingCategoryChangedAt: t0,
            pingTransitionToken: 2,
            agentSessions: [approval],
            priorityConfig: config,
            now: t0
        )
        let effective = queue.resolve(
            liveWinner: live.winner,
            liveCandidates: live.candidates,
            config: config,
            now: t0
        )
        #expect(effective.identity.sourceKey == "agent.attention")
        #expect(queue.pending.isEmpty)
    }

    @Test("Respects user-reordered priority list in compositor and persists changes in AppSettings")
    func customPriorityOrderAndPersistence() {
        let suiteName = "dev.ircham.NotchPingTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.isDefaultPriorityQueue)

        // Drag Charger Connected above AI Needs Approval and disable its queue toggle
        settings.moveSignalPriority(dragged: .batteryPluggedIn, to: .agentApproval)
        settings.toggleQueueEnabled(for: .batteryPluggedIn)
        #expect(!settings.isDefaultPriorityQueue)

        let reloaded = AppSettings(defaults: defaults)
        let pluggedIdx = reloaded.signalPriorityOrder.firstIndex(of: .batteryPluggedIn) ?? 99
        let approvalIdx = reloaded.signalPriorityOrder.firstIndex(of: .agentApproval) ?? 0
        #expect(pluggedIdx < approvalIdx)
        #expect(!reloaded.queuedSignalKinds.contains(.batteryPluggedIn))

        // With custom order, Charger Connected now beats AI Needs Approval directly in compositor!
        let t0 = Date(timeIntervalSince1970: 30_000)
        let approval = Self._makeSession(state: .attention, updatedAt: t0, expiresAt: t0.addingTimeInterval(600))
        let resolved = NotchSignalCompositor.resolve(
            pingStatus: .good(latencyMs: 18),
            pingCategoryChangedAt: t0.addingTimeInterval(-100),
            pingTransitionToken: 1,
            agentSessions: [approval],
            batterySignal: .chargingStarted(percentage: 62, token: 7, startedAt: t0),
            priorityConfig: reloaded.priorityConfig,
            now: t0
        )
        #expect(resolved.identity.sourceKey == "battery.charging.started")

        reloaded.resetPriorityQueueSettings()
        #expect(reloaded.isDefaultPriorityQueue)
    }
}
