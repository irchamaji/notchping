import AppKit
import CoreGraphics
import CoreMedia
import Foundation
import Observation
import OSLog
import ScreenCaptureKit

/// Screen & System Audio Recording permission state for `MusicBeatMonitor`.
nonisolated enum MusicPermissionStatus: Equatable, Sendable {
    case authorized
    case needed
}

/// A single detected (or test-triggered) musical pulse rendered along the notch.
nonisolated struct MusicBeat: Equatable, Sendable {
    let date: Date
    /// Normalized beat amplitude in `[0, 1]` driving notch glow intensity and blur radius.
    let amplitude: Double
    /// Normalized spectral position in `[0, 1]` (`0.0` = lowest bass, `1.0` = highest treble).
    let frequencyPosition: Double
}

/// A band-triggered beat event returned by `MusicBeatDetector`.
nonisolated struct MusicTriggeredBeat: Equatable, Sendable {
    let amplitude: Double
    let frequencyPosition: Double
}

/// Real-time 5-band audio analysis frame emitted by `MusicBeatDetector`.
nonisolated struct MusicAnalysisFrame: Equatable, Sendable {
    /// Peak dBFS across enabled bands (`-80...0`).
    let levelDB: Double
    /// Normalized overall amplitude in `[0, 1]` relative to the configured dB threshold.
    let amplitude: Double
    /// Normalized spectral position in `[0, 1]` (`0.0` = bass, `1.0` = treble).
    let frequencyPosition: Double
    /// Approximate dominant frequency in Hz (`60...6000`).
    let estimatedHz: Double
    /// Per-band dBFS levels (`[Low Bass, Upper Bass, Midrange, Lower Treble, Upper Treble]`).
    let bandDBs: [Double]
    /// Normalized 3-band levels in `[0, 1]` for live spectrum zone visualization.
    let bassLevel: Double
    let midLevel: Double
    let trebleLevel: Double
    /// Zero or more beats triggered by frequency bands exceeding the Y-axis dB threshold.
    let triggeredBeats: [MusicTriggeredBeat]
}

/// Live telemetry displayed in the Music module settings panel and continuous notch visualizers.
nonisolated struct MusicBeatTelemetry: Equatable, Sendable {
    var levelDB: Double = -80
    var amplitude: Double = 0
    var frequencyPosition: Double = 0
    var estimatedHz: Double = 80
    var bandDBs: [Double] = Array(repeating: -80, count: MusicBeatDetector.BAND_COUNT)
    var bassLevel: Double = 0
    var midLevel: Double = 0
    var trebleLevel: Double = 0
    var updatedAt: Date = .distantPast
    var lastBeatAmplitude: Double = 0
    var lastBeatFrequencyPosition: Double = 0

    static let IDLE = MusicBeatTelemetry()
}

