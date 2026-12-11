import Foundation
import Testing
@testable import NotchPing

@Suite("Music Beat Module")
struct MusicBeatDetectorTests {
    private static func _sineWave(frequencyHz: Double, amplitude: Float, count: Int = 1024) -> [Float] {
        (0..<count).map { index in
            let phase = 2.0 * Double.pi * frequencyHz * Double(index) / MusicBeatDetector.SAMPLE_RATE
            return amplitude * Float(sin(phase))
        }
    }

    @Test("Low frequency bass maps lower on frequency gradient than high frequency treble")
    func spectralPositionSeparatesBassAndTreble() {
        var bassDetector = MusicBeatDetector()
        let bassSamples = Self._sineWave(frequencyHz: 80, amplitude: 0.4)
        var bassFrame: MusicAnalysisFrame?
        for step in 0..<8 {
            bassFrame = bassSamples.withUnsafeBufferPointer {
                bassDetector.process(samples: $0, at: Double(step) * 0.02, tuning: .DEFAULT)
            }
        }

        var trebleDetector = MusicBeatDetector()
        let trebleSamples = Self._sineWave(frequencyHz: 4200, amplitude: 0.4)
        var trebleFrame: MusicAnalysisFrame?
        for step in 0..<8 {
            trebleFrame = trebleSamples.withUnsafeBufferPointer {
                trebleDetector.process(samples: $0, at: Double(step) * 0.02, tuning: .DEFAULT)
            }
        }

        #expect(bassFrame != nil)
        #expect(trebleFrame != nil)
        #expect((bassFrame?.frequencyPosition ?? 1.0) < 0.25)
        #expect((trebleFrame?.frequencyPosition ?? 0.0) > 0.75)
    }

    @Test("Amplitude threshold gate blocks quiet audio and fires stronger beats for louder hits")
    func amplitudeGateAndScaling() {
        let tuning = MusicBeatTuning(
            cutoffHz: 150,
            threshold: 1.35,
            minLevelDB: -30,
            amplitudeGlowScale: 1.2
        )

        var detector = MusicBeatDetector()
        let quiet = Self._sineWave(frequencyHz: 80, amplitude: 0.01) // ~ -43 dBFS < -30 dBFS gate
        let quietFrame = quiet.withUnsafeBufferPointer {
            detector.process(samples: $0, at: 1.0, tuning: tuning)
        }
        #expect(quietFrame.beatAmplitude == nil)

        let mediumHit = Self._sineWave(frequencyHz: 80, amplitude: 0.12)
        let mediumFrame = mediumHit.withUnsafeBufferPointer {
            detector.process(samples: $0, at: 2.0, tuning: tuning)
        }
        #expect(mediumFrame.beatAmplitude != nil)

        // Reset average with silence before loud hit so both compare cleanly on amplitude
        var loudDetector = MusicBeatDetector()
        let loudHit = Self._sineWave(frequencyHz: 80, amplitude: 0.65)
        let loudFrame = loudHit.withUnsafeBufferPointer {
            loudDetector.process(samples: $0, at: 2.0, tuning: tuning)
        }
        #expect(loudFrame.beatAmplitude != nil)
        #expect((loudFrame.beatAmplitude ?? 0) > (mediumFrame.beatAmplitude ?? 1))
    }

    @Test("MusicBeatRGB interpolates smoothly and round-trips UserDefaults encoding")
    func rgbInterpolationAndEncoding() {
        let low = MusicBeatRGB(red: 1.0, green: 0.0, blue: 0.0)
        let high = MusicBeatRGB(red: 0.0, green: 0.0, blue: 1.0)
        let mid = MusicBeatRGB.lerp(low, high, t: 0.5)

        #expect(abs(mid.red - 0.5) < 0.001)
        #expect(abs(mid.green - 0.0) < 0.001)
        #expect(abs(mid.blue - 0.5) < 0.001)

        let decoded = MusicBeatRGB(encodedString: mid.encodedString)
        #expect(decoded != nil)
        #expect(abs((decoded?.red ?? 0) - mid.red) < 0.001)
        #expect(abs((decoded?.blue ?? 0) - mid.blue) < 0.001)
    }

    @Test("AppSettings persists music module tuning, gradient colors, and focus mode")
    @MainActor
    func persistsMusicSettings() {
        let suiteName = "dev.ircham.NotchPing.tests.music.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.musicBeatEnabled == false)
        #expect(settings.musicFocusMode == false)
        #expect(settings.isDefaultMusicSettings == true)

        settings.musicBeatEnabled = true
        settings.musicFocusMode = true
        settings.musicCutoffHz = 220
        settings.musicThreshold = 1.75
        settings.musicMinLevelDB = -32
        settings.musicAmplitudeGlowScale = 1.6
        settings.applyMusicGradientPreset(.thermal)

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.musicBeatEnabled == true)
        #expect(reloaded.musicFocusMode == true)
        #expect(abs(reloaded.musicCutoffHz - 220) < 0.01)
        #expect(abs(reloaded.musicThreshold - 1.75) < 0.001)
        #expect(abs(reloaded.musicMinLevelDB - (-32)) < 0.01)
        #expect(abs(reloaded.musicAmplitudeGlowScale - 1.6) < 0.001)
        #expect(reloaded.musicLowColor == MusicGradientPreset.thermal.lowColor)
        #expect(reloaded.musicHighColor == MusicGradientPreset.thermal.highColor)

        reloaded.resetMusicSettings()
        #expect(reloaded.isDefaultMusicSettings == true)
    }
}
