import Observation
import SwiftUI

/// Single shared source of truth for the compositor's live signal, queue playback, and pulse transition state.
/// Shared by `NotchOverlayView`, `NotchAlertView`, and Settings so the hairline notch and expanding alerts
/// remain phase-locked when transitioning or morphing.
@Observable
final class NotchSignalCoordinator {
    struct LiveSnapshot: Equatable {
        let winner: NotchResolvedSignal
        let candidates: [NotchResolvedSignal]
        let config: NotchPriorityConfig
    }

    let monitor: PingMonitor
    let agentMonitor: AgentMonitor
    let batteryMonitor: BatteryMonitor
    let settings: AppSettings

    private let _signalQueue = NotchSignalQueueCoordinator()

    private(set) var renderedIdentity = NotchVisualIdentity(
        sourceKey: "ping.connecting",
        color: .neutral,
        behavior: .dimStatic(opacity: 0.45),
        transitionToken: 0
    )
    private(set) var outgoingColor: NotchSignalColor?
    private(set) var outgoingPulsing = false
    private(set) var outgoingOpacity: Double = 0.0
    private(set) var transitionStartDate: Date = .distantPast
    private(set) var isTransitioning = false
    private(set) var suppressBeatsAfterDate: Date?
    private(set) var signalOpacity: Double = 0.0

    /// True while an interactive expanding notch alert is visible on screen.
    var isExpandingAlertActive = false

    init(
        monitor: PingMonitor,
        agentMonitor: AgentMonitor,
        batteryMonitor: BatteryMonitor,
        settings: AppSettings
    ) {
        self.monitor = monitor
        self.agentMonitor = agentMonitor
        self.batteryMonitor = batteryMonitor
        self.settings = settings
    }

    var liveSnapshot: LiveSnapshot {
        let config = settings.priorityConfig
        let result = NotchSignalCompositor.resolveWithCandidates(
            pingStatus: monitor.status,
            pingCategoryChangedAt: monitor.categoryChangedAt,
            pingTransitionToken: monitor.categoryTransitionToken,
            agentSessions: settings.aiAgentsEnabled ? agentMonitor.activeSessions : [],
            batterySignal: settings.batteryEnabled ? batteryMonitor.signalState : .none,
            batteryMilestonePercentage: settings.batteryEnabled ? batteryMonitor.activeMilestonePercentage : nil,
            priorityConfig: config,
            previewState: settings.previewState,
            previewToken: settings.previewToken
        )
        return LiveSnapshot(winner: result.winner, candidates: result.candidates, config: config)
    }

    func resolvedSignal(from snapshot: LiveSnapshot) -> NotchResolvedSignal {
        if settings.previewState != nil {
            return snapshot.winner
        }
        return _signalQueue.effectiveSignal ?? snapshot.winner
    }

    var activeSignal: NotchResolvedSignal {
        resolvedSignal(from: liveSnapshot)
    }

    func syncQueue(with snapshot: LiveSnapshot) {
        guard settings.previewState == nil else { return }
        _signalQueue.sync(
            liveWinner: snapshot.winner,
            liveCandidates: snapshot.candidates,
            config: snapshot.config
        )
    }

