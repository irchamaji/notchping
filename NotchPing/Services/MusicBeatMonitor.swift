import CoreMedia
import Foundation
import Observation
import OSLog
import ScreenCaptureKit

/// A single detected (or test-triggered) musical beat rendered as an outward wave on the notch.
nonisolated struct MusicBeat: Equatable, Sendable {
    let date: Date
    /// Normalized beat amplitude in `[0, 1]` driving notch glow intensity and blur radius.
    let amplitude: Double
    /// Normalized spectral position in `[0, 1]` (`0.0` = lowest bass, `1.0` = highest treble).
    let frequencyPosition: Double
}

/// Real-time audio analysis frame emitted by `MusicBeatDetector`.
nonisolated struct MusicAnalysisFrame: Equatable, Sendable {
    /// Current bass-band RMS level in dBFS (`-80...0`).
    let levelDB: Double
    /// Normalized amplitude in `[0, 1]` relative to the configured amplitude gate.
    let amplitude: Double
    /// Normalized spectral position in `[0, 1]` (`0.0` = bass, `1.0` = treble).
    let frequencyPosition: Double
    /// Approximate dominant frequency in Hz (`60...6000`).
    let estimatedHz: Double
    /// Non-nil when a beat onset fired on this chunk.
    let beatAmplitude: Double?
}

/// Live telemetry displayed in the Music module settings panel.
nonisolated struct MusicBeatTelemetry: Equatable, Sendable {
    var levelDB: Double = -80
    var amplitude: Double = 0
    var frequencyPosition: Double = 0
    var estimatedHz: Double = 80
    var lastBeatAmplitude: Double = 0
    var lastBeatFrequencyPosition: Double = 0

    static let IDLE = MusicBeatTelemetry()
}

