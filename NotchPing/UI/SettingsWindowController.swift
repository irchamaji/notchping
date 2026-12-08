import AppKit
import SwiftUI

/// Manages the single reusable NotchPing Settings window for LSUIElement operation.
final class SettingsWindowController {
    private let _monitor: PingMonitor
    private let _settings: AppSettings
    private let _updater: UpdateController
    private var _window: NSWindow?

    init(monitor: PingMonitor, settings: AppSettings, updater: UpdateController) {
        self._monitor = monitor
        self._settings = settings
        self._updater = updater
    }

    func show() {
        if let existing = _window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsView(
            monitor: _monitor,
            settings: _settings,
            updater: _updater
        )
        let hostingController = NSHostingController(rootView: rootView)

        let window = NSWindow(contentViewController: hostingController)
        window.title = "NotchPing Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()

        _window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
