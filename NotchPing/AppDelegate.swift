import AppKit

/// Bootstraps background ping monitoring, AI agent watchers, notch overlay & alert panel, Sparkle updater, and Settings.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings()
    let monitor = PingMonitor()
    let agentMonitor = AgentMonitor()
    let batteryMonitor = BatteryMonitor()
    let musicBeatMonitor = MusicBeatMonitor()
    let keyboardPulseMonitor = KeyboardPulseMonitor()
    let soundPlayer = AlertSoundPlayer()
    private(set) lazy var herdrMonitor = HerdrMonitor(agentMonitor: agentMonitor)
    private(set) lazy var hookInstaller = AgentHookInstaller(socketPath: agentMonitor.socketPath)
    private(set) lazy var updater: UpdateController = UpdateController(startingUpdater: !_isRunningUnderTests)
    private(set) lazy var signalCoordinator = NotchSignalCoordinator(
        monitor: monitor,
        agentMonitor: agentMonitor,
        batteryMonitor: batteryMonitor,
        settings: settings
    )

    private var _overlayController: NotchOverlayController?
    private var _keyboardBottomOverlayController: KeyboardBottomOverlayController?
    private var _alertController: NotchAlertController?
    private var _settingsController: SettingsWindowController?

    private var _isRunningUnderTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        guard !_isRunningUnderTests else { return }

        // Initialize Sparkle updater on launch so automatic background checks run
        _ = updater

        let controller = NotchOverlayController(
            coordinator: signalCoordinator,
            settings: settings,
            musicBeatMonitor: musicBeatMonitor,
            keyboardPulseMonitor: keyboardPulseMonitor
        )
        controller.start()

        musicBeatMonitor.updateTuning(settings.musicBeatTuning)
        settings.onMusicBeatEnabledChange = { [weak self] enabled in
            self?.musicBeatMonitor.setEnabled(enabled)
        }
        settings.onMusicBeatTuningChange = { [weak self] tuning in
            self?.musicBeatMonitor.updateTuning(tuning)
        }
        if settings.musicBeatEnabled {
            musicBeatMonitor.start()
        }
        let keyboardBottomOverlay = KeyboardBottomOverlayController(
            settings: settings,
            keyboardPulseMonitor: keyboardPulseMonitor
        )
        _keyboardBottomOverlayController = keyboardBottomOverlay
        settings.onKeyboardPulseEnabledChange = { [weak self] enabled in
            self?.keyboardPulseMonitor.setEnabled(enabled, promptIfNeeded: true)
            self?._keyboardBottomOverlayController?.sync()
        }
        settings.onKeyboardPulseLocationChange = { [weak self] _ in
            self?._keyboardBottomOverlayController?.sync()
        }
        if settings.keyboardPulseEnabled {
            keyboardPulseMonitor.start(promptIfNeeded: false)
        }
        keyboardBottomOverlay.sync()
        _overlayController = controller

        let alertController = NotchAlertController(
            coordinator: signalCoordinator,
            settings: settings,
            soundPlayer: soundPlayer
        )
        alertController.onOpenSettings = { [weak self] in
            self?.showSettings(pane: .aiAgents)
        }
        alertController.onActivateAlert = { alert in
            AgentActivator.activate(alert)
        }
        alertController.canActivateAlert = { alert in
            AgentActivator.canActivate(alert)
        }
        alertController.start()
        _alertController = alertController

        agentMonitor.onAlertEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .post(let alert, let stamp):
                self._alertController?.push(alert, stamp: stamp)
            case .clear(let terminal, let stamp):
                self._alertController?.clear(terminal, stamp: stamp)
            case .clearAll:
                self._alertController?.clearAll()
            }
        }

        _settingsController = _makeSettingsController()
        monitor.start()

        if settings.aiAgentsEnabled {
            try? hookInstaller.ensureHelperScriptsInstalled()
            agentMonitor.start()
            if settings.herdrMonitorEnabled {
                herdrMonitor.start()
            }
        }

        if settings.batteryEnabled {
            batteryMonitor.start()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !_isRunningUnderTests else { return false }
        showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        herdrMonitor.stop()
        agentMonitor.stop()
        batteryMonitor.stop()
        musicBeatMonitor.stop()
        keyboardPulseMonitor.stop()
        soundPlayer.stop()
        _alertController?.stop()
        _overlayController?.stop()
        _keyboardBottomOverlayController?.stop()
    }

    func syncAgentMonitorState() {
        if settings.aiAgentsEnabled {
            try? hookInstaller.ensureHelperScriptsInstalled()
            agentMonitor.start()
            if settings.herdrMonitorEnabled {
                herdrMonitor.start()
            } else {
                herdrMonitor.stop()
            }
        } else {
            herdrMonitor.stop()
            agentMonitor.stop()
        }
    }

    func showSettings() {
        showSettings(pane: nil)
    }

    func showSettings(pane: SettingsView.SettingsPane?) {
        if _settingsController == nil {
            _settingsController = _makeSettingsController()
        }
        _settingsController?.show(pane: pane)
    }

    private func _makeSettingsController() -> SettingsWindowController {
        SettingsWindowController(
            signalCoordinator: signalCoordinator,
            monitor: monitor,
            agentMonitor: agentMonitor,
            herdrMonitor: herdrMonitor,
            batteryMonitor: batteryMonitor,
            musicBeatMonitor: musicBeatMonitor,
            keyboardPulseMonitor: keyboardPulseMonitor,
            hookInstaller: hookInstaller,
            soundPlayer: soundPlayer,
            settings: settings,
            updater: updater,
            onPreviewAlert: { [weak self] blocked in
                self?._alertController?.preview(blocked: blocked)
            }
        )
    }
}