/// Multi-band energy & onset detector. Uses a tunable low-pass filter for beat onset detection
/// and a 5-band crossover to estimate spectral frequency position (bass → treble) for color mapping.
/// Not thread-safe: use from a single audio queue.
nonisolated struct MusicBeatDetector {
    static let SAMPLE_RATE: Double = 48_000
    static let MIN_BEAT_INTERVAL: TimeInterval = 0.22
    static let SILENCE_DB: Double = -80
    static let PEAK_REFERENCE_DB: Double = -6

    private var _triggerLowPass: Float = 0
    private var _lp120: Float = 0
    private var _lp350: Float = 0
    private var _lp1000: Float = 0
    private var _lp3000: Float = 0

    private var _averageEnergy: Float = 0
    private var _smoothedFreqPos: Double = 0.0
    private var _lastBeatTime: TimeInterval = -.infinity

    private static let _alpha120 = Float(1.0 - exp(-2.0 * Double.pi * 120.0 / SAMPLE_RATE))
    private static let _alpha350 = Float(1.0 - exp(-2.0 * Double.pi * 350.0 / SAMPLE_RATE))
    private static let _alpha1000 = Float(1.0 - exp(-2.0 * Double.pi * 1000.0 / SAMPLE_RATE))
    private static let _alpha3000 = Float(1.0 - exp(-2.0 * Double.pi * 3000.0 / SAMPLE_RATE))

    /// Analyzes a mono PCM chunk and returns real-time telemetry plus an optional beat onset.
    mutating func process(
        samples: UnsafeBufferPointer<Float>,
        at time: TimeInterval,
        tuning: MusicBeatTuning
    ) -> MusicAnalysisFrame {
        guard !samples.isEmpty else {
            return MusicAnalysisFrame(
                levelDB: Self.SILENCE_DB,
                amplitude: 0,
                frequencyPosition: _smoothedFreqPos,
                estimatedHz: Self.estimatedHz(forPosition: _smoothedFreqPos),
                beatAmplitude: nil
            )
        }

        let triggerAlpha = Float(1.0 - exp(-2.0 * Double.pi * tuning.cutoffHz / Self.SAMPLE_RATE))

        var triggerSumSq: Float = 0
        var band0SumSq: Float = 0 // < 120 Hz (Sub-bass / kick)
        var band1SumSq: Float = 0 // 120–350 Hz (Bass / punch)
        var band2SumSq: Float = 0 // 350–1000 Hz (Low-mid)
        var band3SumSq: Float = 0 // 1000–3000 Hz (High-mid / vocal / snare)
        var band4SumSq: Float = 0 // > 3000 Hz (Treble / hi-hat / synth)

        for sample in samples {
            _triggerLowPass += triggerAlpha * (sample - _triggerLowPass)
            triggerSumSq += _triggerLowPass * _triggerLowPass

            _lp120 += Self._alpha120 * (sample - _lp120)
            _lp350 += Self._alpha350 * (sample - _lp350)
            _lp1000 += Self._alpha1000 * (sample - _lp1000)
            _lp3000 += Self._alpha3000 * (sample - _lp3000)

            let b0 = _lp120
            let b1 = _lp350 - _lp120
            let b2 = _lp1000 - _lp350
            let b3 = _lp3000 - _lp1000
            let b4 = sample - _lp3000

            band0SumSq += b0 * b0
            band1SumSq += b1 * b1
            band2SumSq += b2 * b2
            band3SumSq += b3 * b3
            band4SumSq += b4 * b4
        }

        let invCount = 1.0 / Float(samples.count)
        let triggerEnergy = (triggerSumSq * invCount).squareRoot()
        let e0 = (band0SumSq * invCount).squareRoot()
        let e1 = (band1SumSq * invCount).squareRoot()
        let e2 = (band2SumSq * invCount).squareRoot()
        let e3 = (band3SumSq * invCount).squareRoot()
        let e4 = (band4SumSq * invCount).squareRoot()

        // Spectral centroid across the 5 logarithmic bands (with slight treble compensation
        // because music naturally rolls off at higher frequencies).
        let totalSpectral = Double(e0) + Double(e1) + Double(e2) * 1.15 + Double(e3) * 1.35 + Double(e4) * 1.65
        if totalSpectral > 0.0005 {
            let weighted = (
                0.00 * Double(e0)
                + 0.25 * Double(e1)
                + 0.50 * Double(e2) * 1.15
                + 0.75 * Double(e3) * 1.35
                + 1.00 * Double(e4) * 1.65
            ) / totalSpectral
            _smoothedFreqPos = _smoothedFreqPos * 0.55 + weighted * 0.45
        }

        let levelDB: Double = triggerEnergy > 0.0001
            ? max(Self.SILENCE_DB, 20.0 * log10(Double(triggerEnergy)))
            : Self.SILENCE_DB

        // Map loudness in dBFS from [minLevelDB, -6 dBFS] into [0, 1]
        let dbSpan = max(6.0, Self.PEAK_REFERENCE_DB - tuning.minLevelDB)
        let normalizedLevel = min(1.0, max(0.0, (levelDB - tuning.minLevelDB) / dbSpan))

        defer { _averageEnergy = _averageEnergy * 0.94 + triggerEnergy * 0.06 }

        var beatAmplitude: Double?
        if triggerEnergy > tuning.minLevelLinear,
           triggerEnergy > _averageEnergy * Float(tuning.threshold),
           time - _lastBeatTime >= Self.MIN_BEAT_INTERVAL {
            _lastBeatTime = time
            let ratio = Double(triggerEnergy / max(_averageEnergy, 0.0001))
            let punch = min(1.0, max(0.0, (ratio - 1.0) / 1.8))
            // Combine loudness (65%) and transient punch (35%) so louder hits visibly glow stronger.
            beatAmplitude = min(1.0, max(0.2, normalizedLevel * 0.65 + punch * 0.35))
        }

        return MusicAnalysisFrame(
            levelDB: levelDB,
            amplitude: normalizedLevel,
            frequencyPosition: _smoothedFreqPos,
            estimatedHz: Self.estimatedHz(forPosition: _smoothedFreqPos),
            beatAmplitude: beatAmplitude
        )
    }

    /// Maps normalized `[0, 1]` spectral position back to an approximate Hz value (`60...6000 Hz`).
    static func estimatedHz(forPosition position: Double) -> Double {
        let clamped = min(1.0, max(0.0, position))
        return 60.0 * pow(100.0, clamped)
    }
}

/// Receives system-audio buffers from ScreenCaptureKit and runs beat/spectrum analysis off the main actor.
nonisolated final class MusicBeatAudioOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    private var _detector = MusicBeatDetector()
    private var _lastTelemetryTime: TimeInterval = -.infinity
    private let _onFrame: @Sendable (MusicAnalysisFrame, Bool) -> Void
    private let _tuning: OSAllocatedUnfairLock<MusicBeatTuning>

    init(
        tuning: OSAllocatedUnfairLock<MusicBeatTuning>,
        onFrame: @escaping @Sendable (MusicAnalysisFrame, Bool) -> Void
    ) {
        self._tuning = tuning
        self._onFrame = onFrame
        super.init()
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .audio, sampleBuffer.isValid else { return }
        let time = CMTimeGetSeconds(sampleBuffer.presentationTimeStamp)

        var mono: [Float] = []
        try? sampleBuffer.withAudioBufferList { list, _ in
            for buffer in list {
                guard let data = buffer.mData else { continue }
                let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count)
                if mono.isEmpty {
                    mono = Array(samples)
                } else {
                    for index in 0..<min(mono.count, count) {
                        mono[index] = (mono[index] + samples[index]) * 0.5
                    }
                }
            }
        }
        guard !mono.isEmpty else { return }

        let tuning = _tuning.withLock { $0 }
        let frame = mono.withUnsafeBufferPointer { _detector.process(samples: $0, at: time, tuning: tuning) }
        let shouldPublishTelemetry = (time - _lastTelemetryTime) >= 0.05
        if shouldPublishTelemetry {
            _lastTelemetryTime = time
        }
        if frame.beatAmplitude != nil || shouldPublishTelemetry {
            _onFrame(frame, shouldPublishTelemetry)
        }
    }
}

