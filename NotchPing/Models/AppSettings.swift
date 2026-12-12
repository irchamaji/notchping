import Foundation
import Observation

/// Persistent user preferences for NotchPing.
@Observable
final class AppSettings {
    nonisolated static let DEFAULT_STROKE_WIDTH: Double = 0.5
    nonisolated static let STROKE_WIDTH_RANGE: ClosedRange<Double> = 0.5...3.0

    nonisolated static let DEFAULT_GLOW_INTENSITY: Double = 1.0
    nonisolated static let GLOW_INTENSITY_RANGE: ClosedRange<Double> = 0.0...2.5

    nonisolated static let ALERT_DURATION_OPTIONS: [Int] = [3, 6, 12, 20, 30, 60]
    nonisolated static let DEFAULT_BLOCKED_ALERT_SECONDS: Int = 12
    nonisolated static let DEFAULT_DONE_ALERT_SECONDS: Int = 6
    nonisolated static let DEFAULT_BLOCKED_SOUND: String = "Submarine"
    nonisolated static let DEFAULT_DONE_SOUND: String = "Glass"
    nonisolated static let DEFAULT_ALERT_VOLUME: Double = 0.7

    private static let SHOW_MENU_BAR_ICON_KEY = "notchping.showMenuBarIcon"
    private static let STROKE_WIDTH_KEY = "notchping.strokeWidth"
    private static let GLOW_INTENSITY_KEY = "notchping.glowIntensity"
    private static let AI_AGENTS_ENABLED_KEY = "notchping.aiAgentsEnabled"
    private static let BATTERY_ENABLED_KEY = "notchping.batteryEnabled"
    private static let MUSIC_BEAT_ENABLED_KEY = "notchping.musicBeatEnabled"
    private static let MUSIC_FOCUS_MODE_KEY = "notchping.musicFocusMode"
    private static let MUSIC_BASS_ENABLED_KEY = "notchping.musicBassEnabled"
    private static let MUSIC_MID_ENABLED_KEY = "notchping.musicMidEnabled"
    private static let MUSIC_TREBLE_ENABLED_KEY = "notchping.musicTrebleEnabled"
    private static let MUSIC_THRESHOLD_KEY = "notchping.musicThreshold"
    private static let MUSIC_MIN_LEVEL_DB_KEY = "notchping.musicMinLevelDB"
    private static let MUSIC_AMPLITUDE_GLOW_SCALE_KEY = "notchping.musicAmplitudeGlowScale"
    private static let MUSIC_LOW_COLOR_KEY = "notchping.musicLowColor"
    private static let MUSIC_HIGH_COLOR_KEY = "notchping.musicHighColor"
    private static let MUSIC_PULSE_STYLE_KEY = "notchping.musicPulseStyle"
    private static let KEYBOARD_PULSE_ENABLED_KEY = "notchping.keyboardPulseEnabled"
    private static let KEYBOARD_PULSE_STYLE_KEY = "notchping.keyboardPulseStyle"
    private static let KEYBOARD_PULSE_LOCATION_KEY = "notchping.keyboardPulseLocation"
    private static let KEYBOARD_KEY_COLOR_KEY = "notchping.keyboardKeyColor"
    private static let KEYBOARD_SHORTCUT_COLOR_KEY = "notchping.keyboardShortcutColor"
    private static let KEYBOARD_GLOW_SCALE_KEY = "notchping.keyboardGlowScale"
    private static let AUTO_SHOW_ALERT_PILL_KEY = "notchping.autoShowAlertPill"
    private static let AUTO_SHOW_PILL_SIGNAL_KINDS_KEY = "notchping.autoShowPillSignalKinds"
    private static let AGENT_ALERTS_ENABLED_KEY = "notchping.agentAlertsEnabled"
    private static let EXPANDING_ALERT_PULSE_KEY = "notchping.expandingAlertPulseEnabled"
    private static let SHOW_BLOCKED_ALERTS_KEY = "notchping.showBlockedAlerts"
    private static let SHOW_DONE_ALERTS_KEY = "notchping.showDoneAlerts"
    private static let BLOCKED_ALERT_SECONDS_KEY = "notchping.blockedAlertSeconds"
    private static let DONE_ALERT_SECONDS_KEY = "notchping.doneAlertSeconds"
    private static let BLOCKED_ALERT_SOUND_KEY = "notchping.blockedAlertSound"
    private static let DONE_ALERT_SOUND_KEY = "notchping.doneAlertSound"
    private static let ALERT_SOUND_VOLUME_KEY = "notchping.alertSoundVolume"
    private static let ALERT_SOUNDS_MUTED_KEY = "notchping.alertSoundsMuted"
    private static let HERDR_MONITOR_ENABLED_KEY = "notchping.herdrMonitorEnabled"
    private static let LIQUID_GLASS_ALERTS_KEY = "notchping.liquidGlassAlertsEnabled"
    private static let SIGNAL_PRIORITY_ORDER_KEY = "notchping.signalPriorityOrder"
    private static let QUEUED_SIGNAL_KINDS_KEY = "notchping.queuedSignalKinds"

