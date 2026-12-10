import AppKit
import SwiftUI

/// Manages the single reusable NotchPing Settings window for LSUIElement operation.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let _monitor: PingMonitor
    private let _agentMonitor: AgentMonitor
    private let _batteryMonitor: BatteryMonitor
    private let _hookInstaller: AgentHookInstaller
    private let _settings: AppSettings
    private let _updater: UpdateController
    private var _window: NSWindow?

    init(
        monitor: PingMonitor,
        agentMonitor: AgentMonitor,
        batteryMonitor: BatteryMonitor,
        hookInstaller: AgentHookInstaller,
        settings: AppSettings,
        updater: UpdateController
    ) {
        self._monitor = monitor
        self._agentMonitor = agentMonitor
        self._batteryMonitor = batteryMonitor
        self._hookInstaller = hookInstaller
        self._settings = settings
        self._updater = updater
        super.init()
    }

    func show() {
        if let existing = _window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsView(
            monitor: _monitor,
            agentMonitor: _agentMonitor,
            batteryMonitor: _batteryMonitor,
            hookInstaller: _hookInstaller,
            settings: _settings,
            updater: _updater
        )
        let hostingController = NSHostingController(rootView: rootView)

        let window = NSWindow(contentViewController: hostingController)
        window.title = "NotchPing Settings"
        window.styleMask = [.titled, .closable, .resizable]
        window.minSize = NSSize(width: 620, height: 460)
        window.setContentSize(NSSize(width: 680, height: 520))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        _window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // Always restore live notch signals when closing Settings so a preview never stays active.
        _settings.clearPreview()
        _settings.isPreviewingAppearance = false
    }
}
