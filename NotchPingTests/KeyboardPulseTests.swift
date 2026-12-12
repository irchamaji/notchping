import CoreGraphics
import Foundation
import Testing
@testable import NotchPing

@Suite("Keyboard Pulse Module")
struct KeyboardPulseTests {
    @Test("Left-hand keys map left of center and right-hand keys map right of center")
    func keyPositionsFollowPhysicalLayout() throws {
        let q = try #require(KeyboardLayoutMap.position(forKeyCode: 12))
        let a = try #require(KeyboardLayoutMap.position(forKeyCode: 0))
        let p = try #require(KeyboardLayoutMap.position(forKeyCode: 35))
        let l = try #require(KeyboardLayoutMap.position(forKeyCode: 37))
        let space = try #require(KeyboardLayoutMap.position(forKeyCode: 49))

        #expect(q < 0.25)
        #expect(a < 0.25)
        #expect(p > 0.7)
        #expect(l > 0.6)
        #expect(abs(space - 0.5) < 0.001)
        #expect(q < a) // Home row is offset right of the top row
    }

    @Test("Keys within a row increase left to right")
    func rowOrderIsMonotonic() throws {
        let homeRow: [UInt16] = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]
        let positions = try homeRow.map { try #require(KeyboardLayoutMap.position(forKeyCode: $0)) }
        #expect(positions == positions.sorted())
        #expect(Set(positions).count == positions.count)
    }

    @Test("Special keys get their own action and unknown keys have no position")
    func keyActions() {
        let none: CGEventFlags = []
        #expect(KeyboardLayoutMap.action(forKeyCode: 49, flags: none) == .space)
        #expect(KeyboardLayoutMap.action(forKeyCode: 51, flags: none) == .delete)
        #expect(KeyboardLayoutMap.action(forKeyCode: 36, flags: none) == .enter)
        #expect(KeyboardLayoutMap.action(forKeyCode: 48, flags: none) == .tab(reverse: false))
        #expect(KeyboardLayoutMap.action(forKeyCode: 48, flags: .maskShift) == .tab(reverse: true))
        #expect(KeyboardLayoutMap.action(forKeyCode: 123, flags: none) == .arrow(.left))
        #expect(KeyboardLayoutMap.action(forKeyCode: 126, flags: none) == .arrow(.up))
        #expect(KeyboardLayoutMap.action(forKeyCode: 0, flags: none) == .character)
        #expect(KeyboardLayoutMap.action(forKeyCode: 0, flags: .maskShift) == .character)
        #expect(KeyboardLayoutMap.position(forKeyCode: 122) == nil) // F1
    }

    @Test("⌘/⌃/⌥ combinations become shortcuts with copy and paste recognized")
    func shortcutActions() {
        let leftCommand = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x08)
        let rightCommand = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x10)

        guard case .shortcut(.copy, let copyModifiers) = KeyboardLayoutMap.action(forKeyCode: 8, flags: leftCommand) else {
            Issue.record("⌘C should be copy")
            return
        }
        #expect(copyModifiers.count == 1 && copyModifiers[0] < 0.5)

        guard case .shortcut(.paste, let pasteModifiers) = KeyboardLayoutMap.action(forKeyCode: 9, flags: rightCommand) else {
            Issue.record("⌘V should be paste")
            return
        }
        #expect(pasteModifiers.count == 1 && pasteModifiers[0] > 0.5)

        let optionCommand: CGEventFlags = [.maskCommand, .maskAlternate]
        guard case .shortcut(.other, let modifiers) = KeyboardLayoutMap.action(forKeyCode: 37, flags: optionCommand) else {
            Issue.record("⌥⌘L should be a generic shortcut")
            return
        }
        #expect(modifiers.count == 2)
        #expect(KeyboardLayoutMap.action(forKeyCode: 8, flags: [.maskCommand, .maskShift]).isShortcut)
        #expect(KeyboardLayoutMap.action(forKeyCode: 123, flags: .maskControl).isShortcut)
    }

    @Test("Keyboard positions map inside the visible notch path range")
    func pathMappingStaysVisible() {
        #expect(KeyboardPulseTuning.pathPosition(forKeyboardPosition: 0) == KeyboardPulseTuning.PATH_RANGE.lowerBound)
        #expect(KeyboardPulseTuning.pathPosition(forKeyboardPosition: 1) == KeyboardPulseTuning.PATH_RANGE.upperBound)
        #expect(abs(KeyboardPulseTuning.pathPosition(forKeyboardPosition: 0.5) - 0.5) < 0.0001)
        #expect(KeyboardPulseTuning.pathPosition(forKeyboardPosition: -3) == KeyboardPulseTuning.PATH_RANGE.lowerBound)
    }

    @Test("Pulse location defaults to the notch and persists")
    @MainActor
    func locationPersists() throws {
        let suiteName = "KeyboardPulseTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.keyboardPulseLocation == .notch)
        settings.keyboardPulseLocation = .screenBottom
        #expect(AppSettings(defaults: defaults).keyboardPulseLocation == .screenBottom)
    }

    @Test("Bottom line spans the full bottom screen edge")
    func bottomPanelFrame() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let frame = KeyboardBottomBarGeometry.panelFrame(in: screen)
        #expect(frame.minY == screen.minY)
        #expect(frame.minX == screen.minX)
        #expect(frame.width == screen.width)
    }

    @Test("Bottom line places keys at their own horizontal position")
    func bottomLineMapping() throws {
        let a = try #require(KeyboardLayoutMap.position(forKeyCode: 0))
        let l = try #require(KeyboardLayoutMap.position(forKeyCode: 37))
        #expect(KeyboardPulseSurface.bottomLine.pathPosition(forKeyboardPosition: a) == a)
        #expect(KeyboardPulseSurface.bottomLine.pathPosition(forKeyboardPosition: l) == l)
        // The notch squeezes keys into its visible middle; the line does not.
        #expect(KeyboardPulseSurface.notch.pathPosition(forKeyboardPosition: a) > a)
    }

    @Test("Typing rate rises with fast typing, decays when idle, and resets after a pause")
    func typingRate() {
        var rate = KeyboardTypingRate()
        let start = Date(timeIntervalSince1970: 1_000)
        for index in 0..<20 {
            rate.register(at: start.addingTimeInterval(Double(index) * 0.1))
        }
        let last = start.addingTimeInterval(1.9)
        #expect(rate.keysPerSecond > 8)
        #expect(rate.intensity > 0.9)
        #expect(rate.currentKeysPerSecond(at: last.addingTimeInterval(0.3)) == rate.keysPerSecond)
        #expect(rate.currentKeysPerSecond(at: last.addingTimeInterval(3)) < 0.1)

        rate.register(at: last.addingTimeInterval(5))
        #expect(rate.keysPerSecond == 1.0)
        #expect(rate.intensity == 0.35)
    }
}