    private let _defaults: UserDefaults

    var showMenuBarIcon: Bool {
        didSet {
            _defaults.set(showMenuBarIcon, forKey: Self.SHOW_MENU_BAR_ICON_KEY)
        }
    }

    var aiAgentsEnabled: Bool {
        didSet {
            _defaults.set(aiAgentsEnabled, forKey: Self.AI_AGENTS_ENABLED_KEY)
        }
    }

    /// Pulses the notch outline to the beat of whatever audio the Mac is playing.
    var musicBeatEnabled: Bool {
        didSet {
            _defaults.set(musicBeatEnabled, forKey: Self.MUSIC_BEAT_ENABLED_KEY)
            onMusicBeatEnabledChange?(musicBeatEnabled)
        }
    }

    /// Suppresses all other notch pulses (Ping, AI Agents, Battery) while Music Beat is enabled.
    var musicFocusMode: Bool {
        didSet {
            _defaults.set(musicFocusMode, forKey: Self.MUSIC_FOCUS_MODE_KEY)
        }
    }

    /// Enables Bass frequency band (`20–350 Hz`) dB threshold triggers.
    var musicBassEnabled: Bool {
        didSet {
            _defaults.set(musicBassEnabled, forKey: Self.MUSIC_BASS_ENABLED_KEY)
            onMusicBeatTuningChange?(musicBeatTuning)
        }
    }

    /// Enables Midrange frequency band (`350–1200 Hz`) dB threshold triggers.
    var musicMidEnabled: Bool {
        didSet {
            _defaults.set(musicMidEnabled, forKey: Self.MUSIC_MID_ENABLED_KEY)
            onMusicBeatTuningChange?(musicBeatTuning)
        }
    }

    /// Enables Treble frequency band (`1200 Hz+`) dB threshold triggers.
    var musicTrebleEnabled: Bool {
        didSet {
            _defaults.set(musicTrebleEnabled, forKey: Self.MUSIC_TREBLE_ENABLED_KEY)
            onMusicBeatTuningChange?(musicBeatTuning)
        }
    }

    /// Beat energy multiplier above recent average (`1.1...2.5`). Lower = more sensitive.
    var musicThreshold: Double {
        didSet {
            let clamped = Self.clamp(musicThreshold, to: MusicBeatTuning.THRESHOLD_RANGE)
            if abs(clamped - musicThreshold) > 0.0001 {
                musicThreshold = clamped
                return
            }
            _defaults.set(clamped, forKey: Self.MUSIC_THRESHOLD_KEY)
            onMusicBeatTuningChange?(musicBeatTuning)
        }
    }

    /// Amplitude gate in dBFS (`-60...-15`). Beats quieter than this are ignored.
    var musicMinLevelDB: Double {
        didSet {
            let clamped = Self.clamp(musicMinLevelDB, to: MusicBeatTuning.MIN_LEVEL_RANGE)
            if abs(clamped - musicMinLevelDB) > 0.0001 {
                musicMinLevelDB = clamped
                return
            }
            _defaults.set(clamped, forKey: Self.MUSIC_MIN_LEVEL_DB_KEY)
            onMusicBeatTuningChange?(musicBeatTuning)
        }
    }

    /// Controls how strongly beat amplitude amplifies notch glow opacity and blur radius.
    var musicAmplitudeGlowScale: Double {
        didSet {
            let clamped = Self.clamp(musicAmplitudeGlowScale, to: MusicBeatTuning.GLOW_SCALE_RANGE)
            if abs(clamped - musicAmplitudeGlowScale) > 0.0001 {
                musicAmplitudeGlowScale = clamped
                return
            }
            _defaults.set(clamped, forKey: Self.MUSIC_AMPLITUDE_GLOW_SCALE_KEY)
            onMusicBeatTuningChange?(musicBeatTuning)
        }
    }

    /// Gradient start color for lowest frequencies (bass).
    var musicLowColor: MusicBeatRGB {
        didSet {
            _defaults.set(musicLowColor.encodedString, forKey: Self.MUSIC_LOW_COLOR_KEY)
        }
    }

