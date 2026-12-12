import AppKit
import OSLog
import SwiftUI

/// Owns the notch overlay panel lifecycle, display reconfiguration, and fullscreen auto-hide.
final class NotchOverlayController {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "NotchOverlayController")

    private let _coordinator: NotchSignalCoordinator
    private let _settings: AppSettings
    private let _musicBeatMonitor: MusicBeatMonitor
    private let _keyboardPulseMonitor: KeyboardPulseMonitor
    private let _hoverMonitor = NotchHoverMonitor()
    private let _fullscreenDetector = FullscreenDetector()
    private let _skyLightHost = SkyLightSpaceHost()

    private var _panel: NotchOverlayPanel?
    private var _screenObserver: NSObjectProtocol?

    init(
        coordinator: NotchSignalCoordinator,
        settings: AppSettings,
        musicBeatMonitor: MusicBeatMonitor,
        keyboardPulseMonitor: KeyboardPulseMonitor
    ) {
        self._coordinator = coordinator
        self._settings = settings
        self._musicBeatMonitor = musicBeatMonitor
        self._keyboardPulseMonitor = keyboardPulseMonitor
    }

    func start() {
        _fullscreenDetector.onChange = { [weak self] isFullscreen in
            self?._applyVisibility(isFullscreen: isFullscreen)
        }
        _installScreenObserver()
        _rebuildOverlay()
    }

    func stop() {
        _fullscreenDetector.onChange = nil
        if let observer = _screenObserver {
            NotificationCenter.default.removeObserver(observer)
            _screenObserver = nil
        }
        _hoverMonitor.stop()
        _fullscreenDetector.stop()
        _panel?.orderOut(nil)
        _panel = nil
        _skyLightHost.teardown()
    }

    private func _installScreenObserver() {
        guard _screenObserver == nil else { return }
        _screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?._rebuildOverlay()
            }
        }
    }

    private func _rebuildOverlay() {
        guard let (_, geometry) = NotchGeometry.primaryNotchScreen() else {
            Self._logger.info("No notch display detected; hiding notch overlay")
            _hoverMonitor.stop()
            _fullscreenDetector.stop()
            _panel?.orderOut(nil)
            _panel = nil
            _skyLightHost.teardown()
            return
        }

        Self._logger.info(
            "Positioning notch overlay at width=\(geometry.notchRect.width, privacy: .public) height=\(geometry.notchRect.height, privacy: .public)"
        )

        let rootView = NotchOverlayView(
            coordinator: _coordinator,
            settings: _settings,
            hoverMonitor: _hoverMonitor,
            musicBeatMonitor: _musicBeatMonitor,
            keyboardPulseMonitor: _keyboardPulseMonitor,
            geometry: geometry
        )

        if let existingPanel = _panel {
            existingPanel.setFrame(geometry.panelFrame, display: true)
            existingPanel.contentView = NSHostingView(rootView: rootView)
        } else {
            let panel = NotchOverlayPanel(contentRect: geometry.panelFrame)
            panel.contentView = NSHostingView(rootView: rootView)
            _panel = panel
        }

        _hoverMonitor.start(hitRect: geometry.hoverHitRect)
        _hoverMonitor.update(hitRect: geometry.hoverHitRect)
        _fullscreenDetector.start(screenFrame: geometry.screenFrame)
        _fullscreenDetector.update(screenFrame: geometry.screenFrame)
        _applyVisibility(isFullscreen: _fullscreenDetector.isFullscreenActive)
    }

    private func _applyVisibility(isFullscreen: Bool) {
        guard let panel = _panel else { return }
        if isFullscreen {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
            _skyLightHost.pin(panel)
        }
    }
}
