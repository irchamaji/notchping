import Foundation

/// Pure symmetrical path-range math for a beat wave radiating outward from the notch center (`0.5`)
/// to both outer tips (`0.0` top-left and `1.0` top-right).
nonisolated enum NotchBeatWave {
    struct Layer: Sendable {
        let halfSpan: Double
        let coreOpacity: Double
        let glowOpacity: Double
    }

    static let ACTIVE_FRACTION = 0.84
    static let TRANSITION_DURATION_SECONDS = 0.85
    static let BURST_STAGGER_SECONDS = 0.15
    static let BURST_WAVE_DURATION_SECONDS = 0.90

    /// Concentric feathered layers forming a smooth luminous pulse without segment seams.
    static let LAYERS: [Layer] = [
        Layer(halfSpan: 0.24, coreOpacity: 0.12, glowOpacity: 0.06),
        Layer(halfSpan: 0.19, coreOpacity: 0.14, glowOpacity: 0.07),
        Layer(halfSpan: 0.14, coreOpacity: 0.16, glowOpacity: 0.08),
        Layer(halfSpan: 0.10, coreOpacity: 0.18, glowOpacity: 0.09),
        Layer(halfSpan: 0.065, coreOpacity: 0.20, glowOpacity: 0.10),
        Layer(halfSpan: 0.035, coreOpacity: 0.22, glowOpacity: 0.10),
    ]

    /// Tighter feathered layers used when 3 pulses travel rapidly in a burst
    /// so each pulse stays crisp and distinctly separated along the notch.
    static let BURST_LAYERS: [Layer] = [
        Layer(halfSpan: 0.11, coreOpacity: 0.13, glowOpacity: 0.06),
        Layer(halfSpan: 0.085, coreOpacity: 0.16, glowOpacity: 0.07),
        Layer(halfSpan: 0.06, coreOpacity: 0.19, glowOpacity: 0.08),
        Layer(halfSpan: 0.04, coreOpacity: 0.22, glowOpacity: 0.09),
        Layer(halfSpan: 0.022, coreOpacity: 0.25, glowOpacity: 0.10),
    ]

    /// Total time for all waves in a burst of `pulseCount` to sweep from center past the wing tips.
    static func burstActiveDuration(pulseCount: Int) -> TimeInterval {
        let count = max(1, pulseCount)
        if count == 1 {
            return TRANSITION_DURATION_SECONDS
        }
        return Double(count - 1) * BURST_STAGGER_SECONDS + BURST_WAVE_DURATION_SECONDS
    }

    /// Computes normalized wave centers `d ∈ [-0.22, 1.28]` for every active wave in a burst.
    /// Set `startingWaveIndex` to `1` during an initial color-sweep transition when wave 0 is rendered
    /// at the color-sweep wavefront.
    static func burstWaveCenters(
        burstElapsed: TimeInterval,
        pulseCount: Int,
        startingWaveIndex: Int = 0
    ) -> [Double] {
        let count = max(1, pulseCount)
        guard burstElapsed >= 0, startingWaveIndex < count else { return [] }

        var centers: [Double] = []
        centers.reserveCapacity(count - startingWaveIndex)
        for index in startingWaveIndex..<count {
            let localElapsed = burstElapsed - Double(index) * BURST_STAGGER_SECONDS
            guard localElapsed >= 0, localElapsed < BURST_WAVE_DURATION_SECONDS else {
                continue
            }
            let normalized = localElapsed / BURST_WAVE_DURATION_SECONDS
            let eased = 1.0 - pow(1.0 - normalized, 1.35)
            centers.append(-0.22 + eased * 1.50)
        }
        return centers
    }

    /// Computes normalized wave center position `d ∈ [-0.24, 1.32]` for cycle progress `p ∈ [0, 1)`.
    /// Sweeps cleanly from center out past both top corners with a brief calm rest between beats.
    static func waveCenter(forCycleProgress progress: Double) -> Double {
        let clamped = min(1.0, max(0.0, progress))
        guard clamped < ACTIVE_FRACTION else {
            return 2.0 // Resting off-path before next beat starts at center
        }
        let normalized = clamped / ACTIVE_FRACTION
        // Gentle ease-out so beat ignites crisply at center and glides smoothly up the sides
        let eased = 1.0 - pow(1.0 - normalized, 1.35)
        return -0.22 + eased * 1.50
    }

    /// Returns 0, 1 (merged across center), or 2 (symmetrical left & right) normalized path ranges in `0...1`.
    static func pathRanges(waveCenter: Double, halfSpan: Double) -> [ClosedRange<Double>] {
        let dStart = waveCenter - halfSpan
        let dEnd = waveCenter + halfSpan

        guard dEnd > 0.0, dStart < 1.0 else {
            return []
        }

        let clampedEnd = min(1.0, dEnd)

        // When the inner edge crosses center (dStart <= 0), merge left & right into one continuous arc
        // so the center never double-composites.
        if dStart <= 0.0 {
            let halfWidth = clampedEnd * 0.5
            let low = max(0.0, 0.5 - halfWidth)
            let high = min(1.0, 0.5 + halfWidth)
            guard high > low else { return [] }
            return [low...high]
        }

        let clampedStart = max(0.0, dStart)
        let leftLow = max(0.0, 0.5 - clampedEnd * 0.5)
        let leftHigh = max(0.0, 0.5 - clampedStart * 0.5)
        let rightLow = min(1.0, 0.5 + clampedStart * 0.5)
        let rightHigh = min(1.0, 0.5 + clampedEnd * 0.5)

        var ranges: [ClosedRange<Double>] = []
        if leftHigh > leftLow {
            ranges.append(leftLow...leftHigh)
        }
        if rightHigh > rightLow {
            ranges.append(rightLow...rightHigh)
        }
        return ranges
    }

    /// Eased wavefront position `0...1` for a category color transition sweep.
    static func transitionFront(forProgress progress: Double) -> Double {
        let clamped = min(1.0, max(0.0, progress))
        return 1.0 - pow(1.0 - clamped, 1.8)
    }

    /// Normalized `[0, 1)` progress within a repeating beat cycle.
    static func cycleProgress(elapsed: TimeInterval, period: Double) -> Double {
        guard period > 0 else { return 0 }
        let remainder = elapsed.truncatingRemainder(dividingBy: period)
        return (remainder >= 0 ? remainder : remainder + period) / period
    }

    /// Remaining seconds for an active color-transition sweep to reach the outer edge (`0` if finished).
    static func remainingTransitionDuration(
        elapsed: TimeInterval,
        transitionDuration: TimeInterval = TRANSITION_DURATION_SECONDS,
        reduceMotion: Bool = false
    ) -> TimeInterval {
        guard !reduceMotion, transitionDuration > 0 else { return 0 }
        guard elapsed >= 0, elapsed < transitionDuration else { return 0 }
        return transitionDuration - elapsed
    }

    /// Remaining seconds until any in-flight glow (transition sweep or traveling beat wave)
    /// finishes reaching the outer edge. Returns `0` during rest phases or non-animating states.
    static func remainingActiveWaveDuration(
        elapsed: TimeInterval,
        renderedCategory: PingCategory,
        transitionDuration: TimeInterval = TRANSITION_DURATION_SECONDS,
        reduceMotion: Bool = false
    ) -> TimeInterval {
        let behavior: NotchSignalBehavior = switch renderedCategory {
        case .connecting:
            .dimStatic(opacity: 0.45)
        case .paused:
            .hidden
        case .good:
            .sweepThenFade(
                holdSeconds: NotchSignalCompositor.GREEN_HOLD_SECONDS,
                fadeOutSeconds: NotchSignalCompositor.GREEN_FADE_OUT_SECONDS
            )
        case .moderate:
            .pulse(periodSeconds: renderedCategory.pulsePeriodSeconds, isUrgent: false)
        case .alert:
            .pulse(periodSeconds: renderedCategory.pulsePeriodSeconds, isUrgent: true)
        }
        return remainingActiveWaveDuration(
            elapsed: elapsed,
            behavior: behavior,
            transitionDuration: transitionDuration,
            reduceMotion: reduceMotion
        )
    }

    /// Remaining seconds until any in-flight glow (transition sweep or traveling beat wave/burst)
    /// finishes reaching the outer edge for a general compositor signal behavior.
    static func remainingActiveWaveDuration(
        elapsed: TimeInterval,
        behavior: NotchSignalBehavior,
        transitionDuration: TimeInterval = TRANSITION_DURATION_SECONDS,
        reduceMotion: Bool = false
    ) -> TimeInterval {
        guard !reduceMotion, behavior.shouldSweepOnEntry else { return 0 }

        let pulseCount = behavior.pulseCount
        let initialBurstDuration = pulseCount > 1
            ? max(transitionDuration, burstActiveDuration(pulseCount: pulseCount))
            : transitionDuration

        if elapsed >= 0, elapsed < initialBurstDuration {
            return initialBurstDuration - elapsed
        }

        guard behavior.shouldPulse else {
            return 0
        }

        let period = behavior.pulsePeriodSeconds
        if pulseCount > 1 {
            let activeDuration = burstActiveDuration(pulseCount: pulseCount)
            let effectivePeriod = max(period, activeDuration + 0.35)
            let restDuration = effectivePeriod - activeDuration
            let postEntryElapsed = max(0.0, elapsed - initialBurstDuration)
            let cycleOffset = postEntryElapsed.truncatingRemainder(dividingBy: effectivePeriod)
            guard cycleOffset >= restDuration else {
                return 0
            }
            return effectivePeriod - cycleOffset
        }

        let beatElapsed = max(0.0, elapsed - transitionDuration)
        let phaseOffset = period * ACTIVE_FRACTION
        let progress = cycleProgress(elapsed: beatElapsed + phaseOffset, period: period)
        guard progress < ACTIVE_FRACTION else {
            return 0
        }
        return (ACTIVE_FRACTION - progress) * period
    }
}

/// Partition of the notch stroke during a center-outward color transition wave.
nonisolated struct NotchColorSweep: Equatable, Sendable {
    let front: Double

    /// Centered continuous arc already painted with the incoming status color.
    var innerRange: ClosedRange<Double>? {
        let clamped = min(1.0, max(0.0, front))
        guard clamped > 0.0 else { return nil }
        let halfWidth = clamped * 0.5
        return (0.5 - halfWidth)...(0.5 + halfWidth)
    }

    /// Symmetrical outer arcs still holding the outgoing status color until the wave reaches them.
    var outerRanges: [ClosedRange<Double>] {
        let clamped = min(1.0, max(0.0, front))
        guard clamped < 1.0 else { return [] }
        let halfWidth = clamped * 0.5
        let leftEnd = max(0.0, 0.5 - halfWidth)
        let rightStart = min(1.0, 0.5 + halfWidth)

        var ranges: [ClosedRange<Double>] = []
        if leftEnd > 0.0 {
            ranges.append(0.0...leftEnd)
        }
        if rightStart < 1.0 {
            ranges.append(rightStart...1.0)
        }
        return ranges
    }
}
