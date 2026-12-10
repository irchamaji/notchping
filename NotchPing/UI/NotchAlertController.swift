import AppKit
import OSLog
import SwiftUI

/// Manages the interactive expanding `NotchAlertPanel`, screen geometry updates,
/// fullscreen auto-hide, sound playback, and SkyLight Space pinning.
final class NotchAlertController {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "NotchAlertController")

    let model: NotchAlertModel
    private let _coordinator: NotchSignalCoordinator
    private let _settings: AppSettings
    private let _soundPlayer: AlertSoundPlayer
    private let _fullscreenDetector = FullscreenDetector()
    private let _skyLightHost = SkyLightSpaceHost()

    private var _panel: NotchAlertPanel?
    private var _screenObserver: NSObjectProtocol?
    private var _activeGeometry: NotchGeometry?

    var onOpenSettings: () -> Void = {}
    var onActivateAlert: (AgentAlert) -> Void = { _ in }
    var canActivateAlert: (AgentAlert) -> Bool = { _ in false }

    init(
        coordinator: NotchSignalCoordinator,
        settings: AppSettings,
        soundPlayer: AlertSoundPlayer,
        model: NotchAlertModel = NotchAlertModel()
    ) {
        self._coordinator = coordinator
        self._settings = settings
        self._soundPlayer = soundPlayer
        self.model = model

        model.durationForAlert = { [weak settings] alert in
            settings?.alertDuration(for: alert) ?? (alert.blocked ? 12 : 6)
        }
        model.onShow = { [weak self] in
            self?._coordinator.isExpandingAlertActive = true
            self?._placeAndShowPanel()
        }
        model.onIdle = { [weak self] in
            self?._coordinator.isExpandingAlertActive = false
            self?._panel?.orderOut(nil)
        }
        model.onSound = { [weak self] alert in
            guard let self else { return }
            self._soundPlayer.play(for: alert, settings: self._settings)
        }
        model.onSettings = { [weak self] in
            self?.onOpenSettings()
        }
        model.onActivate = { [weak self] alert in
            self?.onActivateAlert(alert)
        }
        model.canActivate = { [weak self] alert in
            self?.canActivateAlert(alert) ?? false
        }
    }

    func start() {
        _fullscreenDetector.onChange = { [weak self] isFullscreen in
            self?._applyFullscreen(isFullscreen)
        }
        _installScreenObserver()
        _rebuildGeometry()
    }

    func stop() {
        _fullscreenDetector.onChange = nil
        if let observer = _screenObserver {
            NotificationCenter.default.removeObserver(observer)
            _screenObserver = nil
        }
        _fullscreenDetector.stop()
        model.hideImmediately()
        _panel?.orderOut(nil)
        _panel = nil
        _skyLightHost.teardown()
    }

    func push(_ alert: AgentAlert, stamp: Double = 0) {
        guard _settings.showsAlert(alert) else {
            if !alert.preview {
                model.clear(alert.terminal, stamp: stamp)
            }
            return
        }
        guard !_fullscreenDetector.isFullscreenActive || alert.preview else {
            return
        }
        guard _activeGeometry != nil else {
            Self._logger.debug("No notch display detected; skipping expanding alert")
            return
        }
        model.push(alert, stamp: stamp)
    }

    func clear(_ terminal: String, stamp: Double = 0) {
        model.clear(terminal, stamp: stamp)
    }

    func clearAll() {
        model.clearAll()
    }

    func preview(blocked: Bool) {
        let alert = AgentAlert(
            kind: blocked ? "blocked" : "done",
            agent: "Claude Code",
            space: "Preview",
            tab: "",
            message: blocked
                ? "This is how a question looks and sounds."
                : "This is how a finished task looks and sounds.",
            terminal: "preview",
            source: "preview",
            agentKind: .claude
        )
        push(alert)
    }

    private func _installScreenObserver() {
        guard _screenObserver == nil else { return }
        _screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?._rebuildGeometry()
            }
        }
    }

    private func _rebuildGeometry() {
        guard let (_, geometry) = NotchGeometry.primaryNotchScreen() else {
            _activeGeometry = nil
            _fullscreenDetector.stop()
            model.hideImmediately()
            _panel?.orderOut(nil)
            _panel = nil
            _skyLightHost.teardown()
            return
        }

        _activeGeometry = geometry
        model.notchSize = geometry.notchRect.size

        _fullscreenDetector.start(screenFrame: geometry.screenFrame)
        _fullscreenDetector.update(screenFrame: geometry.screenFrame)

        if let panel = _panel, panel.isVisible {
            panel.setFrame(_panelFrame(for: geometry), display: true)
            _skyLightHost.pin(panel)
        }
    }

    private func _placeAndShowPanel() {
        guard !_fullscreenDetector.isFullscreenActive || (model.current?.preview == true),
              let (_, geometry) = NotchGeometry.primaryNotchScreen() else {
            return
        }

        _activeGeometry = geometry
        model.notchSize = geometry.notchRect.size
        let frame = _panelFrame(for: geometry)

        let panel: NotchAlertPanel
        if let existing = _panel {
            existing.setFrame(frame, display: true)
            panel = existing
        } else {
            let created = NotchAlertPanel(contentRect: frame)
            let hostingView = ClickHostingView(
                rootView: NotchAlertView(
                    model: model,
                    coordinator: _coordinator,
                    settings: _settings
                )
            )
            created.contentView = hostingView
            if let player = model.animator as? NotchAlertPlayer {
                player.view = hostingView
            }
            _panel = created
            panel = created
        }

        panel.orderFrontRegardless()
        _skyLightHost.pin(panel)
    }

    private func _panelFrame(for geometry: NotchGeometry) -> CGRect {
        let size = CGSize(
            width: NotchAlertView.width + 60,
            height: geometry.notchRect.height + NotchAlertView.maxBody + 44
        )
        return CGRect(
            x: geometry.notchRect.midX - size.width / 2,
            y: geometry.screenFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    private func _applyFullscreen(_ isFullscreen: Bool) {
        if isFullscreen {
            model.hideImmediately()
            _panel?.orderOut(nil)
        }
    }
}
