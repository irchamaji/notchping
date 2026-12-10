import Testing
@testable import NotchPing

@Suite("Notch Beat Wave")
struct NotchBeatWaveTests {
    @Test("Merges left and right into one continuous centered arc at wave origin")
    func centeredArcMergesAcrossOrigin() {
        let ranges = NotchBeatWave.pathRanges(waveCenter: 0.0, halfSpan: 0.1)
        #expect(ranges.count == 1)
        #expect(abs(ranges[0].lowerBound - 0.45) < 1e-9)
        #expect(abs(ranges[0].upperBound - 0.55) < 1e-9)
    }

    @Test("Splits into two symmetrical arcs once wave leaves center")
    func splitsSymmetricallyOutward() {
        let ranges = NotchBeatWave.pathRanges(waveCenter: 0.5, halfSpan: 0.1)
        #expect(ranges.count == 2)

        let left = ranges[0]
        let right = ranges[1]
        #expect(abs(left.lowerBound - 0.20) < 1e-9)
        #expect(abs(left.upperBound - 0.30) < 1e-9)
        #expect(abs(right.lowerBound - 0.70) < 1e-9)
        #expect(abs(right.upperBound - 0.80) < 1e-9)

        // Exact mirror symmetry around 0.5
        #expect(abs((0.5 - left.upperBound) - (right.lowerBound - 0.5)) < 1e-9)
        #expect(abs((0.5 - left.lowerBound) - (right.upperBound - 0.5)) < 1e-9)
    }

    @Test("Clamps cleanly at outer tips and returns empty when off-path")
    func edgeClampingAndRestPhase() {
        let nearEdge = NotchBeatWave.pathRanges(waveCenter: 0.95, halfSpan: 0.1)
        #expect(nearEdge.count == 2)
        #expect(nearEdge[0].lowerBound == 0.0)
        #expect(nearEdge[1].upperBound == 1.0)

        let offPath = NotchBeatWave.pathRanges(waveCenter: 1.5, halfSpan: 0.1)
        #expect(offPath.isEmpty)

        // Resting tail of cycle keeps beat off-path
        let restCenter = NotchBeatWave.waveCenter(forCycleProgress: 0.95)
        #expect(NotchBeatWave.pathRanges(waveCenter: restCenter, halfSpan: 0.24).isEmpty)
    }

    @Test("Color sweep partitions inner new color and outer old color symmetrically")
    func colorSweepPartitionsSymmetrically() {
        let start = NotchColorSweep(front: 0.0)
        #expect(start.innerRange == nil)
        #expect(start.outerRanges == [0.0...0.5, 0.5...1.0])

        let mid = NotchColorSweep(front: 0.5)
        #expect(mid.innerRange == 0.25...0.75)
        #expect(mid.outerRanges == [0.0...0.25, 0.75...1.0])

        let end = NotchColorSweep(front: 1.0)
        #expect(end.innerRange == 0.0...1.0)
        #expect(end.outerRanges.isEmpty)
    }

    @Test("Waits for in-flight transition sweep to reach outer edge before starting next color")
    func remainingDurationDuringTransitionSweep() {
        let remaining = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: 0.30,
            renderedCategory: .alert
        )
        #expect(abs(remaining - (NotchBeatWave.TRANSITION_DURATION_SECONDS - 0.30)) < 1e-9)