    func handleTransition(
        to newIdentity: NotchVisualIdentity,
        reduceMotion: Bool,
        hoverStrokeOpacity: Double
    ) async {
        switch newIdentity.behavior {
        case .hidden, .silentHoverable:
            suppressBeatsAfterDate = nil
            let shouldFade = signalOpacity > 0.01
            outgoingColor = nil
            outgoingPulsing = false
            outgoingOpacity = 0.0
            isTransitioning = false
            if shouldFade {
                withAnimation(reduceMotion ? .none : .easeOut(duration: 0.3)) {
                    signalOpacity = 0.0
                }
            } else {
                _setSignalOpacityImmediately(0.0)
            }
            renderedIdentity = newIdentity
            return

        case .dimStatic(let opacity):
            suppressBeatsAfterDate = nil
            renderedIdentity = newIdentity
            outgoingColor = nil
            outgoingPulsing = false
            outgoingOpacity = 0.0
            isTransitioning = false
            _setSignalOpacityImmediately(opacity)
            return

        case .glowPulse:
            suppressBeatsAfterDate = nil
            outgoingColor = nil
            outgoingPulsing = false
            outgoingOpacity = 0.0
            isTransitioning = false
            if newIdentity != renderedIdentity {
                renderedIdentity = newIdentity
                transitionStartDate = .now
            }
            withAnimation(reduceMotion ? .none : .easeOut(duration: 0.25)) {
                signalOpacity = 1.0
            }
            return

        case .sweepThenFade, .pulse:
            break
        }

        let entryBurstDuration = newIdentity.behavior.pulseCount > 1
            ? max(
                NotchBeatWave.TRANSITION_DURATION_SECONDS,
                NotchBeatWave.burstActiveDuration(
                    pulseCount: newIdentity.behavior.pulseCount,
                    staggerSeconds: newIdentity.behavior.burstStaggerSeconds,
                    waveDurationSeconds: newIdentity.behavior.burstWaveDurationSeconds
                )
            )
            : NotchBeatWave.TRANSITION_DURATION_SECONDS

        if newIdentity == renderedIdentity {
            suppressBeatsAfterDate = nil
            let remainingSweep = NotchBeatWave.remainingTransitionDuration(
                elapsed: Date.now.timeIntervalSince(transitionStartDate),
                transitionDuration: entryBurstDuration,
                reduceMotion: reduceMotion
            )
            if remainingSweep > 0 {
                do {
                    try await Task.sleep(for: .seconds(remainingSweep))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
            }
            isTransitioning = false
            outgoingColor = nil
            outgoingPulsing = false
            outgoingOpacity = 0.0

            if case .sweepThenFade(let holdSeconds, let fadeOutSeconds, _, _, _, _) = newIdentity.behavior,
               signalOpacity > 0.01 {
                await _holdAndFadeOut(
                    holdSeconds: holdSeconds,
                    fadeOutSeconds: fadeOutSeconds,
                    reduceMotion: reduceMotion
                )
            }
            return
        }

        // Let any in-flight glow finish traveling to the outer edge before igniting the new color.
        let now = Date.now
        let remainingWave = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: now.timeIntervalSince(transitionStartDate),
            behavior: renderedIdentity.behavior,
            reduceMotion: reduceMotion
        )
        if remainingWave > 0 {
            suppressBeatsAfterDate = now.addingTimeInterval(remainingWave)
            do {
                try await Task.sleep(for: .seconds(remainingWave))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
        }
        suppressBeatsAfterDate = nil

        let previousIdentity = renderedIdentity
        let previousVisibleOpacity = max(signalOpacity, hoverStrokeOpacity)
        renderedIdentity = newIdentity

        if !reduceMotion {
            let hasVisibleOutgoing = previousIdentity.color != newIdentity.color && previousVisibleOpacity > 0.02
            outgoingColor = hasVisibleOutgoing ? previousIdentity.color : nil
            outgoingPulsing = previousIdentity.behavior.shouldPulse
            outgoingOpacity = hasVisibleOutgoing ? previousVisibleOpacity : 0.0
            transitionStartDate = .now
            isTransitioning = true
        } else {
            outgoingColor = nil
            outgoingPulsing = false
            outgoingOpacity = 0.0
            isTransitioning = false
        }

        _setSignalOpacityImmediately(1.0)

        if isTransitioning {
            do {
                try await Task.sleep(for: .seconds(entryBurstDuration))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            isTransitioning = false
            outgoingColor = nil
            outgoingPulsing = false
            outgoingOpacity = 0.0
        }

        if case .sweepThenFade(let holdSeconds, let fadeOutSeconds, _, _, _, _) = newIdentity.behavior {
            await _holdAndFadeOut(
                holdSeconds: holdSeconds,
                fadeOutSeconds: fadeOutSeconds,
                reduceMotion: reduceMotion
            )
        }
    }

    private func _holdAndFadeOut(
        holdSeconds: Double,
        fadeOutSeconds: Double,
        reduceMotion: Bool
    ) async {
        do {
            try await Task.sleep(for: .seconds(holdSeconds))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? .none : .easeOut(duration: fadeOutSeconds)) {
            signalOpacity = 0.0
        }
    }

    private func _setSignalOpacityImmediately(_ value: Double) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            signalOpacity = value
        }
    }
}