    /// Gradient end color for highest frequencies (treble).
    var musicHighColor: MusicBeatRGB {
        didSet {
            _defaults.set(musicHighColor.encodedString, forKey: Self.MUSIC_HIGH_COLOR_KEY)
        }
    }

    /// Visual animation style for the Music Beat Pulse along the notch outline.
    var musicPulseStyle: MusicPulseStyle {
        didSet {
            _defaults.set(musicPulseStyle.rawValue, forKey: Self.MUSIC_PULSE_STYLE_KEY)
        }
    }

    var musicBeatTuning: MusicBeatTuning {
        MusicBeatTuning(
            minLevelDB: musicMinLevelDB,
            threshold: musicThreshold,
            amplitudeGlowScale: musicAmplitudeGlowScale,
            bassEnabled: musicBassEnabled,
            midEnabled: musicMidEnabled,
            trebleEnabled: musicTrebleEnabled
        )
    }

    var isDefaultMusicSettings: Bool {
        musicBassEnabled == MusicBeatTuning.DEFAULT.bassEnabled
            && musicMidEnabled == MusicBeatTuning.DEFAULT.midEnabled
            && musicTrebleEnabled == MusicBeatTuning.DEFAULT.trebleEnabled
            && abs(musicThreshold - MusicBeatTuning.DEFAULT.threshold) < 0.001
            && abs(musicMinLevelDB - MusicBeatTuning.DEFAULT.minLevelDB) < 0.01
            && abs(musicAmplitudeGlowScale - MusicBeatTuning.DEFAULT.amplitudeGlowScale) < 0.001
            && musicLowColor == MusicGradientPreset.neon.lowColor
            && musicHighColor == MusicGradientPreset.neon.highColor
            && musicPulseStyle == .outwardWave
    }

    /// Pulses the notch outline in step with system-wide typing.
    var keyboardPulseEnabled: Bool {
        didSet {
            _defaults.set(keyboardPulseEnabled, forKey: Self.KEYBOARD_PULSE_ENABLED_KEY)
            onKeyboardPulseEnabledChange?(keyboardPulseEnabled)
        }
    }

    var keyboardPulseLocation: KeyboardPulseLocation {
        didSet {
            _defaults.set(keyboardPulseLocation.rawValue, forKey: Self.KEYBOARD_PULSE_LOCATION_KEY)
            onKeyboardPulseLocationChange?(keyboardPulseLocation)
        }
    }

    var keyboardPulseStyle: KeyboardPulseStyle {
        didSet {
            _defaults.set(keyboardPulseStyle.rawValue, forKey: Self.KEYBOARD_PULSE_STYLE_KEY)
        }
    }

    /// Color for typing and special keys (white by default).
    var keyboardKeyColor: MusicBeatRGB {
        didSet {
            _defaults.set(keyboardKeyColor.encodedString, forKey: Self.KEYBOARD_KEY_COLOR_KEY)
        }
    }

    /// Accent color for ⌘/⌃/⌥ combinations.
    var keyboardShortcutColor: MusicBeatRGB {
        didSet {
            _defaults.set(keyboardShortcutColor.encodedString, forKey: Self.KEYBOARD_SHORTCUT_COLOR_KEY)
        }
    }

    var keyboardGlowScale: Double {
        didSet {
            let clamped = Self.clamp(keyboardGlowScale, to: KeyboardPulseTuning.GLOW_SCALE_RANGE)
            if abs(clamped - keyboardGlowScale) > 0.0001 {
                keyboardGlowScale = clamped
                return
            }
            _defaults.set(keyboardGlowScale, forKey: Self.KEYBOARD_GLOW_SCALE_KEY)
        }
    }

    var isDefaultKeyboardSettings: Bool {
        keyboardPulseStyle == .keyPosition
            && keyboardKeyColor == KeyboardPulseTuning.DEFAULT_KEY_COLOR
            && keyboardShortcutColor == KeyboardPulseTuning.DEFAULT_SHORTCUT_COLOR
            && abs(keyboardGlowScale - KeyboardPulseTuning.DEFAULT_GLOW_SCALE) < 0.001
    }

    @ObservationIgnored var onKeyboardPulseEnabledChange: ((Bool) -> Void)?
    @ObservationIgnored var onKeyboardPulseLocationChange: ((KeyboardPulseLocation) -> Void)?
    @ObservationIgnored var onMusicBeatEnabledChange: ((Bool) -> Void)?
    @ObservationIgnored var onMusicBeatTuningChange: ((MusicBeatTuning) -> Void)?

