import AppKit

/// Bootstraps background ping monitoring, Sparkle updater, notch overlay, and the reusable settings window.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings()
    let monitor = PingMonitor()
    private(set) lazy var updater: UpdateController = UpdateController(startingUpdater: !_isRunningUnderTests)

    private var _overlayController: NotchOverlayController?
    private var _settingsController: SettingsWindowController?

    private var _isRunningUnderTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        guard !_isRunningUnderTests else { return }

        // Initialize Sparkle updater on launch so automatic background checks run
        _ = updater

        let controller = NotchOverlayController(monitor: monitor, settings: settings)
        controller.start()
        _overlayController = controller

        _settingsController = SettingsWindowController(
            monitor: monitor,
            settings: settings,
            updater: updater
        )
        monitor.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !_isRunningUnderTests else { return false }
        showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        _overlayController?.stop()
    }

    func showSettings() {
        if _settingsController == nil {
            _settingsController = SettingsWindowController(
                monitor: monitor,
                settings: settings,
                updater: updater
            )
        }
        _settingsController?.show()
    }
}
