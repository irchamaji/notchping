import Foundation
import Observation

/// Canonical user-orderable signal types inside the unified Notch Priority Queue.
nonisolated enum NotchSignalKind: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case pingAlert
    case batteryCritical
    case batteryNotChargingCritical
    case agentApproval
    case agentError
    case batteryLow
    case batteryNotCharging
    case batteryPluggedIn
    case batteryMilestone
    case agentRunning
    case pingModerate
    case agentDone
    case pingGood

    var id: String { rawValue }

    /// Default highest-to-lowest priority order.
    static let defaultOrder: [NotchSignalKind] = [
        .pingAlert,
        .batteryCritical,
        .batteryNotChargingCritical,
        .agentApproval,
        .agentError,
        .batteryLow,
        .batteryNotCharging,
        .batteryPluggedIn,
        .batteryMilestone,
        .agentRunning,
        .pingModerate,
        .agentDone,
        .pingGood,
    ]

    /// Signals queued by default when preempted by a higher-priority signal.
    /// Ping signals are intentionally excluded by default.
    static let defaultQueuedKinds: Set<NotchSignalKind> = [
        .batteryPluggedIn,
        .batteryMilestone,
        .agentDone,
    ]

    var previewState: NotchPreviewState {
        switch self {
        case .pingAlert: .pingAlert
        case .batteryCritical: .batteryCritical
        case .batteryNotChargingCritical: .batteryNotChargingCritical
        case .agentApproval: .agentApproval
        case .agentError: .agentError
        case .batteryLow: .batteryLow
        case .batteryNotCharging: .batteryNotCharging
        case .batteryPluggedIn: .batteryPluggedIn
        case .batteryMilestone: .batteryMilestone
        case .agentRunning: .agentRunning
        case .pingModerate: .pingModerate
        case .agentDone: .agentDone
        case .pingGood: .pingGood
        }
    }

    var title: String {
        switch self {
        case .pingAlert: "Ping Alert (RTO / >120 ms)"
        case .batteryCritical: "Critical Battery (≤10%)"
        case .batteryNotChargingCritical: "Not Charging (15m)"
        case .agentApproval: "AI Needs Approval"
        case .agentError: "AI Error"
        case .batteryLow: "Low Battery (≤20%)"
        case .batteryNotCharging: "Not Charging (10m)"
        case .batteryPluggedIn: "Charger Connected"
        case .batteryMilestone: "Battery Milestone (+5%)"
        case .agentRunning: "AI Running"
        case .pingModerate: "Ping Moderate (50–120 ms)"
        case .agentDone: "AI Done"
        case .pingGood: "Ping Healthy (<50 ms)"
        }
    }

    var color: NotchSignalColor {
        previewState.color
    }

    var patternLabel: String {
        previewState.patternLabel
    }

    var isOneShot: Bool {
        previewState.isOneShot
    }

    var defaultPriority: Int {
        switch self {
        case .pingAlert: NotchSignalPriority.PING_ALERT
        case .batteryCritical, .batteryNotChargingCritical: NotchSignalPriority.BATTERY_CRITICAL
        case .agentApproval, .agentError: NotchSignalPriority.AGENT_ATTENTION
        case .batteryLow, .batteryNotCharging: NotchSignalPriority.BATTERY_WARNING
        case .batteryPluggedIn, .batteryMilestone: NotchSignalPriority.BATTERY_CHARGING
        case .agentRunning: NotchSignalPriority.AGENT_RUNNING
        case .pingModerate: NotchSignalPriority.PING_MODERATE
        case .agentDone: NotchSignalPriority.AGENT_DONE
        case .pingGood: NotchSignalPriority.PING_GOOD
        }
    }

    /// Playback window when a queued signal is dequeued after a higher-priority signal clears.
    var queuedPlaybackSeconds: TimeInterval {
        switch self {
        case .batteryPluggedIn: 4.2
        case .batteryMilestone: 5.2
        case .agentDone: 3.8
        case .pingGood: 5.2
        case .pingAlert, .batteryCritical, .batteryNotChargingCritical,
             .agentApproval, .agentError, .batteryLow, .batteryNotCharging,
             .agentRunning, .pingModerate:
            3.5
        }
    }

    /// Amber signals supporting auto-shown notch status labels.
    static let amberAlertKinds: [NotchSignalKind] = [
        .agentApproval,
        .batteryLow,
        .batteryNotCharging,
    ]

    /// Red signals supporting auto-shown notch status labels.
    static let redAlertKinds: [NotchSignalKind] = [
        .pingAlert,
        .agentError,
        .batteryCritical,
        .batteryNotChargingCritical,
    ]

    static let defaultAutoShowPillKinds: Set<NotchSignalKind> = Set(amberAlertKinds + redAlertKinds)

    /// Maps a compositor `sourceKey` (live or preview) back to its canonical `NotchSignalKind`.
    static func from(sourceKey: String) -> NotchSignalKind? {
        switch sourceKey {
        case "ping.alert", "preview.ping.alert": .pingAlert
        case "ping.moderate", "preview.ping.moderate": .pingModerate
        case "ping.good", "preview.ping.good": .pingGood
        case "agent.attention", "preview.agent.approval": .agentApproval
        case "agent.error", "preview.agent.error": .agentError
        case "agent.running", "preview.agent.running": .agentRunning
        case "agent.done", "preview.agent.done": .agentDone
        case "battery.low.critical", "preview.battery.critical": .batteryCritical
        case "battery.stalled.critical", "preview.battery.stalled.critical": .batteryNotChargingCritical
        case "battery.low.warning", "preview.battery.low": .batteryLow
        case "battery.stalled.warning", "preview.battery.stalled.warning": .batteryNotCharging
        case "battery.charging.started", "preview.battery.plugged": .batteryPluggedIn
        case "battery.charging.milestone", "preview.battery.milestone": .batteryMilestone
        default: nil
        }
    }
}

