import CoreGraphics
import Foundation

nonisolated enum KeyboardArrowDirection: Equatable, Sendable {
    case left
    case right
    case up
    case down
}

/// Recognized shortcuts with their own notch motion; everything else uses `.other`.
nonisolated enum KeyboardShortcutKind: Equatable, Sendable {
    case copy
    case paste
    case other
}

/// What a key press means for the notch animation. Never carries the typed character.
nonisolated enum KeyboardKeyAction: Equatable, Sendable {
    /// Any ordinary typing key (letters, digits, punctuation, Shift+key).
    case character
    case space
    case delete
    case enter
    /// `reverse` is Shift+Tab.
    case tab(reverse: Bool)
    case capsLock(isOn: Bool)
    case arrow(KeyboardArrowDirection)
    /// A ⌘/⌃/⌥ combination. `modifierPositions` are the keyboard positions of the held modifier keys.
    case shortcut(KeyboardShortcutKind, modifierPositions: [Double])

    var isShortcut: Bool {
        if case .shortcut = self { return true }
        return false
    }
}

/// A single key press rendered along the notch.
nonisolated struct KeyboardKeystroke: Equatable, Sendable {
    let date: Date
    /// Horizontal position of the key on a physical keyboard: `0` = far left, `1` = far right.
    let position: Double
    let action: KeyboardKeyAction
    /// Typing intensity in `[0, 1]` at the moment of the press, derived from recent typing speed.
    let intensity: Double
}

/// Where keyboard pulses are drawn.
nonisolated enum KeyboardPulseLocation: String, CaseIterable, Identifiable, Sendable {
    /// Along the notch hairline at the top of the screen.
    case notch
    /// Along a low bar at the bottom center of the screen, closest to the physical keyboard.
    case screenBottom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notch: "Notch"
        case .screenBottom: "Bottom of Screen"
        }
    }
}

/// The line keyboard pulses are drawn along, which decides how key positions map onto it.
nonisolated enum KeyboardPulseSurface: Equatable, Sendable {
    /// The winged notch outline: keys map into its visible middle, special keys use notch-shaped motions.
    case notch
    /// A straight line across the full bottom edge of the screen: every pulse sits right above its key.
    case bottomLine

    func pathPosition(forKeyboardPosition position: Double) -> Double {
        switch self {
        case .notch: KeyboardPulseTuning.pathPosition(forKeyboardPosition: position)
        case .bottomLine: min(1.0, max(0.0, position))
        }
    }

    /// Multiplier for glow segment widths so a spark stays roughly one key wide on the much longer bottom line.
    var spanScale: Double {
        switch self {
        case .notch: 1.0
        case .bottomLine: 0.7
        }
    }
}

/// How ordinary typing keys are drawn. Special keys and shortcuts always use their own motion.
nonisolated enum KeyboardPulseStyle: String, CaseIterable, Identifiable, Sendable {
    case keyPosition
    case centerRipple
    case speedGlow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .keyPosition: "Key Position (Follows Your Fingers)"
        case .centerRipple: "Center Ripple (Every Keystroke)"
        case .speedGlow: "Speed Glow (Typing Tempo)"
        }
    }

    var description: String {
        switch self {
        case .keyPosition:
            "Each letter sparks at its spot on the notch: left-hand keys on the left side, right-hand keys on the right."
        case .centerRipple:
            "Each letter sends a short ripple outward from the center of the notch."
        case .speedGlow:
            "Letters brighten the whole notch as you type faster; it fades out when you stop."
        }
    }
}

