import AppKit
import CoreGraphics
import Foundation
import Observation
import OSLog

/// Input Monitoring permission state for `KeyboardPulseMonitor`.
nonisolated enum KeyboardPermissionStatus: Equatable, Sendable {
    case authorized
    case needed
}

/// Listens to system-wide key presses through a listen-only event tap and publishes keystroke
/// pulses for the notch. Only the physical key position is used; characters are never read,
/// logged, stored, or sent. macOS blocks the tap entirely while a password field has focus.
/// Requires the "Input Monitoring" permission.
@Observable
final class KeyboardPulseMonitor {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "KeyboardPulseMonitor")
    private static let _permissionMessage =
        "Allow NotchPing in System Settings › Privacy & Security › Input Monitoring, then click Check Again."

    private(set) var isRunning = false
    private(set) var permissionStatus: KeyboardPermissionStatus = CGPreflightListenEventAccess() ? .authorized : .needed
    private(set) var errorMessage: String?
    /// Keystrokes still visible on the notch (newest last).
    private(set) var recentKeystrokes: [KeyboardKeystroke] = []
    private(set) var typingRate = KeyboardTypingRate()

    @ObservationIgnored private var _tap: CFMachPort?
    @ObservationIgnored private var _runLoopSource: CFRunLoopSource?
    @ObservationIgnored private var _pruneTask: Task<Void, Never>?
    @ObservationIgnored private var _activeObserver: NSObjectProtocol?
    @ObservationIgnored private var _wantsRunning = false

    func setEnabled(_ enabled: Bool, promptIfNeeded: Bool = true) {
        if enabled {
            start(promptIfNeeded: promptIfNeeded)
        } else {
            stop()
        }
    }

    /// Re-checks Input Monitoring permission without prompting and starts the tap if it was waiting on it.
    @discardableResult
    func refreshPermissionAndResumeIfNeeded() -> Bool {
        let granted = CGPreflightListenEventAccess()
        permissionStatus = granted ? .authorized : .needed
        if granted, _wantsRunning, !isRunning {
            start(promptIfNeeded: false)
        }
        return granted
    }

    /// Explicitly asks macOS for Input Monitoring access (only on user action).
    func requestPermission() {
        let granted = CGPreflightListenEventAccess() || CGRequestListenEventAccess()
        permissionStatus = granted ? .authorized : .needed
        if granted {
            errorMessage = nil
            if _wantsRunning { start(promptIfNeeded: false) }
        } else {
            errorMessage = Self._permissionMessage
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func start(promptIfNeeded: Bool = false) {
        _wantsRunning = true
        _installActiveObserverIfNeeded()
        guard _tap == nil else { return }

        var granted = CGPreflightListenEventAccess()
        if !granted, promptIfNeeded {
            granted = CGRequestListenEventAccess()
        }
        guard granted else {
            permissionStatus = .needed
            errorMessage = Self._permissionMessage
            isRunning = false
            return
        }
        permissionStatus = .authorized

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: keyboardPulseTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            Self._logger.error("Keyboard event tap could not be created")
            errorMessage = Self._permissionMessage
            isRunning = false
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        _tap = tap
        _runLoopSource = source
        errorMessage = nil
        isRunning = true
    }

    func stop() {
        _wantsRunning = false
        _removeActiveObserver()
        if let tap = _tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = _runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        _tap = nil
        _runLoopSource = nil
        _pruneTask?.cancel()
        _pruneTask = nil
        isRunning = false
        errorMessage = nil
        recentKeystrokes = []
        typingRate = KeyboardTypingRate()
    }

    /// Fires a synthetic keystroke onto the notch so the user can preview a motion without typing.
    func triggerTestKeystroke(position: Double, action: KeyboardKeyAction) {
        _append(position: position, action: action, date: Date())
    }

    // MARK: - Event Tap

    fileprivate func handleKeyDown(keyCode: UInt16, isAutorepeat: Bool, flags: CGEventFlags) {
        guard isRunning, !isAutorepeat else { return }
        let position = KeyboardLayoutMap.position(forKeyCode: keyCode) ?? 0.5
        let action = KeyboardLayoutMap.action(forKeyCode: keyCode, flags: flags)
        _append(position: position, action: action, date: Date())
    }

    /// Modifier keys only arrive as flag changes; Caps Lock is the one that gets its own motion.
    fileprivate func handleFlagsChanged(keyCode: UInt16, flags: CGEventFlags) {
        guard isRunning, keyCode == KeyboardLayoutMap.KEY_CODE_CAPS_LOCK else { return }
        let position = KeyboardLayoutMap.position(forKeyCode: keyCode) ?? 0.0
        _append(position: position, action: .capsLock(isOn: flags.contains(.maskAlphaShift)), date: Date())
    }

    /// macOS disables a tap whose callback stalls or when secure input toggles; turn it back on.
    fileprivate func reenableTapIfNeeded() {
        guard let tap = _tap else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func _append(position: Double, action: KeyboardKeyAction, date: Date) {
        if action == .character {
            typingRate.register(at: date)
        }
        var keystrokes = recentKeystrokes.filter {
            date.timeIntervalSince($0.date) < KeyboardPulseTuning.KEYSTROKE_LIFETIME
        }
        keystrokes.append(
            KeyboardKeystroke(
                date: date,
                position: min(1.0, max(0.0, position)),
                action: action,
                intensity: typingRate.intensity
            )
        )
        // Cap the burst so key mashing cannot flood the renderer.
        if keystrokes.count > 24 {
            keystrokes.removeFirst(keystrokes.count - 24)
        }
        recentKeystrokes = keystrokes
        _schedulePrune()
    }

    /// Clears expired keystrokes once typing stops so the notch animation can pause.
    private func _schedulePrune() {
        _pruneTask?.cancel()
        _pruneTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(KeyboardPulseTuning.KEYSTROKE_LIFETIME + 0.05))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.recentKeystrokes = []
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
}

/// Event tap callback. The tap's run loop source is on the main run loop, so this runs on the main thread.
private nonisolated func keyboardPulseTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let address = UInt(bitPattern: refcon)

    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        MainActor.assumeIsolated {
            let monitor = Unmanaged<KeyboardPulseMonitor>
                .fromOpaque(UnsafeRawPointer(bitPattern: address)!)
                .takeUnretainedValue()
            monitor.reenableTapIfNeeded()
        }
    case .keyDown:
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let isAutorepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let flags = event.flags
        MainActor.assumeIsolated {
            let monitor = Unmanaged<KeyboardPulseMonitor>
                .fromOpaque(UnsafeRawPointer(bitPattern: address)!)
                .takeUnretainedValue()
            monitor.handleKeyDown(keyCode: keyCode, isAutorepeat: isAutorepeat, flags: flags)
        }
    case .flagsChanged:
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        MainActor.assumeIsolated {
            let monitor = Unmanaged<KeyboardPulseMonitor>
                .fromOpaque(UnsafeRawPointer(bitPattern: address)!)
                .takeUnretainedValue()
            monitor.handleFlagsChanged(keyCode: keyCode, flags: flags)
        }
    default:
        break
    }
    return Unmanaged.passUnretained(event)
}