/// User-configured priority ordering and per-signal queueing rules.
nonisolated struct NotchPriorityConfig: Equatable, Sendable {
    let order: [NotchSignalKind]
    let queuedKinds: Set<NotchSignalKind>

    static let `default` = NotchPriorityConfig(
        order: NotchSignalKind.defaultOrder,
        queuedKinds: NotchSignalKind.defaultQueuedKinds
    )

    init(order: [NotchSignalKind], queuedKinds: Set<NotchSignalKind>) {
        self.order = Self.normalizedOrder(order)
        self.queuedKinds = queuedKinds
    }

    /// Returns a strictly ordered priority score reflecting `order`.
    /// Preserves legacy `NotchSignalPriority` constants when `order` matches `defaultOrder`.
    func priority(for kind: NotchSignalKind) -> Int {
        if order == NotchSignalKind.defaultOrder {
            return kind.defaultPriority
        }
        guard let index = order.firstIndex(of: kind) else {
            return kind.defaultPriority
        }
        // Highest item gets highest integer score; all items stay well above PING_CONNECTING (10) and IDLE (0).
        return 1000 - index * 10
    }

    func isQueueEnabled(for kind: NotchSignalKind) -> Bool {
        queuedKinds.contains(kind)
    }

    static func normalizedOrder(_ rawOrder: [NotchSignalKind]) -> [NotchSignalKind] {
        var seen: Set<NotchSignalKind> = []
        var result: [NotchSignalKind] = []
        result.reserveCapacity(NotchSignalKind.defaultOrder.count)

        for kind in rawOrder where !seen.contains(kind) {
            seen.insert(kind)
            result.append(kind)
        }
        for kind in NotchSignalKind.defaultOrder where !seen.contains(kind) {
            seen.insert(kind)
            result.append(kind)
        }
        return result
    }
}

/// A preempted signal waiting in line to play once higher-priority signals finish.
nonisolated struct QueuedNotchSignal: Equatable, Sendable, Identifiable {
    let id: String
    let kind: NotchSignalKind
    let signal: NotchResolvedSignal
    let enqueuedAt: Date
    let expiresAt: Date
}

