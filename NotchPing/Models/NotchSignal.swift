import SwiftUI

/// Explicit priority tiers inside the unified notch compositor:
/// Ping Alert (RTO/>120ms) > AI Needs Approval/Error > AI Running > Ping Moderate > AI Done > Ping Good.
nonisolated enum NotchSignalPriority {
    static let PING_ALERT = 100
    static let AGENT_ATTENTION = 85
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
    case sweepThenFade(holdSeconds: Double, fadeOutSeconds: Double, pulseCount: Int = 1)
    case pulse(periodSeconds: Double, isUrgent: Bool, pulseCount: Int = 1)

    var shouldPulse: Bool {
        if case .pulse = self { return true }
        return false
    }

    var pulsePeriodSeconds: Double {
        if case .pulse(let period, _, _) = self {
            return period
        }
        return 2.2
    }

    var isUrgentPulse: Bool {
        if case .pulse(_, let isUrgent, _) = self {
            return isUrgent
        }
        return false
    }

    var pulseCount: Int {
        switch self {
        case .sweepThenFade(_, _, let count), .pulse(_, _, let count):
            max(1, count)
        case .hidden, .dimStatic, .silentHoverable:
            1
        }
    }

    var shouldSweepOnEntry: Bool {
        switch self {
        case .sweepThenFade, .pulse:
            true
        case .hidden, .dimStatic, .silentHoverable:
            false
        }
    }
}