    var batteryEnabled: Bool {
        didSet {
            _defaults.set(batteryEnabled, forKey: Self.BATTERY_ENABLED_KEY)
        }
    }

    /// Per-signal auto-show status label configuration for Amber and Red signals.
    var autoShowPillSignalKinds: Set<NotchSignalKind> {
        didSet {
            let valid = autoShowPillSignalKinds.intersection(NotchSignalKind.defaultAutoShowPillKinds)
            if valid != autoShowPillSignalKinds {
                autoShowPillSignalKinds = valid
                return
            }
            let sortedRaw = valid.map(\.rawValue).sorted()
            _defaults.set(sortedRaw, forKey: Self.AUTO_SHOW_PILL_SIGNAL_KINDS_KEY)
            _defaults.set(!valid.isEmpty, forKey: Self.AUTO_SHOW_ALERT_PILL_KEY)
        }
    }

    /// Convenience aggregate reflecting whether at least one Amber or Red auto-show label is active.
    var autoShowAlertPill: Bool {
        get { !autoShowPillSignalKinds.isEmpty }
        set {
            autoShowPillSignalKinds = newValue ? NotchSignalKind.defaultAutoShowPillKinds : []
        }
    }

    var isDefaultAutoShowPillSettings: Bool {
        autoShowPillSignalKinds == NotchSignalKind.defaultAutoShowPillKinds
    }

    /// User-ordered priority list (highest to lowest) for all notch signals.
    var signalPriorityOrder: [NotchSignalKind] {
        didSet {
            let normalized = NotchPriorityConfig.normalizedOrder(signalPriorityOrder)
            if normalized != signalPriorityOrder {
                signalPriorityOrder = normalized
                return
            }
            _defaults.set(normalized.map(\.rawValue), forKey: Self.SIGNAL_PRIORITY_ORDER_KEY)
        }
    }

    /// Set of signal kinds allowed to enter the queue when preempted by a higher-priority signal.
    var queuedSignalKinds: Set<NotchSignalKind> {
        didSet {
            let sortedRaw = queuedSignalKinds.map(\.rawValue).sorted()
            _defaults.set(sortedRaw, forKey: Self.QUEUED_SIGNAL_KINDS_KEY)
        }
    }

    var priorityConfig: NotchPriorityConfig {
        NotchPriorityConfig(order: signalPriorityOrder, queuedKinds: queuedSignalKinds)
    }

    var isDefaultPriorityQueue: Bool {
        signalPriorityOrder == NotchSignalKind.defaultOrder
            && queuedSignalKinds == NotchSignalKind.defaultQueuedKinds
    }

    /// Shows expanding notch alert panels for AI agent blocked/error/done events.
    var agentAlertsEnabled: Bool {
        didSet {
            _defaults.set(agentAlertsEnabled, forKey: Self.AGENT_ALERTS_ENABLED_KEY)
        }
    }

    /// Drives the rim of expanding notch alerts with the active `NotchSignalCompositor` pulse.
    var expandingAlertPulseEnabled: Bool {
        didSet {
            _defaults.set(expandingAlertPulseEnabled, forKey: Self.EXPANDING_ALERT_PULSE_KEY)
        }
    }

    var showBlockedAlerts: Bool {
        didSet {
            _defaults.set(showBlockedAlerts, forKey: Self.SHOW_BLOCKED_ALERTS_KEY)
        }
    }

    var showDoneAlerts: Bool {
        didSet {
            _defaults.set(showDoneAlerts, forKey: Self.SHOW_DONE_ALERTS_KEY)
        }
    }

    var blockedAlertSeconds: Int {
        didSet {
            _defaults.set(blockedAlertSeconds, forKey: Self.BLOCKED_ALERT_SECONDS_KEY)
        }
    }

    var doneAlertSeconds: Int {
        didSet {
            _defaults.set(doneAlertSeconds, forKey: Self.DONE_ALERT_SECONDS_KEY)
        }
    }

    var blockedAlertSound: String {
        didSet {
            _defaults.set(blockedAlertSound, forKey: Self.BLOCKED_ALERT_SOUND_KEY)
        }
    }

    var doneAlertSound: String {
        didSet {
            _defaults.set(doneAlertSound, forKey: Self.DONE_ALERT_SOUND_KEY)
        }
    }

    var alertSoundVolume: Double {
        didSet {
            let clamped = Self.clamp(alertSoundVolume, to: 0.0...1.0)
            if clamped != alertSoundVolume {
                alertSoundVolume = clamped
                return
            }
            _defaults.set(clamped, forKey: Self.ALERT_SOUND_VOLUME_KEY)
        }
    }

