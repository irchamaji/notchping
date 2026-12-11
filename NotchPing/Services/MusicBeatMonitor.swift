import CoreMedia
import Foundation
import Observation
import OSLog
import ScreenCaptureKit

/// A single detected beat, used by the notch overlay to draw a short wave.
struct MusicBeat: Equatable, Sendable {
    let date: Date
    /// Normalized strength in `[0, 1]`.
    let strength: Double
}

/// Low-frequency energy beat detector. Fed mono-mixed PCM chunks, emits a strength when the
/// bass energy jumps above its recent running average. Not thread-safe: use from one queue.
nonisolated struct MusicBeatDetector {
    static let SAMPLE_RATE: Double = 48_000
    static let LOW_PASS_CUTOFF_HZ: Double = 150
    static let MIN_BEAT_INTERVAL: TimeInterval = 0.24
    static let ENERGY_FLOOR: Float = 0.012
    static let SENSITIVITY: Float = 1.45

    private var _lowPassState: Float = 0
    private var _averageEnergy: Float = 0
    private var _lastBeatTime: TimeInterval = -.infinity
    private let _alpha: Float = {
        Float(1.0 - exp(-2.0 * Double.pi * LOW_PASS_CUTOFF_HZ / SAMPLE_RATE))
    }()

    /// Returns a beat strength in `[0, 1]` if this chunk contains a beat onset.
    mutating func process(samples: UnsafeBufferPointer<Float>, at time: TimeInterval) -> Double? {
        guard !samples.isEmpty else { return nil }

        var sumSquares: Float = 0
        for sample in samples {
            _lowPassState += _alpha * (sample - _lowPassState)
            sumSquares += _lowPassState * _lowPassState
        }
        let energy = (sumSquares / Float(samples.count)).squareRoot()

        defer { _averageEnergy = _averageEnergy * 0.94 + energy * 0.06 }

        guard energy > Self.ENERGY_FLOOR,
              energy > _averageEnergy * Self.SENSITIVITY,
              time - _lastBeatTime >= Self.MIN_BEAT_INTERVAL else {
            return nil
        }
        _lastBeatTime = time
        let ratio = energy / max(_averageEnergy, 0.0001)
        return Double(min(1.0, max(0.35, (ratio - 1.0) / 2.0)))
    }
}

/// Receives system-audio buffers from ScreenCaptureKit and runs beat detection off the main actor.
nonisolated final class MusicBeatAudioOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    private var _detector = MusicBeatDetector()
    private let _onBeat: @Sendable (Double) -> Void

    init(onBeat: @escaping @Sendable (Double) -> Void) {
        self._onBeat = onBeat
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

        let strength = mono.withUnsafeBufferPointer { _detector.process(samples: $0, at: time) }
        if let strength {
            _onBeat(strength)
        }
    }
}

/// Captures system audio output (whatever music is playing) and publishes beat events for the notch.
/// Requires the "Screen & System Audio Recording" permission; nothing is recorded or stored.
@Observable
final class MusicBeatMonitor {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "MusicBeatMonitor")
    static let BEAT_LIFETIME: TimeInterval = 0.8

    private(set) var isRunning = false
    private(set) var errorMessage: String?
    /// Recent beats still visible on the notch (newest last).
    private(set) var recentBeats: [MusicBeat] = []

    @ObservationIgnored private var _stream: SCStream?
    @ObservationIgnored private var _output: MusicBeatAudioOutput?
    @ObservationIgnored private var _startTask: Task<Void, Never>?
    @ObservationIgnored private var _generation = 0

    func setEnabled(_ enabled: Bool) {
        if enabled { start() } else { stop() }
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
            let output = MusicBeatAudioOutput { [weak self] strength in
                Task { @MainActor in
                    self?._registerBeat(strength: strength)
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

    private func _registerBeat(strength: Double) {
        guard isRunning else { return }
        let now = Date()
        var beats = recentBeats.filter { now.timeIntervalSince($0.date) < Self.BEAT_LIFETIME }
        beats.append(MusicBeat(date: now, strength: strength))
        recentBeats = beats
    }

    private enum MusicBeatError: Error {
        case noDisplay
    }
}
