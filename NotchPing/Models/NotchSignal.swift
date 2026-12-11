import SwiftUI

/// Explicit priority tiers inside the unified notch compositor:
/// Ping Alert > Battery Critical > AI Approval/Error > Battery Warning > Battery Charging > AI Running > Ping Moderate > AI Done > Ping Good.
nonisolated enum NotchSignalPriority {
    static let PING_ALERT = 100
    static let BATTERY_CRITICAL = 90
    static let AGENT_ATTENTION = 85
    static let BATTERY_WARNING = 75
    static let BATTERY_CHARGING = 72
    static let AGENT_RUNNING = 70
    static let PING_MODERATE = 50
    static let AGENT_DONE = 35
    static let PING_GOOD = 20
    static let PING_CONNECTING = 10
    static let IDLE = 0
}

/// Semantic color palette shared by all notch signal modules.
nonisolated enum NotchSignalColor: Equatable, Hashable, Sendable {
    case green
    case yellow
    case amber
    case red
    case cyan
    case neutral

    var swiftUIColor: Color {
        switch self {
        case .green:
            Color(red: 0.19, green: 0.86, blue: 0.43)
        case .yellow:
            Color(red: 1.0, green: 0.77, blue: 0.14)
        case .amber:
            Color(red: 1.0, green: 0.56, blue: 0.08)
        case .red:
            Color(red: 1.0, green: 0.27, blue: 0.25)
        case .cyan:
            Color(red: 0.22, green: 0.76, blue: 1.0)
        case .neutral:
            Color.white.opacity(0.42)
        }
    }
}

/// Rendering behavior for the winning notch signal.
nonisolated enum NotchSignalBehavior: Equatable, Hashable, Sendable {
    case hidden
    case dimStatic(opacity: Double)
    case silentHoverable
    case sweepThenFade(
        holdSeconds: Double,
        fadeOutSeconds: Double,
        pulseCount: Int = 1,
        direction: NotchWaveDirection = .outward,
        staggerSeconds: Double = NotchBeatWave.BURST_STAGGER_SECONDS,
        waveDurationSeconds: Double = NotchBeatWave.BURST_WAVE_DURATION_SECONDS
    )
    case pulse(
        periodSeconds: Double,
        isUrgent: Bool,
        pulseCount: Int = 1,
        direction: NotchWaveDirection = .outward,
        staggerSeconds: Double = NotchBeatWave.BURST_STAGGER_SECONDS,
        waveDurationSeconds: Double = NotchBeatWave.BURST_WAVE_DURATION_SECONDS
    )
    /// Full-stroke breathing glow across the entire notch outline (used for low battery & charging stall alerts).
    case glowPulse(periodSeconds: Double, isUrgent: Bool)

    var shouldPulse: Bool {
        switch self {
        case .pulse, .glowPulse:
            true
        case .hidden, .dimStatic, .silentHoverable, .sweepThenFade:
            false
        }
    }

    var isGlowPulse: Bool {
        if case .glowPulse = self { return true }
        return false
    }

    var pulsePeriodSeconds: Double {
        switch self {
        case .pulse(let period, _, _, _, _, _), .glowPulse(let period, _):
            period
        case .hidden, .dimStatic, .silentHoverable, .sweepThenFade:
            2.2
        }
    }

    var isUrgentPulse: Bool {
        switch self {
        case .pulse(_, let isUrgent, _, _, _, _), .glowPulse(_, let isUrgent):
            isUrgent
        case .hidden, .dimStatic, .silentHoverable, .sweepThenFade:
            false
        }
    }

    var pulseCount: Int {
        switch self {
        case .sweepThenFade(_, _, let count, _, _, _), .pulse(_, _, let count, _, _, _):
            max(1, count)
        case .hidden, .dimStatic, .silentHoverable, .glowPulse:
            1
        }
    }

    var waveDirection: NotchWaveDirection {
        switch self {
        case .sweepThenFade(_, _, _, let direction, _, _), .pulse(_, _, _, let direction, _, _):
            direction
        case .hidden, .dimStatic, .silentHoverable, .glowPulse:
            .outward
        }
    }

    var burstStaggerSeconds: Double {
        switch self {
        case .sweepThenFade(_, _, _, _, let stagger, _), .pulse(_, _, _, _, let stagger, _):
            stagger
        case .hidden, .dimStatic, .silentHoverable, .glowPulse:
            NotchBeatWave.BURST_STAGGER_SECONDS
        }
    }

    var burstWaveDurationSeconds: Double {
        switch self {
        case .sweepThenFade(_, _, _, _, _, let duration), .pulse(_, _, _, _, _, let duration):
            duration
        case .hidden, .dimStatic, .silentHoverable, .glowPulse:
            NotchBeatWave.BURST_WAVE_DURATION_SECONDS
        }
    }

    var shouldSweepOnEntry: Bool {
        switch self {
        case .sweepThenFade, .pulse:
            true
        case .hidden, .dimStatic, .silentHoverable, .glowPulse:
            false
        }
    }
}