    var alertSoundsMuted: Bool {
        didSet {
            _defaults.set(alertSoundsMuted, forKey: Self.ALERT_SOUNDS_MUTED_KEY)
        }
    }

    /// Directly monitors Herdr terminals via `hc events` without requiring a Herdr mod.
    var herdrMonitorEnabled: Bool {
        didSet {
            _defaults.set(herdrMonitorEnabled, forKey: Self.HERDR_MONITOR_ENABLED_KEY)
        }
    }

    /// Applies subtle Liquid Glass accents on macOS 26+ inside expanding notch alerts.
    var liquidGlassAlertsEnabled: Bool {
        didSet {
            _defaults.set(liquidGlassAlertsEnabled, forKey: Self.LIQUID_GLASS_ALERTS_KEY)
        }
    }

    var strokeWidth: Double {
        didSet {
            let clamped = Self.clamp(strokeWidth, to: Self.STROKE_WIDTH_RANGE)
            if clamped != strokeWidth {
                strokeWidth = clamped
                return
            }
            _defaults.set(clamped, forKey: Self.STROKE_WIDTH_KEY)
        }
    }

    var glowIntensity: Double {
        didSet {
            let clamped = Self.clamp(glowIntensity, to: Self.GLOW_INTENSITY_RANGE)
            if clamped != glowIntensity {
                glowIntensity = clamped
                return
            }
            _defaults.set(clamped, forKey: Self.GLOW_INTENSITY_KEY)
        }
    }

    /// Transient flag toggled while adjusting appearance sliders so the notch stroke stays visible for live preview.
    var isPreviewingAppearance: Bool = false

    /// Transient state preview triggered from Settings so the user can inspect any notch animation live.
    private(set) var previewState: NotchPreviewState?
    private(set) var previewToken: UInt64 = 0
    private var _previewAutoClearTask: Task<Void, Never>?

    var isDefaultAppearance: Bool {
        abs(strokeWidth - Self.DEFAULT_STROKE_WIDTH) < 0.001
            && abs(glowIntensity - Self.DEFAULT_GLOW_INTENSITY) < 0.001
    }