/// 5-band Frequency × dB detector. Splits live system audio into Low Bass, Upper Bass, Midrange,
/// Lower Treble, and Upper Treble. Any enabled band whose dB level crosses the Y-axis threshold
/// (`minLevelDB`) and exceeds its local average fires a pulse colored by that band's frequency.
/// Not thread-safe: use from a single audio queue.
nonisolated struct MusicBeatDetector {
    static let SAMPLE_RATE: Double = 48_000
    static let BAND_COUNT = 5
    static let MIN_BAND_INTERVAL: TimeInterval = 0.22
    static let SILENCE_DB: Double = -80
    static let PEAK_REFERENCE_DB: Double = -4

    /// Normalized X-axis gradient positions for the 5 bands (Bass → Treble).
    static let BAND_POSITIONS: [Double] = [0.00, 0.22, 0.50, 0.78, 1.00]
    static let BAND_LABELS: [String] = ["Low Bass", "Bass", "Mid", "Low Treble", "Treble"]
    /// Mild perceptual tilt (+dB) so natural pink-noise treble rolloff reaches a balanced height.
    private static let _bandGainDB: [Double] = [0.0, 1.5, 3.0, 4.5, 6.0]

    // 2-pole cascaded low-pass states (12 dB/octave) for crisp band separation
    private var _lp120a: Float = 0
    private var _lp120b: Float = 0
    private var _lp350a: Float = 0
    private var _lp350b: Float = 0
    private var _lp1200a: Float = 0
    private var _lp1200b: Float = 0
    private var _lp3500a: Float = 0
    private var _lp3500b: Float = 0

    private var _bandAvgLinear: [Double] = Array(repeating: 0, count: BAND_COUNT)
    private var _bandLastTrigger: [TimeInterval] = Array(repeating: -.infinity, count: BAND_COUNT)
    private var _smoothedBandDBs: [Double] = Array(repeating: SILENCE_DB, count: BAND_COUNT)
    private var _smoothedFreqPos: Double = 0.0
    private var _smoothedBass: Double = 0.0
    private var _smoothedMid: Double = 0.0
    private var _smoothedTreble: Double = 0.0

    private static let _alpha120 = Float(1.0 - exp(-2.0 * Double.pi * 120.0 / SAMPLE_RATE))
    private static let _alpha350 = Float(1.0 - exp(-2.0 * Double.pi * 350.0 / SAMPLE_RATE))
    private static let _alpha1200 = Float(1.0 - exp(-2.0 * Double.pi * 1200.0 / SAMPLE_RATE))
    private static let _alpha3500 = Float(1.0 - exp(-2.0 * Double.pi * 3500.0 / SAMPLE_RATE))

    /// Analyzes a mono PCM chunk and triggers pulses for any enabled frequency band exceeding `minLevelDB`.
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
                bandDBs: _smoothedBandDBs,
                bassLevel: 0,
                midLevel: 0,
                trebleLevel: 0,
                triggeredBeats: []
            )
        }

        var sumSq0: Float = 0 // < 120 Hz (Low Bass)
        var sumSq1: Float = 0 // 120–350 Hz (Upper Bass)
        var sumSq2: Float = 0 // 350–1200 Hz (Midrange)
        var sumSq3: Float = 0 // 1200–3500 Hz (Lower Treble)
        var sumSq4: Float = 0 // > 3500 Hz (Upper Treble)

        for sample in samples {
            _lp120a += Self._alpha120 * (sample - _lp120a)
            _lp120b += Self._alpha120 * (_lp120a - _lp120b)

            _lp350a += Self._alpha350 * (sample - _lp350a)
            _lp350b += Self._alpha350 * (_lp350a - _lp350b)

            _lp1200a += Self._alpha1200 * (sample - _lp1200a)
            _lp1200b += Self._alpha1200 * (_lp1200a - _lp1200b)

            _lp3500a += Self._alpha3500 * (sample - _lp3500a)
            _lp3500b += Self._alpha3500 * (_lp3500a - _lp3500b)

            let b0 = _lp120b
            let b1 = _lp350b - _lp120b
            let b2 = _lp1200b - _lp350b
            let b3 = _lp3500b - _lp1200b
            let b4 = sample - _lp3500b

            sumSq0 += b0 * b0
            sumSq1 += b1 * b1
            sumSq2 += b2 * b2
            sumSq3 += b3 * b3
            sumSq4 += b4 * b4
        }

        let invCount = 1.0 / Double(samples.count)
        let rawRMS: [Double] = [
            (Double(sumSq0) * invCount).squareRoot(),
            (Double(sumSq1) * invCount).squareRoot(),
            (Double(sumSq2) * invCount).squareRoot(),
            (Double(sumSq3) * invCount).squareRoot(),
            (Double(sumSq4) * invCount).squareRoot(),
        ]

        let bandEnabled: [Bool] = [
            tuning.bassEnabled,
            tuning.bassEnabled,
            tuning.midEnabled,
            tuning.trebleEnabled,
            tuning.trebleEnabled,
        ]

        let dbSpan = max(6.0, Self.PEAK_REFERENCE_DB - tuning.minLevelDB)
        var bandDBs = Array(repeating: Self.SILENCE_DB, count: Self.BAND_COUNT)
        var weightedPosSum = 0.0
        var totalSpectralWeight = 0.0
        var peakEnabledDB = Self.SILENCE_DB

        // Track best candidate per region (0 = Bass, 1 = Mid, 2 = Treble)
        var regionBest: [(band: Int, amplitude: Double, overshootDB: Double)?] = [nil, nil, nil]

        for idx in 0..<Self.BAND_COUNT {
            let rms = rawRMS[idx]
            let compensatedDB: Double
            if rms > 0.00005 {
                compensatedDB = min(0.0, max(Self.SILENCE_DB, 20.0 * log10(rms) + Self._bandGainDB[idx]))
            } else {
                compensatedDB = Self.SILENCE_DB
            }
            bandDBs[idx] = compensatedDB
            _smoothedBandDBs[idx] = Self._smoothDB(current: _smoothedBandDBs[idx], target: compensatedDB)

            let compensatedLinear = pow(10.0, compensatedDB / 20.0)
            let prevAvg = _bandAvgLinear[idx]
            defer { _bandAvgLinear[idx] = prevAvg * 0.92 + compensatedLinear * 0.08 }

            if bandEnabled[idx] {
                if compensatedDB > peakEnabledDB {
                    peakEnabledDB = compensatedDB
                }
                if compensatedLinear > 0.0005 {
                    weightedPosSum += Self.BAND_POSITIONS[idx] * compensatedLinear
                    totalSpectralWeight += compensatedLinear
                }

                // Trigger check: band dB exceeds Y-axis threshold AND rises above local average
                let overshootDB = compensatedDB - tuning.minLevelDB
                let passesRatio = tuning.threshold <= 1.01 || compensatedLinear >= prevAvg * tuning.threshold
                if overshootDB >= 0,
                   passesRatio,
                   time - _bandLastTrigger[idx] >= Self.MIN_BAND_INTERVAL {
                    let levelNorm = min(1.0, max(0.0, overshootDB / dbSpan))
                    let ratio = prevAvg > 0.0001 ? (compensatedLinear / prevAvg) : 2.0
                    let punch = min(1.0, max(0.0, (ratio - 1.0) / 1.6))
                    let amplitude = min(1.0, max(0.22, levelNorm * 0.72 + punch * 0.28))

                    let region = idx <= 1 ? 0 : (idx == 2 ? 1 : 2)
                    if let existing = regionBest[region] {
                        if overshootDB > existing.overshootDB {
                            regionBest[region] = (idx, amplitude, overshootDB)
                        }
                    } else {
                        regionBest[region] = (idx, amplitude, overshootDB)
                    }
                }
            }
        }

        if totalSpectralWeight > 0.0005 {
            let centroid = weightedPosSum / totalSpectralWeight
            _smoothedFreqPos = _smoothedFreqPos * 0.55 + centroid * 0.45
        }

        // Collect triggered beats from each region (Bass, Mid, Treble)
        var triggeredBeats: [MusicTriggeredBeat] = []
        for candidate in regionBest {
            guard let hit = candidate else { continue }
            _bandLastTrigger[hit.band] = time
            triggeredBeats.append(
                MusicTriggeredBeat(
                    amplitude: hit.amplitude,
                    frequencyPosition: Self.BAND_POSITIONS[hit.band]
                )
            )
        }

        // If a band triggered, snap dominant frequency color toward the strongest hit
        if let strongestHit = triggeredBeats.max(by: { $0.amplitude < $1.amplitude }) {
            _smoothedFreqPos = _smoothedFreqPos * 0.35 + strongestHit.frequencyPosition * 0.65
        }

        let normalizedPeak = min(1.0, max(0.0, (peakEnabledDB - tuning.minLevelDB) / dbSpan))
        let rawBass = Self._normalizedLevel(db: max(bandDBs[0], bandDBs[1]), minLevelDB: tuning.minLevelDB, dbSpan: dbSpan)
        let rawMid = Self._normalizedLevel(db: bandDBs[2], minLevelDB: tuning.minLevelDB, dbSpan: dbSpan)
        let rawTreble = Self._normalizedLevel(db: max(bandDBs[3], bandDBs[4]), minLevelDB: tuning.minLevelDB, dbSpan: dbSpan)

        _smoothedBass = Self._smoothEnvelope(current: _smoothedBass, target: tuning.bassEnabled ? rawBass : 0)
        _smoothedMid = Self._smoothEnvelope(current: _smoothedMid, target: tuning.midEnabled ? rawMid : 0)
        _smoothedTreble = Self._smoothEnvelope(current: _smoothedTreble, target: tuning.trebleEnabled ? rawTreble : 0)

        return MusicAnalysisFrame(
            levelDB: peakEnabledDB,
            amplitude: normalizedPeak,
            frequencyPosition: _smoothedFreqPos,
            estimatedHz: Self.estimatedHz(forPosition: _smoothedFreqPos),
            bandDBs: _smoothedBandDBs,
            bassLevel: _smoothedBass,
            midLevel: _smoothedMid,
            trebleLevel: _smoothedTreble,
            triggeredBeats: triggeredBeats
        )
    }

    private static func _normalizedLevel(db: Double, minLevelDB: Double, dbSpan: Double) -> Double {
        min(1.0, max(0.0, (db - minLevelDB) / dbSpan))
    }

    private static func _smoothEnvelope(current: Double, target: Double) -> Double {
        let factor = target > current ? 0.68 : 0.25
        return current + (target - current) * factor
    }

    private static func _smoothDB(current: Double, target: Double) -> Double {
        let factor = target > current ? 0.72 : 0.28
        return current + (target - current) * factor
    }

    /// Maps normalized `[0, 1]` spectral position back to an approximate Hz value (`60...6000 Hz`).
    static func estimatedHz(forPosition position: Double) -> Double {
        let clamped = min(1.0, max(0.0, position))
        return 60.0 * pow(100.0, clamped)
    }
}