/// Individual pill entry rendered in the notch hover pill.
nonisolated struct NotchPillItem: Equatable, Sendable {
    let color: NotchSignalColor
    let text: String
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

/// Transient preview state allowing the user to test any Ping or AI Agent notch animation from Settings.
nonisolated enum NotchPreviewState: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case pingAlert
    case agentApproval
    case agentError
    case agentRunning
    case pingModerate
    case agentDone
    case pingGood

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pingAlert: "Ping Alert (RTO)"
        case .agentApproval: "AI Needs Approval"
        case .agentError: "AI Error"
        case .agentRunning: "AI Running"
        case .pingModerate: "Ping Moderate"
        case .agentDone: "AI Done"
        case .pingGood: "Ping Healthy"
        }
    }

    var shortLabel: String {
        switch self {
        case .pingAlert: "Alert / RTO"
        case .agentApproval: "Approval (2x)"
        case .agentError: "Error (2x)"
        case .agentRunning: "Running"
        case .pingModerate: "Moderate"
        case .agentDone: "Done (2x)"
        case .pingGood: "Healthy"
        }
    }

    var patternLabel: String {
        switch self {
        case .pingAlert: "Urgent Beat"
        case .agentApproval, .agentError: "2x Burst"
        case .agentRunning, .pingModerate: "Calm Beat"
        case .agentDone: "2x Burst → Fade"
        case .pingGood: "Sweep → Fade"
        }
    }

    var color: NotchSignalColor {
        switch self {
        case .pingAlert, .agentError: .red
        case .agentApproval: .amber
        case .agentRunning: .cyan
        case .pingModerate: .yellow
        case .agentDone, .pingGood: .green
        }
    }

    /// True when the animation sweeps and fades out automatically rather than pulsing continuously.
    var isOneShot: Bool {
        switch self {
        case .agentDone, .pingGood:
            true
        case .pingAlert, .agentApproval, .agentError, .agentRunning, .pingModerate:
            false
        }
    }

    var autoClearSeconds: Double? {
        switch self {
        case .agentDone: 4.5
        case .pingGood: 5.5
        case .pingAlert, .agentApproval, .agentError, .agentRunning, .pingModerate: nil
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

/// Pure, deterministic priority queue compositor combining Ping and AI Agent signals.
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
        previewState: NotchPreviewState? = nil,
        previewToken: UInt64 = 0,
        now: Date = .now
    ) -> NotchResolvedSignal {
        if let previewState {
            return previewState.resolvedSignal(token: previewToken)
        }
        let activeAgents = agentSessions
            .filter { $0.state != .clear && $0.expiresAt > now }
            .sorted { lhs, rhs in
                if lhs.state.signalPriority != rhs.state.signalPriority {
                    return lhs.state.signalPriority > rhs.state.signalPriority
                }
                return lhs.updatedAt > rhs.updatedAt
            }

        let pingCandidate = _pingCandidate(
            status: pingStatus,
            categoryChangedAt: pingCategoryChangedAt,
            transitionToken: pingTransitionToken,
            now: now
        )
        let agentCandidate = activeAgents.first.map { _agentCandidate(for: $0) }

        let winner: _Candidate
        if let agentCandidate, agentCandidate.priority > pingCandidate.priority {
            winner = agentCandidate
        } else {
            winner = pingCandidate
        }

        let pillItems = _buildPillItems(
            winnerIsAgent: agentCandidate != nil && winner.sourceKey == agentCandidate?.sourceKey,
            pingStatus: pingStatus,
            activeAgents: activeAgents
        )

        let showsStrokeOnHover = winner.behavior != .hidden

        return NotchResolvedSignal(
            priority: winner.priority,
            identity: NotchVisualIdentity(
                sourceKey: winner.sourceKey,
                color: winner.color,
                behavior: winner.behavior,
                transitionToken: winner.transitionToken
            ),
            color: winner.color,
            behavior: winner.behavior,
            pillItems: pillItems,
            showsStrokeOnHover: showsStrokeOnHover
        )
    }

    private struct _Candidate {
        let sourceKey: String
        let priority: Int
        let color: NotchSignalColor
        let behavior: NotchSignalBehavior
        let transitionToken: UInt64
    }

    private static func _pingCandidate(
        status: PingStatus,
        categoryChangedAt: Date,
        transitionToken: UInt64,
        now: Date
    ) -> _Candidate {
        switch status.category {
        case .alert:
            return _Candidate(
                sourceKey: "ping.alert",
                priority: NotchSignalPriority.PING_ALERT,
                color: .red,
                behavior: .pulse(periodSeconds: PingCategory.alert.pulsePeriodSeconds, isUrgent: true),
                transitionToken: transitionToken
            )
        case .moderate:
            return _Candidate(
                sourceKey: "ping.moderate",
                priority: NotchSignalPriority.PING_MODERATE,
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
                priority: NotchSignalPriority.PING_GOOD,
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

    private static func _agentCandidate(for session: AgentSession) -> _Candidate {
        switch session.state {
        case .attention:
            return _Candidate(
                sourceKey: "agent.attention",
                priority: NotchSignalPriority.AGENT_ATTENTION,
                color: .amber,
                behavior: .pulse(periodSeconds: 1.75, isUrgent: true, pulseCount: 2),
                transitionToken: 0
            )
        case .error:
            return _Candidate(
                sourceKey: "agent.error",
                priority: NotchSignalPriority.AGENT_ATTENTION,
                color: .red,
                behavior: .pulse(periodSeconds: 1.75, isUrgent: true, pulseCount: 2),
                transitionToken: 0
            )
        case .running:
            return _Candidate(
                sourceKey: "agent.running",
                priority: NotchSignalPriority.AGENT_RUNNING,
                color: .cyan,
                behavior: .pulse(periodSeconds: 2.5, isUrgent: false, pulseCount: 1),
                transitionToken: 0
            )
        case .done:
            return _Candidate(
                sourceKey: "agent.done",
                priority: NotchSignalPriority.AGENT_DONE,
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

    private static func _buildPillItems(
        winnerIsAgent: Bool,
        pingStatus: PingStatus,
        activeAgents: [AgentSession]
    ) -> [NotchPillItem] {
        let pingColor = _pingColor(for: pingStatus.category)
        let pingItem = NotchPillItem(color: pingColor, text: pingStatus.pillText)

        guard let topAgent = activeAgents.first else {
            return [pingItem]
        }

        let extraCount = activeAgents.count - 1
        let agentText = extraCount > 0 ? "\(topAgent.pillText) (+\(extraCount))" : topAgent.pillText
        let agentItem = NotchPillItem(color: _agentColor(for: topAgent.state), text: agentText)

        if pingStatus == .paused {
            return [agentItem]
        }
        return winnerIsAgent ? [agentItem, pingItem] : [pingItem, agentItem]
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