/// Pure, deterministic signal queue that buffers preempted queue-enabled pulses and plays them
/// in priority order once higher-priority signals clear.
nonisolated struct NotchSignalQueueEngine: Sendable {
    static let DEFAULT_TTL_SECONDS: TimeInterval = 300

    private(set) var pending: [QueuedNotchSignal] = []
    private(set) var playing: QueuedNotchSignal?
    private(set) var playingEndsAt: Date?

    private var _observedEventKeys: Set<String> = []
    private var _playbackToken: UInt64 = 10_000

    /// Updates the queue given the current live candidates and live winner, returning the effective
    /// resolved signal to display on the notch.
    @discardableResult
    mutating func resolve(
        liveWinner: NotchResolvedSignal,
        liveCandidates: [NotchResolvedSignal],
        config: NotchPriorityConfig,
        now: Date = .now
    ) -> NotchResolvedSignal {
        // 1. Prune expired pending items
        pending.removeAll { $0.expiresAt <= now }

        // 2. Finish active queued playback if its duration elapsed
        if let end = playingEndsAt, now >= end {
            playing = nil
            playingEndsAt = nil
        }

        // 3. Mark the live winner's event as seen (so it isn't re-queued if preempted mid-way unless a new event fires)
        if let winnerKind = NotchSignalKind.from(sourceKey: liveWinner.identity.sourceKey),
           liveWinner.behavior != .hidden && liveWinner.behavior != .silentHoverable {
            _observedEventKeys.insert(_eventKey(for: liveWinner, kind: winnerKind))
        }

        // 4. Enqueue any active candidate that was preempted by a higher-priority winner AND has queueing enabled
        for candidate in liveCandidates {
            guard candidate.identity.sourceKey != liveWinner.identity.sourceKey else { continue }
            guard candidate.behavior != .hidden && candidate.behavior != .silentHoverable else { continue }
            guard let kind = NotchSignalKind.from(sourceKey: candidate.identity.sourceKey) else { continue }
            guard config.isQueueEnabled(for: kind) else { continue }
            guard candidate.priority < liveWinner.priority else { continue }

            let key = _eventKey(for: candidate, kind: kind)
            guard !_observedEventKeys.contains(key) else { continue }
            _observedEventKeys.insert(key)

            // Replace any older pending item of the same kind so the user sees the freshest event
            pending.removeAll { $0.kind == kind }
            pending.append(
                QueuedNotchSignal(
                    id: key,
                    kind: kind,
                    signal: candidate,
                    enqueuedAt: now,
                    expiresAt: now.addingTimeInterval(Self.DEFAULT_TTL_SECONDS)
                )
            )
        }

        // Keep observed event cache bounded
        if _observedEventKeys.count > 128 {
            _observedEventKeys.removeAll()
        }

        // 5. If a queued item is currently playing, check whether a higher-priority live signal preempts it
        if let active = playing {
            let activePriority = config.priority(for: active.kind)
            if liveWinner.priority > activePriority {
                // Re-queue if still unexpired and queue-enabled so it resumes when the urgent signal clears
                if config.isQueueEnabled(for: active.kind), active.expiresAt > now {
                    pending.removeAll { $0.kind == active.kind }
                    pending.append(active)
                }
                playing = nil
                playingEndsAt = nil
                return liveWinner
            }
            return active.signal
        }

        // 6. Promote the highest-priority pending item whose priority beats the current live winner
        //    (or whenever the live winner is silent/idle/healthy-faded)
        let sortedPending = pending.sorted { lhs, rhs in
            let lp = config.priority(for: lhs.kind)
            let rp = config.priority(for: rhs.kind)
            if lp != rp { return lp > rp }
            return lhs.enqueuedAt < rhs.enqueuedAt
        }

        if let next = sortedPending.first {
            let nextPriority = config.priority(for: next.kind)
            let liveIsIdleOrSilent = liveWinner.behavior == .hidden
                || liveWinner.behavior == .silentHoverable
                || liveWinner.priority <= NotchSignalPriority.PING_CONNECTING

            if liveIsIdleOrSilent || nextPriority > liveWinner.priority {
                pending.removeAll { $0.id == next.id }
                _playbackToken &+= 1
                let replayedSignal = _withFreshPlaybackToken(next.signal, token: _playbackToken, priority: nextPriority)
                let promoted = QueuedNotchSignal(
                    id: next.id,
                    kind: next.kind,
                    signal: replayedSignal,
                    enqueuedAt: next.enqueuedAt,
                    expiresAt: next.expiresAt
                )
                playing = promoted
                playingEndsAt = now.addingTimeInterval(next.kind.queuedPlaybackSeconds)
                return replayedSignal
            }
        }

        return liveWinner
    }

    mutating func clear() {
        pending.removeAll()
        playing = nil
        playingEndsAt = nil
    }

    private func _eventKey(for signal: NotchResolvedSignal, kind: NotchSignalKind) -> String {
        "\(kind.rawValue)#\(signal.identity.transitionToken)#\(signal.primaryPill.text)"
    }

    private func _withFreshPlaybackToken(
        _ signal: NotchResolvedSignal,
        token: UInt64,
        priority: Int
    ) -> NotchResolvedSignal {
        NotchResolvedSignal(
            priority: priority,
            identity: NotchVisualIdentity(
                sourceKey: signal.identity.sourceKey,
                color: signal.identity.color,
                behavior: signal.identity.behavior,
                transitionToken: token
            ),
            color: signal.color,
            behavior: signal.behavior,
            pillItems: signal.pillItems,
            showsStrokeOnHover: signal.showsStrokeOnHover
        )
    }
}