    init(defaults: UserDefaults = .standard) {
        self._defaults = defaults
        if defaults.object(forKey: Self.SHOW_MENU_BAR_ICON_KEY) == nil {
            self.showMenuBarIcon = true
        } else {
            self.showMenuBarIcon = defaults.bool(forKey: Self.SHOW_MENU_BAR_ICON_KEY)
        }

        if defaults.object(forKey: Self.AI_AGENTS_ENABLED_KEY) == nil {
            self.aiAgentsEnabled = true
        } else {
            self.aiAgentsEnabled = defaults.bool(forKey: Self.AI_AGENTS_ENABLED_KEY)
        }

        self.musicBeatEnabled = defaults.bool(forKey: Self.MUSIC_BEAT_ENABLED_KEY)
        self.musicFocusMode = defaults.bool(forKey: Self.MUSIC_FOCUS_MODE_KEY)

        self.musicBassEnabled = defaults.object(forKey: Self.MUSIC_BASS_ENABLED_KEY) == nil
            ? MusicBeatTuning.DEFAULT.bassEnabled
            : defaults.bool(forKey: Self.MUSIC_BASS_ENABLED_KEY)
        self.musicMidEnabled = defaults.object(forKey: Self.MUSIC_MID_ENABLED_KEY) == nil
            ? MusicBeatTuning.DEFAULT.midEnabled
            : defaults.bool(forKey: Self.MUSIC_MID_ENABLED_KEY)
        self.musicTrebleEnabled = defaults.object(forKey: Self.MUSIC_TREBLE_ENABLED_KEY) == nil
            ? MusicBeatTuning.DEFAULT.trebleEnabled
            : defaults.bool(forKey: Self.MUSIC_TREBLE_ENABLED_KEY)

        if defaults.object(forKey: Self.MUSIC_THRESHOLD_KEY) == nil {
            self.musicThreshold = MusicBeatTuning.DEFAULT.threshold
        } else {
            self.musicThreshold = Self.clamp(
                defaults.double(forKey: Self.MUSIC_THRESHOLD_KEY),
                to: MusicBeatTuning.THRESHOLD_RANGE
            )
        }

        if defaults.object(forKey: Self.MUSIC_MIN_LEVEL_DB_KEY) == nil {
            self.musicMinLevelDB = MusicBeatTuning.DEFAULT.minLevelDB
        } else {
            self.musicMinLevelDB = Self.clamp(
                defaults.double(forKey: Self.MUSIC_MIN_LEVEL_DB_KEY),
                to: MusicBeatTuning.MIN_LEVEL_RANGE
            )
        }

        if defaults.object(forKey: Self.MUSIC_AMPLITUDE_GLOW_SCALE_KEY) == nil {
            self.musicAmplitudeGlowScale = MusicBeatTuning.DEFAULT.amplitudeGlowScale
        } else {
            self.musicAmplitudeGlowScale = Self.clamp(
                defaults.double(forKey: Self.MUSIC_AMPLITUDE_GLOW_SCALE_KEY),
                to: MusicBeatTuning.GLOW_SCALE_RANGE
            )
        }

        if let rawLow = defaults.string(forKey: Self.MUSIC_LOW_COLOR_KEY),
           let decoded = MusicBeatRGB(encodedString: rawLow) {
            self.musicLowColor = decoded
        } else {
            self.musicLowColor = MusicGradientPreset.neon.lowColor
        }

        if let rawHigh = defaults.string(forKey: Self.MUSIC_HIGH_COLOR_KEY),
           let decoded = MusicBeatRGB(encodedString: rawHigh) {
            self.musicHighColor = decoded
        } else {
            self.musicHighColor = MusicGradientPreset.neon.highColor
        }

        if let rawStyle = defaults.string(forKey: Self.MUSIC_PULSE_STYLE_KEY),
           let decoded = MusicPulseStyle(rawValue: rawStyle) {
            self.musicPulseStyle = decoded
        } else {
            self.musicPulseStyle = .outwardWave
        }

        self.keyboardPulseEnabled = defaults.bool(forKey: Self.KEYBOARD_PULSE_ENABLED_KEY)
        self.keyboardPulseLocation = defaults.string(forKey: Self.KEYBOARD_PULSE_LOCATION_KEY)
            .flatMap(KeyboardPulseLocation.init(rawValue:)) ?? .notch
        self.keyboardPulseStyle = defaults.string(forKey: Self.KEYBOARD_PULSE_STYLE_KEY)
            .flatMap(KeyboardPulseStyle.init(rawValue:)) ?? .keyPosition
        self.keyboardKeyColor = defaults.string(forKey: Self.KEYBOARD_KEY_COLOR_KEY)
            .flatMap(MusicBeatRGB.init(encodedString:)) ?? KeyboardPulseTuning.DEFAULT_KEY_COLOR
        self.keyboardShortcutColor = defaults.string(forKey: Self.KEYBOARD_SHORTCUT_COLOR_KEY)
            .flatMap(MusicBeatRGB.init(encodedString:)) ?? KeyboardPulseTuning.DEFAULT_SHORTCUT_COLOR
        self.keyboardGlowScale = defaults.object(forKey: Self.KEYBOARD_GLOW_SCALE_KEY) == nil
            ? KeyboardPulseTuning.DEFAULT_GLOW_SCALE
            : Self.clamp(defaults.double(forKey: Self.KEYBOARD_GLOW_SCALE_KEY), to: KeyboardPulseTuning.GLOW_SCALE_RANGE)

        if defaults.object(forKey: Self.BATTERY_ENABLED_KEY) == nil {
            self.batteryEnabled = true
        } else {
            self.batteryEnabled = defaults.bool(forKey: Self.BATTERY_ENABLED_KEY)
        }

        if let rawPillKinds = defaults.stringArray(forKey: Self.AUTO_SHOW_PILL_SIGNAL_KINDS_KEY) {
            let decoded = Set(rawPillKinds.compactMap(NotchSignalKind.init(rawValue:)))
            self.autoShowPillSignalKinds = decoded.intersection(NotchSignalKind.defaultAutoShowPillKinds)
        } else if defaults.object(forKey: Self.AUTO_SHOW_ALERT_PILL_KEY) != nil
                    && !defaults.bool(forKey: Self.AUTO_SHOW_ALERT_PILL_KEY) {
            self.autoShowPillSignalKinds = []
        } else {
            self.autoShowPillSignalKinds = NotchSignalKind.defaultAutoShowPillKinds
        }

        if defaults.object(forKey: Self.STROKE_WIDTH_KEY) == nil {
            self.strokeWidth = Self.DEFAULT_STROKE_WIDTH
        } else {
            self.strokeWidth = Self.clamp(
                defaults.double(forKey: Self.STROKE_WIDTH_KEY),
                to: Self.STROKE_WIDTH_RANGE
            )
        }

        if defaults.object(forKey: Self.GLOW_INTENSITY_KEY) == nil {
            self.glowIntensity = Self.DEFAULT_GLOW_INTENSITY
        } else {
            self.glowIntensity = Self.clamp(
                defaults.double(forKey: Self.GLOW_INTENSITY_KEY),
                to: Self.GLOW_INTENSITY_RANGE
            )
        }

        self.agentAlertsEnabled = defaults.object(forKey: Self.AGENT_ALERTS_ENABLED_KEY) == nil
            ? true
            : defaults.bool(forKey: Self.AGENT_ALERTS_ENABLED_KEY)
        self.expandingAlertPulseEnabled = defaults.object(forKey: Self.EXPANDING_ALERT_PULSE_KEY) == nil
            ? true
            : defaults.bool(forKey: Self.EXPANDING_ALERT_PULSE_KEY)
        self.showBlockedAlerts = defaults.object(forKey: Self.SHOW_BLOCKED_ALERTS_KEY) == nil
            ? true
            : defaults.bool(forKey: Self.SHOW_BLOCKED_ALERTS_KEY)
        self.showDoneAlerts = defaults.object(forKey: Self.SHOW_DONE_ALERTS_KEY) == nil
            ? true
            : defaults.bool(forKey: Self.SHOW_DONE_ALERTS_KEY)

        let rawBlockedSec = defaults.object(forKey: Self.BLOCKED_ALERT_SECONDS_KEY) == nil
            ? Self.DEFAULT_BLOCKED_ALERT_SECONDS
            : defaults.integer(forKey: Self.BLOCKED_ALERT_SECONDS_KEY)
        self.blockedAlertSeconds = max(1, rawBlockedSec)

        let rawDoneSec = defaults.object(forKey: Self.DONE_ALERT_SECONDS_KEY) == nil
            ? Self.DEFAULT_DONE_ALERT_SECONDS
            : defaults.integer(forKey: Self.DONE_ALERT_SECONDS_KEY)
        self.doneAlertSeconds = max(1, rawDoneSec)

        self.blockedAlertSound = defaults.string(forKey: Self.BLOCKED_ALERT_SOUND_KEY)
            ?? Self.DEFAULT_BLOCKED_SOUND
        self.doneAlertSound = defaults.string(forKey: Self.DONE_ALERT_SOUND_KEY)
            ?? Self.DEFAULT_DONE_SOUND
        self.alertSoundVolume = defaults.object(forKey: Self.ALERT_SOUND_VOLUME_KEY) == nil
            ? Self.DEFAULT_ALERT_VOLUME
            : Self.clamp(defaults.double(forKey: Self.ALERT_SOUND_VOLUME_KEY), to: 0.0...1.0)
        self.alertSoundsMuted = defaults.object(forKey: Self.ALERT_SOUNDS_MUTED_KEY) == nil
            ? false
            : defaults.bool(forKey: Self.ALERT_SOUNDS_MUTED_KEY)
        self.herdrMonitorEnabled = defaults.object(forKey: Self.HERDR_MONITOR_ENABLED_KEY) == nil
            ? true
            : defaults.bool(forKey: Self.HERDR_MONITOR_ENABLED_KEY)
        self.liquidGlassAlertsEnabled = defaults.object(forKey: Self.LIQUID_GLASS_ALERTS_KEY) == nil
            ? true
            : defaults.bool(forKey: Self.LIQUID_GLASS_ALERTS_KEY)

        if let rawOrder = defaults.stringArray(forKey: Self.SIGNAL_PRIORITY_ORDER_KEY) {
            let decoded = rawOrder.compactMap(NotchSignalKind.init(rawValue:))
            self.signalPriorityOrder = NotchPriorityConfig.normalizedOrder(decoded)
        } else {
            self.signalPriorityOrder = NotchSignalKind.defaultOrder
        }

        if let rawQueued = defaults.stringArray(forKey: Self.QUEUED_SIGNAL_KINDS_KEY) {
            self.queuedSignalKinds = Set(rawQueued.compactMap(NotchSignalKind.init(rawValue:)))
        } else {
            self.queuedSignalKinds = NotchSignalKind.defaultQueuedKinds
        }
    }