/// Fixed keyboard pulse parameters.
nonisolated enum KeyboardPulseTuning {
    static let DEFAULT_GLOW_SCALE: Double = 1.0
    static let GLOW_SCALE_RANGE: ClosedRange<Double> = 0.4...2.0
    static let DEFAULT_KEY_COLOR = MusicBeatRGB(red: 1.0, green: 1.0, blue: 1.0)
    static let DEFAULT_SHORTCUT_COLOR = MusicBeatRGB(red: 0.16, green: 0.86, blue: 1.0)
    /// How long a keystroke stays in the render list (longest motion plus margin).
    static let KEYSTROKE_LIFETIME: TimeInterval = 1.1
    /// Typing speed (keys/second) treated as full intensity.
    static let FULL_INTENSITY_KEYS_PER_SECOND: Double = 9.0
    /// Notch path range that keyboard positions map onto, keeping far-left/right keys out of the faded wing tips.
    static let PATH_RANGE: ClosedRange<Double> = 0.14...0.86

    static func pathPosition(forKeyboardPosition position: Double) -> Double {
        let clamped = min(1.0, max(0.0, position))
        return PATH_RANGE.lowerBound + (PATH_RANGE.upperBound - PATH_RANGE.lowerBound) * clamped
    }
}

/// Maps macOS virtual key codes (ANSI layout) to their horizontal position on a MacBook keyboard
/// and classifies presses into notch actions. Physical key codes are layout-independent, so the
/// mapping holds for any input language.
nonisolated enum KeyboardLayoutMap {
    /// Width of the main key block in key units (`1u` = one letter key).
    static let KEYBOARD_WIDTH_UNITS: Double = 15.0

    static let KEY_CODE_CAPS_LOCK: UInt16 = 57

    /// Classifies a key-down event. Any ⌘/⌃/⌥ combination is a shortcut; Shift alone is still typing.
    static func action(forKeyCode keyCode: UInt16, flags: CGEventFlags) -> KeyboardKeyAction {
        if !flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) {
            let kind: KeyboardShortcutKind
            if flags.contains(.maskCommand), flags.isDisjoint(with: [.maskControl, .maskAlternate, .maskShift]) {
                switch keyCode {
                case 8: kind = .copy
                case 9: kind = .paste
                default: kind = .other
                }
            } else {
                kind = .other
            }
            return .shortcut(kind, modifierPositions: modifierPositions(for: flags))
        }

        switch keyCode {
        case 49: return .space
        case 51, 117: return .delete
        case 36, 76: return .enter
        case 48: return .tab(reverse: flags.contains(.maskShift))
        case 123: return .arrow(.left)
        case 124: return .arrow(.right)
        case 125: return .arrow(.down)
        case 126: return .arrow(.up)
        default: return .character
        }
    }

    /// Normalized `[0, 1]` horizontal position, or `nil` for keys outside the main block (function keys, keypad).
    static func position(forKeyCode keyCode: UInt16) -> Double? {
        guard let units = _centerUnits[keyCode] else { return nil }
        return _normalized(units)
    }

    /// Keyboard positions of the held ⌘/⌃/⌥ keys, telling left and right keys apart when macOS reports it.
    static func modifierPositions(for flags: CGEventFlags) -> [Double] {
        let raw = flags.rawValue
        var units: [Double] = []

        // Device-dependent bits (IOKit NX_DEVICE*KEYMASK) say which physical side is held.
        let leftControl: UInt64 = 0x0000_0001
        let rightControl: UInt64 = 0x0000_2000
        let leftOption: UInt64 = 0x0000_0020
        let rightOption: UInt64 = 0x0000_0040
        let leftCommand: UInt64 = 0x0000_0008
        let rightCommand: UInt64 = 0x0000_0010

        func add(_ flag: CGEventFlags, left: UInt64, right: UInt64, leftUnits: Double, rightUnits: Double?) {
            guard flags.contains(flag) else { return }
            let hasLeft = raw & left != 0
            let hasRight = raw & right != 0
            if hasLeft || !hasRight || rightUnits == nil {
                units.append(leftUnits)
            }
            if hasRight, let rightUnits {
                units.append(rightUnits)
            }
        }

        // Bottom row: fn 0.5 · ⌃ 1.5 · ⌥ 2.5 · ⌘ 3.75 · space · ⌘ 11.25 · ⌥ 12.5
        add(.maskControl, left: leftControl, right: rightControl, leftUnits: 1.5, rightUnits: nil)
        add(.maskAlternate, left: leftOption, right: rightOption, leftUnits: 2.5, rightUnits: 12.5)
        add(.maskCommand, left: leftCommand, right: rightCommand, leftUnits: 3.75, rightUnits: 11.25)
        return units.map(_normalized)
    }

    private static func _normalized(_ units: Double) -> Double {
        min(1.0, max(0.0, units / KEYBOARD_WIDTH_UNITS))
    }

    /// Key center x-coordinates in key units, measured from the left edge of the keyboard.
    private static let _centerUnits: [UInt16: Double] = {
        var map: [UInt16: Double] = [:]

        // Number row: ` 1 2 3 4 5 6 7 8 9 0 - =  then Delete (2u)
        let numberRow: [UInt16] = [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24]
        for (index, code) in numberRow.enumerated() {
            map[code] = 0.5 + Double(index)
        }
        map[51] = 14.0

        // Top letter row: Tab (1.5u) Q W E R T Y U I O P [ ]  then \ (1.5u)
        map[48] = 0.75
        let topRow: [UInt16] = [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30]
        for (index, code) in topRow.enumerated() {
            map[code] = 2.0 + Double(index)
        }
        map[42] = 14.25

        // Home row: Caps (1.75u) A S D F G H J K L ; '  then Return (2.25u)
        map[57] = 0.875
        let homeRow: [UInt16] = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]
        for (index, code) in homeRow.enumerated() {
            map[code] = 2.25 + Double(index)
        }
        map[36] = 13.875

        // Bottom row: Shift (2.25u) Z X C V B N M , . /  then Shift (2.75u)
        let bottomRow: [UInt16] = [6, 7, 8, 9, 11, 45, 46, 43, 47, 44]
        for (index, code) in bottomRow.enumerated() {
            map[code] = 2.75 + Double(index)
        }

        // Space bar sits at the center; arrows cluster at the right edge; Escape at the far left.
        map[49] = 7.5
        map[123] = 13.0
        map[125] = 14.0
        map[126] = 14.0
        map[124] = 15.0
        map[53] = 0.5
        map[117] = 14.0 // Forward delete (fn+Delete)
        return map
    }()
}

