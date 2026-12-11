import AppKit
import SwiftUI

/// Serializable sRGB color for music beat gradient endpoints.
nonisolated struct MusicBeatRGB: Codable, Equatable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = min(1, max(0, red))
        self.green = min(1, max(0, green))
        self.blue = min(1, max(0, blue))
    }

    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }

    /// Linear interpolation in sRGB space matching SwiftUI `LinearGradient` stops.
    static func lerp(_ low: MusicBeatRGB, _ high: MusicBeatRGB, t: Double) -> MusicBeatRGB {
        let clamped = min(1.0, max(0.0, t))
        return MusicBeatRGB(
            red: low.red + (high.red - low.red) * clamped,
            green: low.green + (high.green - low.green) * clamped,
            blue: low.blue + (high.blue - low.blue) * clamped
        )
    }

    /// Encodes as `"r,g,b"` for lightweight `UserDefaults` storage.
    var encodedString: String {
        String(format: "%.4f,%.4f,%.4f", red, green, blue)
    }

    init?(encodedString: String) {
        let parts = encodedString.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 3 else { return nil }
        self.init(red: parts[0], green: parts[1], blue: parts[2])
    }

    @MainActor
    init(swiftUIColor: Color) {
        let nsColor = NSColor(swiftUIColor).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.78, green: 0.42, blue: 1.0, alpha: 1.0)
        self.init(
            red: Double(nsColor.redComponent),
            green: Double(nsColor.greenComponent),
            blue: Double(nsColor.blueComponent)
        )
    }
}

/// Curated bass-to-treble gradient presets for the Music settings panel.
nonisolated struct MusicGradientPreset: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let lowColor: MusicBeatRGB
    let highColor: MusicBeatRGB

    static let neon = MusicGradientPreset(
        id: "neon",
        name: "Neon",
        lowColor: MusicBeatRGB(red: 0.78, green: 0.28, blue: 1.0),
        highColor: MusicBeatRGB(red: 0.16, green: 0.86, blue: 1.0)
    )

    static let thermal = MusicGradientPreset(
        id: "thermal",
        name: "Thermal",
        lowColor: MusicBeatRGB(red: 1.0, green: 0.22, blue: 0.26),
        highColor: MusicBeatRGB(red: 1.0, green: 0.86, blue: 0.20)
    )

    static let sunset = MusicGradientPreset(
        id: "sunset",
        name: "Sunset",
        lowColor: MusicBeatRGB(red: 1.0, green: 0.24, blue: 0.58),
        highColor: MusicBeatRGB(red: 1.0, green: 0.68, blue: 0.18)
    )

    static let ocean = MusicGradientPreset(
        id: "ocean",
        name: "Ocean",
        lowColor: MusicBeatRGB(red: 0.26, green: 0.42, blue: 1.0),
        highColor: MusicBeatRGB(red: 0.18, green: 0.94, blue: 0.62)
    )

    static let allPresets: [MusicGradientPreset] = [.neon, .thermal, .sunset, .ocean]
}

/// Visual rendering styles for the Music Beat Pulse along the notch outline.
nonisolated enum MusicPulseStyle: String, CaseIterable, Identifiable, Sendable {
    case rimFlash
    case amplitudeBar
    case spectrumZones
    case inwardWave
    case outwardWave

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rimFlash: "Rim Flash (Full-Notch Glow)"
        case .amplitudeBar: "Amplitude Bar (VU Meter)"
        case .spectrumZones: "3-Zone Spectrum (Bass · Mid · Treble)"
        case .inwardWave: "Edge Pinch (Inward Wave)"
        case .outwardWave: "Outward Wave (Center → Edge)"
        }
    }

    var description: String {
        switch self {
        case .rimFlash:
            "Entire notch flashes instantly on each beat and fades smoothly with amplitude-driven glow."
        case .amplitudeBar:
            "Symmetrical meter expands from center outward in real time based on audio loudness."
        case .spectrumZones:
            "Notch splits into live Bass (center), Mid (sides), and Treble (wings) glow zones."
        case .inwardWave:
            "Luminous waves travel from both wing tips and collide at the center of the notch."
        case .outwardWave:
            "Luminous waves radiate outward from the center of the notch toward both wing tips."
        }
    }

    var usesLiveSpectrum: Bool {
        switch self {
        case .amplitudeBar, .spectrumZones: true
        case .rimFlash, .inwardWave, .outwardWave: false
        }
    }
}

/// Live-tunable beat detection parameters shared between Settings (MainActor) and the audio queue.
nonisolated struct MusicBeatTuning: Equatable, Sendable {
    /// Minimum loudness in dBFS (Y-axis) a frequency band must exceed to trigger a pulse.
    var minLevelDB: Double
    /// Peak jump multiplier above each band's recent average (`1.0` = pure dB threshold).
    var threshold: Double
    /// Multiplier controlling how strongly beat amplitude boosts notch glow intensity & blur.
    var amplitudeGlowScale: Double
    /// Enabled frequency regions along the X-axis.
    var bassEnabled: Bool
    var midEnabled: Bool
    var trebleEnabled: Bool

    static let DEFAULT = MusicBeatTuning(
        minLevelDB: -34,
        threshold: 1.25,
        amplitudeGlowScale: 1.2,
        bassEnabled: true,
        midEnabled: true,
        trebleEnabled: true
    )

    static let THRESHOLD_RANGE: ClosedRange<Double> = 1.0...2.2
    static let MIN_LEVEL_RANGE: ClosedRange<Double> = -60...(-10)
    static let GLOW_SCALE_RANGE: ClosedRange<Double> = 0.4...2.0
}