/// Observable coordinator owning the live `NotchSignalQueueEngine` and scheduling wakeups
/// so queued items finish cleanly and promote the next pending signal without mutating state during SwiftUI body evaluation.
@Observable
final class NotchSignalQueueCoordinator {
    @ObservationIgnored private var _engine = NotchSignalQueueEngine()
    @ObservationIgnored private var _lastLiveWinner: NotchResolvedSignal?
    @ObservationIgnored private var _lastLiveCandidates: [NotchResolvedSignal] = []
    @ObservationIgnored private var _lastConfig: NotchPriorityConfig = .default
    @ObservationIgnored private var _expiryTask: Task<Void, Never>?

    private(set) var effectiveSignal: NotchResolvedSignal?
    private(set) var pendingCount: Int = 0
    private(set) var isPlayingQueued: Bool = false

    func sync(
        liveWinner: NotchResolvedSignal,
        liveCandidates: [NotchResolvedSignal],
        config: NotchPriorityConfig,
        now: Date = .now
    ) {
        _lastLiveWinner = liveWinner
        _lastLiveCandidates = liveCandidates
        _lastConfig = config

        let next = _engine.resolve(
            liveWinner: liveWinner,
            liveCandidates: liveCandidates,
            config: config,
            now: now
        )
        _publish(next, now: now)
    }

    func clear() {
        _expiryTask?.cancel()
        _expiryTask = nil
        _engine.clear()
        pendingCount = 0
        isPlayingQueued = false
        effectiveSignal = _lastLiveWinner
    }

    private func _publish(_ signal: NotchResolvedSignal, now: Date) {
        if effectiveSignal != signal {
            effectiveSignal = signal
        }
        let nextPending = _engine.pending.count
        if pendingCount != nextPending {
            pendingCount = nextPending
        }
        let nextPlaying = _engine.playing != nil
        if isPlayingQueued != nextPlaying {
            isPlayingQueued = nextPlaying
        }
        _scheduleNextWakeupIfNeeded(now: now)
    }

    private func _scheduleNextWakeupIfNeeded(now: Date) {
        guard let end = _engine.playingEndsAt else {
            _expiryTask?.cancel()
            _expiryTask = nil
            return
        }
        let delay = max(0.05, end.timeIntervalSince(now) + 0.05)
        _expiryTask?.cancel()
        _expiryTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, let liveWinner = self._lastLiveWinner else { return }
            let nextNow = Date.now
            let next = self._engine.resolve(
                liveWinner: liveWinner,
                liveCandidates: self._lastLiveCandidates,
                config: self._lastConfig,
                now: nextNow
            )
            self._publish(next, now: nextNow)
        }
    }
}