/// Tracks typing speed from keystroke timing. Not thread-safe: use from a single actor.
nonisolated struct KeyboardTypingRate: Equatable, Sendable {
    private(set) var keysPerSecond: Double = 0
    private(set) var lastKeyDate: Date?

    /// Gap after which typing is treated as a fresh start.
    static let RESET_GAP: TimeInterval = 1.5

    mutating func register(at date: Date) {
        defer { lastKeyDate = date }
        guard let last = lastKeyDate else {
            keysPerSecond = 1.0
            return
        }
        let gap = date.timeIntervalSince(last)
        guard gap >= 0, gap < Self.RESET_GAP else {
            keysPerSecond = 1.0
            return
        }
        let instantaneous = 1.0 / max(gap, 0.04)
        keysPerSecond = keysPerSecond * 0.7 + instantaneous * 0.3
    }

    /// Typing speed at `date`, decaying toward zero once typing pauses.
    func currentKeysPerSecond(at date: Date) -> Double {
        guard let last = lastKeyDate else { return 0 }
        let idle = date.timeIntervalSince(last)
        guard idle > 0.6 else { return keysPerSecond }
        return keysPerSecond * exp(-(idle - 0.6) * 2.5)
    }

    /// Normalized `[0.35, 1]` intensity used to scale a keystroke's glow.
    var intensity: Double {
        min(1.0, max(0.35, keysPerSecond / KeyboardPulseTuning.FULL_INTENSITY_KEYS_PER_SECOND))
    }
}
