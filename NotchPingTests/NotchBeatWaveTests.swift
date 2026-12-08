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
}