/// Individual pill entry rendered in the notch hover pill.
nonisolated struct NotchPillItem: Equatable, Sendable {
    let color: NotchSignalColor
    let text: String
    /// Stable identity so the pill can animate position swaps when priority order changes.
    let slot: String

    init(color: NotchSignalColor, text: String, slot: String? = nil) {
        self.color = color
        self.text = text
        self.slot = slot ?? (text.hasSuffix(" ms") ? "ping" : "primary")
    }
}

/// Deduplicated visual key that changes only when the notch stroke should run a new visual transition.
nonisolated struct NotchVisualIdentity: Equatable, Hashable, Sendable {
    let sourceKey: String
    let color: NotchSignalColor
    let behavior: NotchSignalBehavior
    let transitionToken: UInt64
}

/// Final resolved output of the Priority Queue compositor rendered by `NotchOverlayView`.
nonisolated struct NotchResolvedSignal: Equatable, Sendable {
    let priority: Int
    let identity: NotchVisualIdentity
    let color: NotchSignalColor
    let behavior: NotchSignalBehavior
    let pillItems: [NotchPillItem]
    let showsStrokeOnHover: Bool

    var primaryPill: NotchPillItem {
        pillItems.first ?? NotchPillItem(color: .neutral, text: "Idle")
    }

    var secondaryPillText: String? {
        guard pillItems.count > 1 else { return nil }
        return pillItems.dropFirst().map(\.text).joined(separator: " · ")
    }
}