/// Captures system audio output (whatever music is playing) and publishes beat & frequency events for the notch.
/// Requires the "Screen & System Audio Recording" permission; nothing is recorded or stored.
@Observable
final class MusicBeatMonitor {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "MusicBeatMonitor")
    static let BEAT_LIFETIME: TimeInterval = 0.8

    private(set) var isRunning = false
    private(set) var errorMessage: String?
    /// Recent beats still visible on the notch (newest last).
    private(set) var recentBeats: [MusicBeat] = []
    /// Live audio level & spectral telemetry for the Music settings panel.
    private(set) var telemetry: MusicBeatTelemetry = .IDLE

    @ObservationIgnored let tuningLock = OSAllocatedUnfairLock(initialState: MusicBeatTuning.DEFAULT)
    @ObservationIgnored private var _stream: SCStream?
    @ObservationIgnored private var _output: MusicBeatAudioOutput?
    @ObservationIgnored private var _startTask: Task<Void, Never>?
    @ObservationIgnored private var _generation = 0

    func updateTuning(_ tuning: MusicBeatTuning) {
        tuningLock.withLock { $0 = tuning }
    }

    func setEnabled(_ enabled: Bool) {
        if enabled { start() } else { stop() }
    }

    /// Fires a synthetic beat onto the notch so the user can preview frequency color & amplitude glow.
    func triggerTestBeat(amplitude: Double, frequencyPosition: Double) {
        let now = Date()
        let clampedAmp = min(1.0, max(0.05, amplitude))
        let clampedFreq = min(1.0, max(0.0, frequencyPosition))
        var beats = recentBeats.filter { now.timeIntervalSince($0.date) < Self.BEAT_LIFETIME }
        beats.append(MusicBeat(date: now, amplitude: clampedAmp, frequencyPosition: clampedFreq))
        recentBeats = beats

        telemetry.amplitude = clampedAmp
        telemetry.frequencyPosition = clampedFreq
        telemetry.estimatedHz = MusicBeatDetector.estimatedHz(forPosition: clampedFreq)
        telemetry.lastBeatAmplitude = clampedAmp
        telemetry.lastBeatFrequencyPosition = clampedFreq
    }

    func start() {
        guard _startTask == nil, _stream == nil else { return }
        errorMessage = nil
        _generation &+= 1
        let generation = _generation
        _startTask = Task { [weak self] in
            await self?._startCapture(generation: generation)
        }
    }

    func stop() {
        _generation &+= 1
        _startTask?.cancel()
        _startTask = nil
        let stream = _stream
        _stream = nil
        _output = nil
        isRunning = false
        recentBeats = []
        telemetry = .IDLE
        if let stream {
            Task { try? await stream.stopCapture() }
        }
    }

    private func _startCapture(generation: Int) async {
        defer {
            if generation == _generation { _startTask = nil }
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else {
                throw MusicBeatError.noDisplay
            }

            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = Int(MusicBeatDetector.SAMPLE_RATE)
            config.channelCount = 2
            config.width = 2
            config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

            let filter = SCContentFilter(display: display, excludingWindows: [])
            let output = MusicBeatAudioOutput(tuning: tuningLock) { [weak self] frame, updateTelemetry in
                Task { @MainActor in
                    self?._handleFrame(frame, updateTelemetry: updateTelemetry)
                }
            }
            let stream = SCStream(filter: filter, configuration: config, delegate: nil)
            let queue = DispatchQueue(label: "dev.ircham.NotchPing.musicBeat", qos: .userInteractive)
            try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: queue)
            try await stream.startCapture()

            guard generation == _generation else {
                try? await stream.stopCapture()
                return
            }
            _stream = stream
            _output = output
            isRunning = true
        } catch {
            guard generation == _generation else { return }
            Self._logger.error("Music beat capture failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = "Allow NotchPing in System Settings › Privacy & Security › Screen & System Audio Recording, then toggle again."
            isRunning = false
        }
    }

    private func _handleFrame(_ frame: MusicAnalysisFrame, updateTelemetry: Bool) {
        guard isRunning else { return }
        if updateTelemetry {
            telemetry.levelDB = frame.levelDB
            telemetry.amplitude = frame.amplitude
            telemetry.frequencyPosition = frame.frequencyPosition
            telemetry.estimatedHz = frame.estimatedHz
        }
        if let beatAmplitude = frame.beatAmplitude {
            let now = Date()
            var beats = recentBeats.filter { now.timeIntervalSince($0.date) < Self.BEAT_LIFETIME }
            beats.append(
                MusicBeat(
                    date: now,
                    amplitude: beatAmplitude,
                    frequencyPosition: frame.frequencyPosition
                )
            )
            recentBeats = beats
            telemetry.lastBeatAmplitude = beatAmplitude
            telemetry.lastBeatFrequencyPosition = frame.frequencyPosition
        }
    }

    private enum MusicBeatError: Error {
        case noDisplay
    }
}
