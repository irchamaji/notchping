import Foundation
import Observation

/// Persistent user preferences for NotchPing.
@Observable
final class AppSettings {
    nonisolated static let DEFAULT_STROKE_WIDTH: Double = 0.5
    nonisolated static let STROKE_WIDTH_RANGE: ClosedRange<Double> = 0.5...3.0

    nonisolated static let DEFAULT_GLOW_INTENSITY: Double = 1.0
    nonisolated static let GLOW_INTENSITY_RANGE: ClosedRange<Double> = 0.0...2.5

    private static let SHOW_MENU_BAR_ICON_KEY = "notchping.showMenuBarIcon"
    private static let STROKE_WIDTH_KEY = "notchping.strokeWidth"
    private static let GLOW_INTENSITY_KEY = "notchping.glowIntensity"
    private static let AI_AGENTS_ENABLED_KEY = "notchping.aiAgentsEnabled"
    private static let BATTERY_ENABLED_KEY = "notchping.batteryEnabled"
    private static let AUTO_SHOW_ALERT_PILL_KEY = "notchping.autoShowAlertPill"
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

    var batteryEnabled: Bool {
        didSet {
            _defaults.set(batteryEnabled, forKey: Self.BATTERY_ENABLED_KEY)
        }
    }

    /// Automatically shows the status label below the notch whenever the active signal is Amber or Red.
    var autoShowAlertPill: Bool {
        didSet {
            _defaults.set(autoShowAlertPill, forKey: Self.AUTO_SHOW_ALERT_PILL_KEY)
        }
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

        if defaults.object(forKey: Self.BATTERY_ENABLED_KEY) == nil {
            self.batteryEnabled = true
        } else {
            self.batteryEnabled = defaults.bool(forKey: Self.BATTERY_ENABLED_KEY)
        }

        if defaults.object(forKey: Self.AUTO_SHOW_ALERT_PILL_KEY) == nil {
            self.autoShowAlertPill = true
        } else {
            self.autoShowAlertPill = defaults.bool(forKey: Self.AUTO_SHOW_ALERT_PILL_KEY)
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

    func resetAppearance() {
        strokeWidth = Self.DEFAULT_STROKE_WIDTH
        glowIntensity = Self.DEFAULT_GLOW_INTENSITY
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