/// Transient preview state allowing the user to test any Ping, AI Agent, or Battery notch animation from Settings.
nonisolated enum NotchPreviewState: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case pingAlert
    case batteryCritical
    case batteryNotChargingCritical
    case agentApproval
    case agentError
    case batteryLow
    case batteryNotCharging
    case agentRunning
    case pingModerate
    case agentDone
    case batteryPluggedIn
    case batteryMilestone
    case pingGood

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pingAlert: "Ping Alert (RTO)"
        case .batteryCritical: "Critical Battery (≤10%)"
        case .batteryNotChargingCritical: "Not Charging (15m)"
        case .agentApproval: "AI Needs Approval"
        case .agentError: "AI Error"
        case .batteryLow: "Low Battery (≤20%)"
        case .batteryNotCharging: "Not Charging (10m)"
        case .agentRunning: "AI Running"
        case .pingModerate: "Ping Moderate"
        case .agentDone: "AI Done"
        case .batteryPluggedIn: "Charger Connected"
        case .batteryMilestone: "Battery Milestone (5%)"
        case .pingGood: "Ping Healthy"
        }
    }

    var shortLabel: String {
        switch self {
        case .pingAlert: "Alert / RTO"
        case .batteryCritical: "Critical (≤10%)"
        case .batteryNotChargingCritical: "No Charge 15m"
        case .agentApproval: "Approval (2x)"
        case .agentError: "Error (2x)"
        case .batteryLow: "Low (≤20%)"
        case .batteryNotCharging: "No Charge 10m"
        case .agentRunning: "Running"
        case .pingModerate: "Moderate"
        case .agentDone: "Done (2x)"
        case .batteryPluggedIn: "Plug-in (3x In)"
        case .batteryMilestone: "Milestone (5x In)"
        case .pingGood: "Healthy"
        }
    }

    var patternLabel: String {
        switch self {
        case .pingAlert: "Urgent Beat"
        case .batteryCritical, .batteryNotChargingCritical: "Red Glow Pulse"
        case .agentApproval, .agentError: "2x Burst"
        case .batteryLow, .batteryNotCharging: "Amber Glow Pulse"
        case .agentRunning, .pingModerate: "Calm Beat"
        case .agentDone: "2x Burst → Fade"
        case .batteryPluggedIn: "3x Slow Inward"
        case .batteryMilestone: "5x Slow Inward"
        case .pingGood: "Sweep → Fade"
        }
    }

    var color: NotchSignalColor {
        switch self {
        case .pingAlert, .agentError, .batteryCritical, .batteryNotChargingCritical: .red
        case .agentApproval, .batteryLow, .batteryNotCharging: .amber
        case .agentRunning: .cyan
        case .pingModerate: .yellow
        case .agentDone, .pingGood, .batteryPluggedIn, .batteryMilestone: .green
        }
    }

    /// True when the animation sweeps and fades out automatically rather than pulsing continuously.
    var isOneShot: Bool {
        switch self {
        case .agentDone, .pingGood, .batteryPluggedIn, .batteryMilestone:
            true
        case .pingAlert, .agentApproval, .agentError, .agentRunning, .pingModerate,
             .batteryLow, .batteryCritical, .batteryNotCharging, .batteryNotChargingCritical:
            false
        }
    }

    var autoClearSeconds: Double? {
        switch self {
        case .agentDone: 4.5
        case .pingGood: 5.5
        case .batteryPluggedIn: 4.5
        case .batteryMilestone: 5.5
        case .pingAlert, .agentApproval, .agentError, .agentRunning, .pingModerate,
             .batteryLow, .batteryCritical, .batteryNotCharging, .batteryNotChargingCritical:
            nil
        }
    }

    func resolvedSignal(token: UInt64) -> NotchResolvedSignal {
        switch self {
        case .pingAlert:
            let behavior = NotchSignalBehavior.pulse(
                periodSeconds: PingCategory.alert.pulsePeriodSeconds,
                isUrgent: true,
                pulseCount: 1
            )
            return NotchResolvedSignal(
                priority: NotchSignalPriority.PING_ALERT,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.ping.alert",
                    color: .red,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .red,
                behavior: behavior,
                pillItems: [NotchPillItem(color: .red, text: "RTO")],
                showsStrokeOnHover: true
            )

        case .batteryCritical:
            let behavior = NotchSignalBehavior.glowPulse(periodSeconds: 1.8, isUrgent: true)
            return NotchResolvedSignal(
                priority: NotchSignalPriority.BATTERY_CRITICAL,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.battery.critical",
                    color: .red,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .red,
                behavior: behavior,
                pillItems: [
                    NotchPillItem(color: .red, text: "Critical Battery · 8%"),
                    NotchPillItem(color: .green, text: "24 ms"),
                ],
                showsStrokeOnHover: true
            )

        case .batteryNotChargingCritical:
            let behavior = NotchSignalBehavior.glowPulse(periodSeconds: 1.8, isUrgent: true)
            return NotchResolvedSignal(
                priority: NotchSignalPriority.BATTERY_CRITICAL,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.battery.stalled.critical",
                    color: .red,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .red,
                behavior: behavior,
                pillItems: [
                    NotchPillItem(color: .red, text: "Not Charging (15m) · 62%"),
                    NotchPillItem(color: .green, text: "24 ms"),
                ],
                showsStrokeOnHover: true
            )

        case .agentApproval:
            let behavior = NotchSignalBehavior.pulse(
                periodSeconds: 1.75,
                isUrgent: true,
                pulseCount: 2
            )
            return NotchResolvedSignal(
                priority: NotchSignalPriority.AGENT_ATTENTION,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.agent.approval",
                    color: .amber,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .amber,
                behavior: behavior,
                pillItems: [
                    NotchPillItem(color: .amber, text: "Claude · demo · Approval"),
                    NotchPillItem(color: .green, text: "24 ms"),
                ],
                showsStrokeOnHover: true
            )

        case .agentError:
            let behavior = NotchSignalBehavior.pulse(
                periodSeconds: 1.75,
                isUrgent: true,
                pulseCount: 2
            )
            return NotchResolvedSignal(
                priority: NotchSignalPriority.AGENT_ATTENTION,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.agent.error",
                    color: .red,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .red,
                behavior: behavior,
                pillItems: [
                    NotchPillItem(color: .red, text: "Claude · demo · Error"),
                    NotchPillItem(color: .green, text: "24 ms"),
                ],
                showsStrokeOnHover: true
            )

        case .batteryLow:
            let behavior = NotchSignalBehavior.glowPulse(periodSeconds: 2.8, isUrgent: false)
            return NotchResolvedSignal(
                priority: NotchSignalPriority.BATTERY_WARNING,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.battery.low",
                    color: .amber,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .amber,
                behavior: behavior,
                pillItems: [
                    NotchPillItem(color: .amber, text: "Low Battery · 15%"),
                    NotchPillItem(color: .green, text: "24 ms"),
                ],
                showsStrokeOnHover: true
            )

        case .batteryNotCharging:
            let behavior = NotchSignalBehavior.glowPulse(periodSeconds: 2.8, isUrgent: false)
            return NotchResolvedSignal(
                priority: NotchSignalPriority.BATTERY_WARNING,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.battery.stalled.warning",
                    color: .amber,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .amber,
                behavior: behavior,
                pillItems: [
                    NotchPillItem(color: .amber, text: "Not Charging (10m) · 62%"),
                    NotchPillItem(color: .green, text: "24 ms"),
                ],
                showsStrokeOnHover: true
            )

        case .agentRunning:
            let behavior = NotchSignalBehavior.pulse(
                periodSeconds: 2.5,
                isUrgent: false,
                pulseCount: 1
            )
            return NotchResolvedSignal(
                priority: NotchSignalPriority.AGENT_RUNNING,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.agent.running",
                    color: .cyan,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .cyan,
                behavior: behavior,
                pillItems: [
                    NotchPillItem(color: .cyan, text: "Claude · demo"),
                    NotchPillItem(color: .green, text: "24 ms"),
                ],
                showsStrokeOnHover: true
            )

        case .pingModerate:
            let behavior = NotchSignalBehavior.pulse(
                periodSeconds: PingCategory.moderate.pulsePeriodSeconds,
                isUrgent: false,
                pulseCount: 1
            )
            return NotchResolvedSignal(
                priority: NotchSignalPriority.PING_MODERATE,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.ping.moderate",
                    color: .yellow,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .yellow,
                behavior: behavior,
                pillItems: [NotchPillItem(color: .yellow, text: "84 ms")],
                showsStrokeOnHover: true
            )

        case .agentDone:
            let behavior = NotchSignalBehavior.sweepThenFade(
                holdSeconds: 0.7,
                fadeOutSeconds: 2.2,
                pulseCount: 2
            )
            return NotchResolvedSignal(
                priority: NotchSignalPriority.AGENT_DONE,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.agent.done",
                    color: .green,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .green,
                behavior: behavior,
                pillItems: [
                    NotchPillItem(color: .green, text: "Claude · demo · Done"),
                    NotchPillItem(color: .green, text: "24 ms"),
                ],
                showsStrokeOnHover: true
            )

        case .batteryPluggedIn:
            let behavior = NotchSignalBehavior.sweepThenFade(
                holdSeconds: 0.5,
                fadeOutSeconds: 1.6,
                pulseCount: 3,
                direction: .inward,
                staggerSeconds: NotchBeatWave.SLOW_BURST_STAGGER_SECONDS,
                waveDurationSeconds: NotchBeatWave.SLOW_BURST_WAVE_DURATION_SECONDS
            )
            return NotchResolvedSignal(
                priority: NotchSignalPriority.BATTERY_CHARGING,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.battery.plugged",
                    color: .green,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .green,
                behavior: behavior,
                pillItems: [NotchPillItem(color: .green, text: "24 ms")],
                showsStrokeOnHover: true
            )

        case .batteryMilestone:
            let behavior = NotchSignalBehavior.sweepThenFade(
                holdSeconds: 0.5,
                fadeOutSeconds: 1.8,
                pulseCount: 5,
                direction: .inward,
                staggerSeconds: NotchBeatWave.SLOW_BURST_STAGGER_SECONDS,
                waveDurationSeconds: NotchBeatWave.SLOW_BURST_WAVE_DURATION_SECONDS
            )
            return NotchResolvedSignal(
                priority: NotchSignalPriority.BATTERY_CHARGING,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.battery.milestone",
                    color: .green,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .green,
                behavior: behavior,
                pillItems: [
                    NotchPillItem(color: .green, text: "⚡ 75%"),
                    NotchPillItem(color: .green, text: "24 ms"),
                ],
                showsStrokeOnHover: true
            )

        case .pingGood:
            let behavior = NotchSignalBehavior.sweepThenFade(
                holdSeconds: NotchSignalCompositor.GREEN_HOLD_SECONDS,
                fadeOutSeconds: NotchSignalCompositor.GREEN_FADE_OUT_SECONDS,
                pulseCount: 1
            )
            return NotchResolvedSignal(
                priority: NotchSignalPriority.PING_GOOD,
                identity: NotchVisualIdentity(
                    sourceKey: "preview.ping.good",
                    color: .green,
                    behavior: behavior,
                    transitionToken: token
                ),
                color: .green,
                behavior: behavior,
                pillItems: [NotchPillItem(color: .green, text: "24 ms")],
                showsStrokeOnHover: true
            )
        }
    }
}