/// Receives system-audio buffers from ScreenCaptureKit and runs 5-band dB analysis off the main actor.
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
        let shouldPublishTelemetry = (time - _lastTelemetryTime) >= 0.025
        if shouldPublishTelemetry {
            _lastTelemetryTime = time
        }
        if !frame.triggeredBeats.isEmpty || shouldPublishTelemetry {
            _onFrame(frame, shouldPublishTelemetry)
        }
    }
}

/// Captures system audio output (whatever music is playing) and publishes band-triggered pulses for the notch.
/// Requires the "Screen & System Audio Recording" permission; nothing is recorded or stored.
@Observable
final class MusicBeatMonitor {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "MusicBeatMonitor")
    static let BEAT_LIFETIME: TimeInterval = 0.8

    private(set) var isRunning = false
    private(set) var permissionStatus: MusicPermissionStatus = CGPreflightScreenCaptureAccess() ? .authorized : .needed
    private(set) var errorMessage: String?
    /// Recent beats still visible on the notch (newest last).
    private(set) var recentBeats: [MusicBeat] = []
    /// Live 5-band dB & spectral telemetry for the Music settings panel and continuous styles.
    private(set) var telemetry: MusicBeatTelemetry = .IDLE

    @ObservationIgnored let tuningLock = OSAllocatedUnfairLock(initialState: MusicBeatTuning.DEFAULT)
    @ObservationIgnored private var _stream: SCStream?
    @ObservationIgnored private var _output: MusicBeatAudioOutput?
    @ObservationIgnored private var _startTask: Task<Void, Never>?
    @ObservationIgnored private var _generation = 0
    @ObservationIgnored private var _activeObserver: NSObjectProtocol?
    @ObservationIgnored private var _wantsRunning = false

    func updateTuning(_ tuning: MusicBeatTuning) {
        tuningLock.withLock { $0 = tuning }
    }

    func setEnabled(_ enabled: Bool, promptIfNeeded: Bool = true) {
        _wantsRunning = enabled
        if enabled {
            start(promptIfNeeded: promptIfNeeded)
        } else {
            stop()
        }
    }

    /// Re-checks system audio recording permission without prompting. If already granted and
    /// Music Beat is enabled, starts capture automatically.
    @discardableResult
    func refreshPermissionAndResumeIfNeeded() -> Bool {
        let granted = CGPreflightScreenCaptureAccess()
        permissionStatus = granted ? .authorized : .needed
        if granted {
            errorMessage = nil
            if _wantsRunning && !isRunning && _startTask == nil {
                start(promptIfNeeded: false)
            }
        }
        return granted
    }

    /// Explicitly requests macOS Screen & System Audio Recording permission (only when user asks).
    func requestPermission() {
        if CGPreflightScreenCaptureAccess() {
            permissionStatus = .authorized
            errorMessage = nil
            if _wantsRunning { start(promptIfNeeded: false) }
            return
        }
        let granted = CGRequestScreenCaptureAccess()
        permissionStatus = granted ? .authorized : .needed
        if granted {
            errorMessage = nil
            if _wantsRunning { start(promptIfNeeded: false) }
        } else {
            errorMessage = "Allow NotchPing in System Settings › Privacy & Security › Screen & System Audio Recording."
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Fires a synthetic beat onto the notch so the user can preview frequency color & amplitude glow.
    func triggerTestBeat(amplitude: Double, frequencyPosition: Double) {
        let now = Date()
        let clampedAmp = min(1.0, max(0.05, amplitude))
        let clampedFreq = min(1.0, max(0.0, frequencyPosition))
        var beats = recentBeats.filter { now.timeIntervalSince($0.date) < Self.BEAT_LIFETIME }
        beats.append(MusicBeat(date: now, amplitude: clampedAmp, frequencyPosition: clampedFreq))
        recentBeats = beats

        let simulatedDB = -55.0 + clampedAmp * 45.0
        var bandDBs = Array(repeating: -68.0, count: MusicBeatDetector.BAND_COUNT)
        for idx in 0..<MusicBeatDetector.BAND_COUNT {
            let dist = abs(MusicBeatDetector.BAND_POSITIONS[idx] - clampedFreq)
            let falloff = max(0.0, 1.0 - dist * 2.2)
            bandDBs[idx] = -68.0 + (simulatedDB + 68.0) * falloff
        }

        telemetry.levelDB = simulatedDB
        telemetry.amplitude = clampedAmp
        telemetry.frequencyPosition = clampedFreq
        telemetry.estimatedHz = MusicBeatDetector.estimatedHz(forPosition: clampedFreq)
        telemetry.bandDBs = bandDBs
        telemetry.bassLevel = clampedAmp * max(0.0, 1.0 - clampedFreq * 1.6)
        telemetry.midLevel = clampedAmp * max(0.0, 1.0 - abs(clampedFreq - 0.5) * 2.2)
        telemetry.trebleLevel = clampedAmp * max(0.0, (clampedFreq - 0.35) * 1.6)
        telemetry.updatedAt = now
        telemetry.lastBeatAmplitude = clampedAmp
        telemetry.lastBeatFrequencyPosition = clampedFreq
    }

    func start(promptIfNeeded: Bool = false) {
        _wantsRunning = true
        _installActiveObserverIfNeeded()
        guard _startTask == nil, _stream == nil else { return }

        // Pre-check existing permission before touching ScreenCaptureKit:
        // - If already authorized, start immediately with zero prompt.
        // - If not authorized, only prompt when explicitly requested by user action.
        let alreadyAuthorized = CGPreflightScreenCaptureAccess()
        if !alreadyAuthorized {
            if promptIfNeeded {
                let grantedNow = CGRequestScreenCaptureAccess()
                if !grantedNow {
                    permissionStatus = .needed
                    errorMessage = "Allow NotchPing in System Settings › Privacy & Security › Screen & System Audio Recording."
                    isRunning = false
                    return
                }
            } else {
                permissionStatus = .needed
                errorMessage = "Allow NotchPing in System Settings › Privacy & Security › Screen & System Audio Recording."
                isRunning = false
                return
            }
        }

        permissionStatus = .authorized
        errorMessage = nil
        _generation &+= 1
        let generation = _generation
        _startTask = Task { [weak self] in
            await self?._startCapture(generation: generation)
        }
    }

    func stop() {
        _wantsRunning = false
        _removeActiveObserver()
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

    private func _installActiveObserverIfNeeded() {
        guard _activeObserver == nil else { return }
        _activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshPermissionAndResumeIfNeeded()
            }
        }
    }

    private func _removeActiveObserver() {
        if let observer = _activeObserver {
            NotificationCenter.default.removeObserver(observer)
            _activeObserver = nil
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
            if !CGPreflightScreenCaptureAccess() {
                permissionStatus = .needed
            }
            errorMessage = "Allow NotchPing in System Settings › Privacy & Security › Screen & System Audio Recording, then click Check Again."
            isRunning = false
        }
    }

    private func _handleFrame(_ frame: MusicAnalysisFrame, updateTelemetry: Bool) {
        guard isRunning else { return }
        let now = Date()
        if updateTelemetry {
            telemetry.levelDB = frame.levelDB
            telemetry.amplitude = frame.amplitude
            telemetry.frequencyPosition = frame.frequencyPosition
            telemetry.estimatedHz = frame.estimatedHz
            telemetry.bandDBs = frame.bandDBs
            telemetry.bassLevel = frame.bassLevel
            telemetry.midLevel = frame.midLevel
            telemetry.trebleLevel = frame.trebleLevel
            telemetry.updatedAt = now
        }
        if !frame.triggeredBeats.isEmpty {
            var beats = recentBeats.filter { now.timeIntervalSince($0.date) < Self.BEAT_LIFETIME }
            for hit in frame.triggeredBeats {
                beats.append(
                    MusicBeat(
                        date: now,
                        amplitude: hit.amplitude,
                        frequencyPosition: hit.frequencyPosition
                    )
                )
            }
            recentBeats = beats
            if let strongest = frame.triggeredBeats.max(by: { $0.amplitude < $1.amplitude }) {
                telemetry.lastBeatAmplitude = strongest.amplitude
                telemetry.lastBeatFrequencyPosition = strongest.frequencyPosition
            }
        }
    }

    private enum MusicBeatError: Error {
        case noDisplay
    }
}