        let greenMidSweep = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: 0.50,
            renderedCategory: .good
        )
        #expect(abs(greenMidSweep - (NotchBeatWave.TRANSITION_DURATION_SECONDS - 0.50)) < 1e-9)

        let reduceMotionRemaining = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: 0.30,
            renderedCategory: .alert,
            reduceMotion: true
        )
        #expect(reduceMotionRemaining == 0.0)
    }

    @Test("Waits for in-flight beat wave to clear outer edge and starts immediately during rest")
    func remainingDurationDuringBeatAndRest() {
        let period = PingCategory.alert.pulsePeriodSeconds // 1.7s
        let restDuration = period * (1.0 - NotchBeatWave.ACTIVE_FRACTION)

        // Immediately after transition sweep finishes, beat is in its calm rest window -> 0 wait
        let inInitialRest = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: NotchBeatWave.TRANSITION_DURATION_SECONDS + restDuration * 0.5,
            renderedCategory: .alert
        )
        #expect(inInitialRest == 0.0)

        // Mid-way through an active red beat wave (0.40s into the active travel) -> finishes at activeFraction * period
        let activeElapsed = 0.40
        let midBeat = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: NotchBeatWave.TRANSITION_DURATION_SECONDS + restDuration + activeElapsed,
            renderedCategory: .alert
        )
        let expectedRemaining = NotchBeatWave.ACTIVE_FRACTION * period - activeElapsed
        #expect(abs(midBeat - expectedRemaining) < 1e-9)

        // Non-pulsing categories after sweep finishes have 0 remaining wave duration
        let greenHolding = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: NotchBeatWave.TRANSITION_DURATION_SECONDS + 0.5,
            renderedCategory: .good
        )
        #expect(greenHolding == 0.0)
        #expect(NotchBeatWave.remainingActiveWaveDuration(elapsed: 0.2, renderedCategory: .connecting) == 0.0)
        #expect(NotchBeatWave.remainingActiveWaveDuration(elapsed: 0.2, renderedCategory: .paused) == 0.0)
    }

    @Test("Emits 2 tightly spaced waves simultaneously in a double-wave burst")
    func doubleWaveBurstSpacingAndLifecycle() {
        let totalDuration = NotchBeatWave.burstActiveDuration(pulseCount: 2)
        #expect(totalDuration > NotchBeatWave.TRANSITION_DURATION_SECONDS)

        // At t = 0.35s, both waves are simultaneously traveling outward in strict order
        let midBurst = NotchBeatWave.burstWaveCenters(burstElapsed: 0.35, pulseCount: 2)
        #expect(midBurst.count == 2)
        #expect(midBurst[0] > midBurst[1])

        // Skipping wave 0 yields trailing wave 1
        let trailingOnly = NotchBeatWave.burstWaveCenters(
            burstElapsed: 0.35,
            pulseCount: 2,
            startingWaveIndex: 1
        )
        #expect(trailingOnly.count == 1)

        // After total burst duration, all waves have cleared the path
        #expect(NotchBeatWave.burstWaveCenters(burstElapsed: totalDuration + 0.05, pulseCount: 2).isEmpty)

        // Remaining active wave duration waits for both waves during entry burst, then 0 during rest
        let burstBehavior = NotchSignalBehavior.pulse(periodSeconds: 1.75, isUrgent: true, pulseCount: 2)
        let duringEntry = NotchBeatWave.remainingActiveWaveDuration(elapsed: 0.35, behavior: burstBehavior)
        #expect(abs(duringEntry - (totalDuration - 0.35)) < 1e-9)

        let duringRest = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: totalDuration + 0.30,
            behavior: burstBehavior
        )
        #expect(duringRest == 0.0)
    }

    @Test("Inward slow burst waves travel from outer wing tips toward notch center")
    func inwardSlowBurstDirectionAndGlowPulse() {
        let inwardCenters = NotchBeatWave.burstWaveCenters(
            burstElapsed: 0.45,
            pulseCount: 3,
            direction: .inward,
            staggerSeconds: NotchBeatWave.SLOW_BURST_STAGGER_SECONDS,
            waveDurationSeconds: NotchBeatWave.SLOW_BURST_WAVE_DURATION_SECONDS
        )
        #expect(inwardCenters.count == 2)
        // Wave 0 started earlier so it has traveled closer to center (smaller d) than wave 1
        #expect(inwardCenters[0] < inwardCenters[1])

        // Inward color sweep paints outer wings first and leaves center for outgoing
        let inwardSweep = NotchColorSweep(front: 0.5, direction: .inward)
        #expect(inwardSweep.incomingRanges == [0.0...0.25, 0.75...1.0])
        #expect(inwardSweep.outgoingRanges == [0.25...0.75])

        // Full-stroke glow pulse smoothly oscillates in [0, 1]
        #expect(abs(NotchBeatWave.glowPulseFactor(elapsed: 0.0, period: 2.0) - 0.0) < 1e-9)
        #expect(abs(NotchBeatWave.glowPulseFactor(elapsed: 1.0, period: 2.0) - 1.0) < 1e-9)
        #expect(abs(NotchBeatWave.glowPulseFactor(elapsed: 2.0, period: 2.0) - 0.0) < 1e-9)
    }
}