/// Pure, deterministic priority queue compositor combining Ping, AI Agent, and Battery signals.
nonisolated enum NotchSignalCompositor {
    static let GREEN_HOLD_SECONDS = 1.5
    static let GREEN_FADE_OUT_SECONDS = 3.5
    static let PING_FRESH_SWEEP_WINDOW_SECONDS = 5.5

    /// Resolves the highest-priority stroke state and merged hover pill items.
    static func resolve(
        pingStatus: PingStatus,
        pingCategoryChangedAt: Date,
        pingTransitionToken: UInt64,
        agentSessions: [AgentSession],
        batterySignal: BatterySignalState = .none,
        batteryMilestonePercentage: Int? = nil,
        priorityConfig: NotchPriorityConfig = .default,
        previewState: NotchPreviewState? = nil,
        previewToken: UInt64 = 0,
        now: Date = .now
    ) -> NotchResolvedSignal {
        resolveWithCandidates(
            pingStatus: pingStatus,
            pingCategoryChangedAt: pingCategoryChangedAt,
            pingTransitionToken: pingTransitionToken,
            agentSessions: agentSessions,
            batterySignal: batterySignal,
            batteryMilestonePercentage: batteryMilestonePercentage,
            priorityConfig: priorityConfig,
            previewState: previewState,
            previewToken: previewToken,
            now: now
        ).winner
    }

    /// Resolves both the winning signal and all active live candidates so `NotchSignalQueueEngine`
    /// can enqueue preempted queue-enabled pulses.
    static func resolveWithCandidates(
        pingStatus: PingStatus,
        pingCategoryChangedAt: Date,
        pingTransitionToken: UInt64,
        agentSessions: [AgentSession],
        batterySignal: BatterySignalState = .none,
        batteryMilestonePercentage: Int? = nil,
        priorityConfig: NotchPriorityConfig = .default,
        previewState: NotchPreviewState? = nil,
        previewToken: UInt64 = 0,
        now: Date = .now
    ) -> (winner: NotchResolvedSignal, candidates: [NotchResolvedSignal]) {
        if let previewState {
            let preview = previewState.resolvedSignal(token: previewToken)
            return (preview, [preview])
        }
        let activeAgents = agentSessions
            .filter { $0.state != .clear && $0.expiresAt > now }
            .sorted { lhs, rhs in
                let lp = _agentPriority(for: lhs.state, config: priorityConfig)
                let rp = _agentPriority(for: rhs.state, config: priorityConfig)
                if lp != rp {
                    return lp > rp
                }
                return lhs.updatedAt > rhs.updatedAt
            }

        let pingCandidate = _pingCandidate(
            status: pingStatus,
            categoryChangedAt: pingCategoryChangedAt,
            transitionToken: pingTransitionToken,
            config: priorityConfig,
            now: now
        )
        let agentCandidate = activeAgents.first.map { _agentCandidate(for: $0, config: priorityConfig) }
        let batteryCandidate = _batteryCandidate(for: batterySignal, config: priorityConfig)

        var rawCandidates: [_Candidate] = [pingCandidate]
        if let agentCandidate { rawCandidates.append(agentCandidate) }
        if let batteryCandidate { rawCandidates.append(batteryCandidate) }

        var winner = pingCandidate
        if let agentCandidate, agentCandidate.priority > winner.priority {
            winner = agentCandidate
        }
        if let batteryCandidate, batteryCandidate.priority > winner.priority {
            winner = batteryCandidate
        }

        func makeResolved(_ candidate: _Candidate) -> NotchResolvedSignal {
            let pillItems = _buildPillItems(
                winnerSourceKey: candidate.sourceKey,
                pingStatus: pingStatus,
                activeAgents: activeAgents,
                batterySignal: batterySignal,
                batteryMilestonePercentage: batteryMilestonePercentage
            )
            return NotchResolvedSignal(
                priority: candidate.priority,
                identity: NotchVisualIdentity(
                    sourceKey: candidate.sourceKey,
                    color: candidate.color,
                    behavior: candidate.behavior,
                    transitionToken: candidate.transitionToken
                ),
                color: candidate.color,
                behavior: candidate.behavior,
                pillItems: pillItems,
                showsStrokeOnHover: candidate.behavior != .hidden
            )
        }

        let resolvedWinner = makeResolved(winner)
        let resolvedCandidates = rawCandidates.map(makeResolved)
        return (resolvedWinner, resolvedCandidates)
    }

    private struct _Candidate {
        let sourceKey: String
        let priority: Int
        let color: NotchSignalColor
        let behavior: NotchSignalBehavior
        let transitionToken: UInt64
    }

    private static func _agentPriority(for state: AgentState, config: NotchPriorityConfig) -> Int {
        switch state {
        case .attention: config.priority(for: .agentApproval)
        case .error: config.priority(for: .agentError)
        case .running: config.priority(for: .agentRunning)
        case .done: config.priority(for: .agentDone)
        case .clear: NotchSignalPriority.IDLE
        }
    }

    private static func _pingCandidate(
        status: PingStatus,
        categoryChangedAt: Date,
        transitionToken: UInt64,
        config: NotchPriorityConfig,
        now: Date
    ) -> _Candidate {
        switch status.category {
        case .alert:
            return _Candidate(
                sourceKey: "ping.alert",
                priority: config.priority(for: .pingAlert),
                color: .red,
                behavior: .pulse(periodSeconds: PingCategory.alert.pulsePeriodSeconds, isUrgent: true),
                transitionToken: transitionToken
            )
        case .moderate:
            return _Candidate(
                sourceKey: "ping.moderate",
                priority: config.priority(for: .pingModerate),
                color: .yellow,
                behavior: .pulse(periodSeconds: PingCategory.moderate.pulsePeriodSeconds, isUrgent: false),
                transitionToken: transitionToken
            )
        case .good:
            // Only emit a fresh green sweep while Ping's recovery is recent; once faded out,
            // returning from an AI agent session stays calmly invisible instead of double-flashing.
            let elapsed = now.timeIntervalSince(categoryChangedAt)
            let isFreshSweep = elapsed < PING_FRESH_SWEEP_WINDOW_SECONDS
            let behavior: NotchSignalBehavior = isFreshSweep
                ? .sweepThenFade(holdSeconds: GREEN_HOLD_SECONDS, fadeOutSeconds: GREEN_FADE_OUT_SECONDS)
                : .silentHoverable
            return _Candidate(
                sourceKey: "ping.good",
                priority: config.priority(for: .pingGood),
                color: .green,
                behavior: behavior,
                transitionToken: transitionToken
            )
        case .connecting:
            return _Candidate(
                sourceKey: "ping.connecting",
                priority: NotchSignalPriority.PING_CONNECTING,
                color: .neutral,
                behavior: .dimStatic(opacity: 0.45),
                transitionToken: transitionToken
            )
        case .paused:
            return _Candidate(
                sourceKey: "ping.paused",
                priority: NotchSignalPriority.IDLE,
                color: .neutral,
                behavior: .hidden,
                transitionToken: transitionToken
            )
        }
    }

    private static func _agentCandidate(for session: AgentSession, config: NotchPriorityConfig) -> _Candidate {
        switch session.state {
        case .attention:
            return _Candidate(
                sourceKey: "agent.attention",
                priority: config.priority(for: .agentApproval),
                color: .amber,
                behavior: .pulse(periodSeconds: 1.75, isUrgent: true, pulseCount: 2),
                transitionToken: 0
            )
        case .error:
            return _Candidate(
                sourceKey: "agent.error",
                priority: config.priority(for: .agentError),
                color: .red,
                behavior: .pulse(periodSeconds: 1.75, isUrgent: true, pulseCount: 2),
                transitionToken: 0
            )
        case .running:
            return _Candidate(
                sourceKey: "agent.running",
                priority: config.priority(for: .agentRunning),
                color: .cyan,
                behavior: .pulse(periodSeconds: 2.5, isUrgent: false, pulseCount: 1),
                transitionToken: 0
            )
        case .done:
            return _Candidate(
                sourceKey: "agent.done",
                priority: config.priority(for: .agentDone),
                color: .green,
                behavior: .sweepThenFade(holdSeconds: 0.7, fadeOutSeconds: 2.2, pulseCount: 2),
                transitionToken: session.transitionID
            )
        case .clear:
            return _Candidate(
                sourceKey: "agent.idle",
                priority: NotchSignalPriority.IDLE,
                color: .neutral,
                behavior: .hidden,
                transitionToken: 0
            )
        }
    }

    private static func _batteryCandidate(for state: BatterySignalState, config: NotchPriorityConfig) -> _Candidate? {
        switch state {
        case .none:
            return nil
        case .chargingStarted(_, let token, _):
            return _Candidate(
                sourceKey: "battery.charging.started",
                priority: config.priority(for: .batteryPluggedIn),
                color: .green,
                behavior: .sweepThenFade(
                    holdSeconds: 0.5,
                    fadeOutSeconds: 1.6,
                    pulseCount: 3,
                    direction: .inward,
                    staggerSeconds: NotchBeatWave.SLOW_BURST_STAGGER_SECONDS,
                    waveDurationSeconds: NotchBeatWave.SLOW_BURST_WAVE_DURATION_SECONDS
                ),
                transitionToken: token
            )
        case .chargingMilestone(_, let token, _):
            return _Candidate(
                sourceKey: "battery.charging.milestone",
                priority: config.priority(for: .batteryMilestone),
                color: .green,
                behavior: .sweepThenFade(
                    holdSeconds: 0.5,
                    fadeOutSeconds: 1.8,
                    pulseCount: 5,
                    direction: .inward,
                    staggerSeconds: NotchBeatWave.SLOW_BURST_STAGGER_SECONDS,
                    waveDurationSeconds: NotchBeatWave.SLOW_BURST_WAVE_DURATION_SECONDS
                ),
                transitionToken: token
            )
        case .lowBattery(_, let isCritical):
            return _Candidate(
                sourceKey: isCritical ? "battery.low.critical" : "battery.low.warning",
                priority: config.priority(for: isCritical ? .batteryCritical : .batteryLow),
                color: isCritical ? .red : .amber,
                behavior: .glowPulse(periodSeconds: isCritical ? 1.8 : 2.8, isUrgent: isCritical),
                transitionToken: 0
            )
        case .chargingStalled(_, _, let isCritical):
            return _Candidate(
                sourceKey: isCritical ? "battery.stalled.critical" : "battery.stalled.warning",
                priority: config.priority(for: isCritical ? .batteryNotChargingCritical : .batteryNotCharging),
                color: isCritical ? .red : .amber,
                behavior: .glowPulse(periodSeconds: isCritical ? 1.8 : 2.8, isUrgent: isCritical),
                transitionToken: 0
            )
        }
    }

    private static func _buildPillItems(
        winnerSourceKey: String,
        pingStatus: PingStatus,
        activeAgents: [AgentSession],
        batterySignal: BatterySignalState,
        batteryMilestonePercentage: Int?
    ) -> [NotchPillItem] {
        let pingColor = _pingColor(for: pingStatus.category)
        let pingItem = pingStatus == .paused ? nil : NotchPillItem(color: pingColor, text: pingStatus.pillText, slot: "ping")

        let agentItem: NotchPillItem? = activeAgents.first.map { topAgent in
            let extraCount = activeAgents.count - 1
            let agentText = extraCount > 0 ? "\(topAgent.pillText) (+\(extraCount))" : topAgent.pillText
            return NotchPillItem(color: _agentColor(for: topAgent.state), text: agentText, slot: "agent")
        }

        let batteryItem: NotchPillItem? = _batteryPillItem(
            signal: batterySignal,
            milestonePercentage: batteryMilestonePercentage
        )

        var items: [NotchPillItem] = []
        if winnerSourceKey.hasPrefix("battery.") {
            if let batteryItem { items.append(batteryItem) }
            if let agentItem { items.append(agentItem) }
            if let pingItem { items.append(pingItem) }
        } else if winnerSourceKey.hasPrefix("agent.") {
            if let agentItem { items.append(agentItem) }
            if let batteryItem { items.append(batteryItem) }
            if let pingItem { items.append(pingItem) }
        } else {
            if let pingItem { items.append(pingItem) }
            if let agentItem { items.append(agentItem) }
            if let batteryItem { items.append(batteryItem) }
        }

        if items.isEmpty {
            return [NotchPillItem(color: pingColor, text: pingStatus.pillText, slot: "ping")]
        }
        return items
    }

    private static func _batteryPillItem(
        signal: BatterySignalState,
        milestonePercentage: Int?
    ) -> NotchPillItem? {
        switch signal {
        case .lowBattery(_, let isCritical), .chargingStalled(_, _, let isCritical):
            guard let text = signal.pillText else { return nil }
            return NotchPillItem(color: isCritical ? .red : .amber, text: text, slot: "battery")
        case .chargingMilestone(let percentage, _, _):
            return NotchPillItem(color: .green, text: "⚡ \(percentage)%", slot: "battery")
        case .none, .chargingStarted:
            // Show milestone percentage on hover for as long as battery stays on that milestone number
            if let milestonePercentage {
                return NotchPillItem(color: .green, text: "⚡ \(milestonePercentage)%", slot: "battery")
            }
            return nil
        }
    }

    private static func _pingColor(for category: PingCategory) -> NotchSignalColor {
        switch category {
        case .good:
            .green
        case .moderate:
            .yellow
        case .alert:
            .red
        case .connecting, .paused:
            .neutral
        }
    }

    private static func _agentColor(for state: AgentState) -> NotchSignalColor {
        switch state {
        case .running:
            .cyan
        case .attention:
            .amber
        case .done:
            .green
        case .error:
            .red
        case .clear:
            .neutral
        }
    }
}
