import AppKit
import SwiftUI

/// Manages the single reusable NotchPing Settings window for LSUIElement operation.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let _signalCoordinator: NotchSignalCoordinator
    private let _monitor: PingMonitor
    private let _agentMonitor: AgentMonitor
    private let _herdrMonitor: HerdrMonitor
    private let _batteryMonitor: BatteryMonitor
    private let _musicBeatMonitor: MusicBeatMonitor
    private let _keyboardPulseMonitor: KeyboardPulseMonitor
    private let _hookInstaller: AgentHookInstaller
    private let _soundPlayer: AlertSoundPlayer
    private let _settings: AppSettings
    private let _updater: UpdateController
    private let _onPreviewAlert: (Bool) -> Void
    private let _router = SettingsRouter()
    private var _window: NSWindow?

    init(
        signalCoordinator: NotchSignalCoordinator,
        monitor: PingMonitor,
        agentMonitor: AgentMonitor,
        herdrMonitor: HerdrMonitor,
        batteryMonitor: BatteryMonitor,
        musicBeatMonitor: MusicBeatMonitor,
        keyboardPulseMonitor: KeyboardPulseMonitor,
        hookInstaller: AgentHookInstaller,
        soundPlayer: AlertSoundPlayer,
        settings: AppSettings,
        updater: UpdateController,
        onPreviewAlert: @escaping (Bool) -> Void
    ) {
        self._signalCoordinator = signalCoordinator
        self._monitor = monitor
        self._agentMonitor = agentMonitor
        self._herdrMonitor = herdrMonitor
        self._batteryMonitor = batteryMonitor
        self._musicBeatMonitor = musicBeatMonitor
        self._keyboardPulseMonitor = keyboardPulseMonitor
        self._hookInstaller = hookInstaller
        self._soundPlayer = soundPlayer
        self._settings = settings
        self._updater = updater
        self._onPreviewAlert = onPreviewAlert
        super.init()
    }

    func show(pane: SettingsView.SettingsPane? = nil) {
        if let pane {
            _router.selectedPane = pane
        }
        if let existing = _window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsView(
            signalCoordinator: _signalCoordinator,
            monitor: _monitor,
            agentMonitor: _agentMonitor,
            herdrMonitor: _herdrMonitor,
            batteryMonitor: _batteryMonitor,
            musicBeatMonitor: _musicBeatMonitor,
            keyboardPulseMonitor: _keyboardPulseMonitor,
            hookInstaller: _hookInstaller,
            soundPlayer: _soundPlayer,
            settings: _settings,
            updater: _updater,
            router: _router,
            onPreviewAlert: _onPreviewAlert
        )
        let hostingController = NSHostingController(rootView: rootView)

        let window = NSWindow(contentViewController: hostingController)
        window.title = "NotchPing Settings"
        window.styleMask = [.titled, .closable, .resizable]
        window.minSize = NSSize(width: 640, height: 480)
        window.setContentSize(NSSize(width: 700, height: 560))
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