    func isAutoShowPillEnabled(for kind: NotchSignalKind) -> Bool {
        autoShowPillSignalKinds.contains(kind)
    }

    func setAutoShowPill(_ enabled: Bool, for kind: NotchSignalKind) {
        guard NotchSignalKind.defaultAutoShowPillKinds.contains(kind) else { return }
        var updated = autoShowPillSignalKinds
        if enabled {
            updated.insert(kind)
        } else {
            updated.remove(kind)
        }
        autoShowPillSignalKinds = updated
    }

    func resetAutoShowPillSettings() {
        autoShowPillSignalKinds = NotchSignalKind.defaultAutoShowPillKinds
    }

    func shouldAutoShowPill(for signal: NotchResolvedSignal) -> Bool {
        guard signal.behavior != .hidden,
              signal.color == .amber || signal.color == .red else {
            return false
        }
        if let kind = NotchSignalKind.from(sourceKey: signal.identity.sourceKey) {
            return autoShowPillSignalKinds.contains(kind)
        }
        return !autoShowPillSignalKinds.isEmpty
    }

    func showsAlert(_ alert: AgentAlert) -> Bool {
        guard aiAgentsEnabled, agentAlertsEnabled else { return false }
        if alert.preview { return true }
        return alert.blocked ? showBlockedAlerts : showDoneAlerts
    }

