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

    @Test("Bass exceeding dB fires bass-colored pulse and treble exceeding dB fires treble-colored pulse")
    func independentBassAndTrebleDBTriggers() {
        let tuning = MusicBeatTuning(
            minLevelDB: -34,
            threshold: 1.2,
            amplitudeGlowScale: 1.2,
            bassEnabled: true,
            midEnabled: true,
            trebleEnabled: true
        )

        var bassDetector = MusicBeatDetector()
        let bassSamples = Self._sineWave(frequencyHz: 80, amplitude: 0.35)
        let bassFrame = bassSamples.withUnsafeBufferPointer {
            bassDetector.process(samples: $0, at: 1.0, tuning: tuning)
        }
        #expect(!bassFrame.triggeredBeats.isEmpty)
        let bassHit = bassFrame.triggeredBeats.first
        #expect((bassHit?.frequencyPosition ?? 1.0) < 0.25)
        #expect(bassFrame.bassLevel > bassFrame.trebleLevel)

        // Pure treble signal (no bass at all) crossing dB threshold triggers a treble pulse
        var trebleDetector = MusicBeatDetector()
        let trebleSamples = Self._sineWave(frequencyHz: 4500, amplitude: 0.35)
        let trebleFrame = trebleSamples.withUnsafeBufferPointer {
            trebleDetector.process(samples: $0, at: 1.0, tuning: tuning)
        }
        #expect(!trebleFrame.triggeredBeats.isEmpty)
        let trebleHit = trebleFrame.triggeredBeats.max(by: { $0.amplitude < $1.amplitude })
        #expect((trebleHit?.frequencyPosition ?? 0.0) > 0.70)
        #expect(trebleFrame.trebleLevel > trebleFrame.bassLevel)
    }

    @Test("Disabling Treble band suppresses treble triggers while Bass still triggers")
    func bandEnableTogglesFilterTriggers() {
        let bassOnly = MusicBeatTuning(
            minLevelDB: -34,
            threshold: 1.1,
            amplitudeGlowScale: 1.2,
            bassEnabled: true,
            midEnabled: false,
            trebleEnabled: false
        )

        var detector = MusicBeatDetector()
        let trebleSamples = Self._sineWave(frequencyHz: 5000, amplitude: 0.4)
        let trebleFrame = trebleSamples.withUnsafeBufferPointer {
            detector.process(samples: $0, at: 1.0, tuning: bassOnly)
        }
        #expect(trebleFrame.triggeredBeats.isEmpty)

        let bassSamples = Self._sineWave(frequencyHz: 80, amplitude: 0.4)
        let bassFrame = bassSamples.withUnsafeBufferPointer {
            detector.process(samples: $0, at: 2.0, tuning: bassOnly)
        }
        #expect(!bassFrame.triggeredBeats.isEmpty)
    }

    @Test("dB threshold blocks quiet audio and louder hits produce higher amplitude")
    func amplitudeGateAndScaling() {
        let tuning = MusicBeatTuning(
            minLevelDB: -30,
            threshold: 1.2,
            amplitudeGlowScale: 1.2,
            bassEnabled: true,
            midEnabled: true,
            trebleEnabled: true
        )

        var quietDetector = MusicBeatDetector()
        let quiet = Self._sineWave(frequencyHz: 80, amplitude: 0.008) // below -30 dBFS
        let quietFrame = quiet.withUnsafeBufferPointer {
            quietDetector.process(samples: $0, at: 1.0, tuning: tuning)
        }
        #expect(quietFrame.triggeredBeats.isEmpty)

        var mediumDetector = MusicBeatDetector()
        let mediumHit = Self._sineWave(frequencyHz: 80, amplitude: 0.12)
        let mediumFrame = mediumHit.withUnsafeBufferPointer {
            mediumDetector.process(samples: $0, at: 1.0, tuning: tuning)
        }
        #expect(!mediumFrame.triggeredBeats.isEmpty)

        var loudDetector = MusicBeatDetector()
        let loudHit = Self._sineWave(frequencyHz: 80, amplitude: 0.65)
        let loudFrame = loudHit.withUnsafeBufferPointer {
            loudDetector.process(samples: $0, at: 1.0, tuning: tuning)
        }
        #expect(!loudFrame.triggeredBeats.isEmpty)
        let mediumAmp = mediumFrame.triggeredBeats.map(\.amplitude).max() ?? 0
        let loudAmp = loudFrame.triggeredBeats.map(\.amplitude).max() ?? 0
        #expect(loudAmp > mediumAmp)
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

    @Test("AppSettings persists music module tuning, band toggles, gradient colors, style, and focus mode")
    @MainActor
    func persistsMusicSettings() {
        let suiteName = "dev.ircham.NotchPing.tests.music.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.musicBeatEnabled == false)
        #expect(settings.musicFocusMode == false)
        #expect(settings.musicBassEnabled == true)
        #expect(settings.musicMidEnabled == true)
        #expect(settings.musicTrebleEnabled == true)
        #expect(settings.isDefaultMusicSettings == true)

        settings.musicBeatEnabled = true
        settings.musicFocusMode = true
        settings.musicBassEnabled = true
        settings.musicMidEnabled = false
        settings.musicTrebleEnabled = true
        settings.musicThreshold = 1.65
        settings.musicMinLevelDB = -28
        settings.musicAmplitudeGlowScale = 1.6
        settings.musicPulseStyle = .spectrumZones
        settings.applyMusicGradientPreset(.thermal)

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.musicBeatEnabled == true)
        #expect(reloaded.musicFocusMode == true)
        #expect(reloaded.musicBassEnabled == true)
        #expect(reloaded.musicMidEnabled == false)
        #expect(reloaded.musicTrebleEnabled == true)
        #expect(abs(reloaded.musicThreshold - 1.65) < 0.001)
        #expect(abs(reloaded.musicMinLevelDB - (-28)) < 0.01)
        #expect(abs(reloaded.musicAmplitudeGlowScale - 1.6) < 0.001)
        #expect(reloaded.musicPulseStyle == .spectrumZones)
        #expect(reloaded.musicLowColor == MusicGradientPreset.thermal.lowColor)
        #expect(reloaded.musicHighColor == MusicGradientPreset.thermal.highColor)

        reloaded.resetMusicSettings()
        #expect(reloaded.musicMidEnabled == true)
        #expect(reloaded.musicPulseStyle == .outwardWave)
        #expect(reloaded.isDefaultMusicSettings == true)
    }
}