    func alertDuration(for alert: AgentAlert) -> Double {
        Double(alert.blocked ? blockedAlertSeconds : doneAlertSeconds)
    }

    func resetAppearance() {
        strokeWidth = Self.DEFAULT_STROKE_WIDTH
        glowIntensity = Self.DEFAULT_GLOW_INTENSITY
    }

    func resetMusicSettings() {
        musicBassEnabled = MusicBeatTuning.DEFAULT.bassEnabled
        musicMidEnabled = MusicBeatTuning.DEFAULT.midEnabled
        musicTrebleEnabled = MusicBeatTuning.DEFAULT.trebleEnabled
        musicThreshold = MusicBeatTuning.DEFAULT.threshold
        musicMinLevelDB = MusicBeatTuning.DEFAULT.minLevelDB
        musicAmplitudeGlowScale = MusicBeatTuning.DEFAULT.amplitudeGlowScale
        musicLowColor = MusicGradientPreset.neon.lowColor
        musicHighColor = MusicGradientPreset.neon.highColor
        musicPulseStyle = .outwardWave
    }

    func resetKeyboardSettings() {
        keyboardPulseStyle = .keyPosition
        keyboardKeyColor = KeyboardPulseTuning.DEFAULT_KEY_COLOR
        keyboardShortcutColor = KeyboardPulseTuning.DEFAULT_SHORTCUT_COLOR
        keyboardGlowScale = KeyboardPulseTuning.DEFAULT_GLOW_SCALE
    }

    func applyMusicGradientPreset(_ preset: MusicGradientPreset) {
        musicLowColor = preset.lowColor
        musicHighColor = preset.highColor
    }

    func moveSignalPriority(dragged: NotchSignalKind, to target: NotchSignalKind) {
        guard dragged != target,
              let fromIndex = signalPriorityOrder.firstIndex(of: dragged),
              let toIndex = signalPriorityOrder.firstIndex(of: target) else {
            return
        }
        var updated = signalPriorityOrder
        let item = updated.remove(at: fromIndex)
        updated.insert(item, at: toIndex)
        signalPriorityOrder = updated
    }

    func toggleQueueEnabled(for kind: NotchSignalKind) {
        var updated = queuedSignalKinds
        if updated.contains(kind) {
            updated.remove(kind)
        } else {
            updated.insert(kind)
        }
        queuedSignalKinds = updated
    }

    func resetPriorityQueueSettings() {
        signalPriorityOrder = NotchSignalKind.defaultOrder
        queuedSignalKinds = NotchSignalKind.defaultQueuedKinds
    }

    /// Starts (or replays) a live notch preview for any Ping or AI Agent state.
    func startPreview(_ state: NotchPreviewState) {
        _previewAutoClearTask?.cancel()
        _previewAutoClearTask = nil
        previewToken &+= 1
        previewState = state

        if let autoClear = state.autoClearSeconds {
            let expectedToken = previewToken
            _previewAutoClearTask = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(autoClear))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled, self.previewToken == expectedToken else { return }
                self.previewState = nil
            }
        }
    }

    /// Toggles a preview state: stops if currently active (for continuous pulses) or replays (for one-shot sweeps).
    func togglePreview(_ state: NotchPreviewState) {
        if previewState == state && !state.isOneShot {
            clearPreview()
        } else {
            startPreview(state)
        }
    }

    func clearPreview() {
        _previewAutoClearTask?.cancel()
        _previewAutoClearTask = nil
        previewState = nil
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(range.upperBound, max(range.lowerBound, value))
    }
}
