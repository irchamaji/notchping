import AppKit
import SwiftUI

/// A straight hairline across the full bottom edge of the screen. A MacBook keyboard spans roughly
/// the width of its display, so each key's pulse lands right above the key itself.
nonisolated enum KeyboardBottomBarGeometry {
    /// Panel height: room above the line for the glow blur.
    static let PANEL_HEIGHT: CGFloat = 36
    /// Distance from the bottom screen edge to the line, so the core stroke is not clipped.
    static let LINE_INSET: CGFloat = 1.0

    /// Panel frame spanning the bottom edge of `screenFrame` (over the Dock, which it never blocks).
    static func panelFrame(in screenFrame: CGRect) -> CGRect {
        CGRect(x: screenFrame.minX, y: screenFrame.minY, width: screenFrame.width, height: PANEL_HEIGHT)
    }

    static func linePath(in size: CGSize) -> Path {
        var path = Path()
        let y = size.height - LINE_INSET
        path.move(to: CGPoint(x: 0, y: y))
        path.addLine(to: CGPoint(x: size.width, y: y))
        return path
    }
}

/// Click-through overlay along the bottom of the screen that shows keyboard pulses
/// when the Keyboard module's location is set to Bottom of Screen.
struct KeyboardBottomOverlayView: View {
    let settings: AppSettings
    let keyboardPulseMonitor: KeyboardPulseMonitor

    @Environment(\.accessibilityReduceMotion) private var _reduceMotion

    var body: some View {
        let strokeStyle = NotchStrokeStyle.resolve(
            strokeWidth: settings.strokeWidth,
            glowIntensity: settings.glowIntensity
        )

        ZStack {
            if !keyboardPulseMonitor.recentKeystrokes.isEmpty, !_reduceMotion {
                let keystrokes = keyboardPulseMonitor.recentKeystrokes
                let style = settings.keyboardPulseStyle
                let keyColor = settings.keyboardKeyColor
                let shortcutColor = settings.keyboardShortcutColor
                let glowScale = settings.keyboardGlowScale
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                    Canvas(opaque: false, rendersAsynchronously: false) { graphics, canvasSize in
                        NotchPulseRenderer.drawKeyboardPulses(
                            fullPath: KeyboardBottomBarGeometry.linePath(in: canvasSize),
                            in: &graphics,
                            date: context.date,
                            style: style,
                            keystrokes: keystrokes,
                            keyColor: keyColor,
                            shortcutColor: shortcutColor,
                            glowScale: glowScale,
                            strokeStyle: strokeStyle,
                            surface: .bottomLine
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}

/// Shows the bottom-of-screen keyboard overlay while the Keyboard module's location is `.screenBottom`.
/// Uses the built-in (notch) display when present, otherwise the main display.
final class KeyboardBottomOverlayController {
    private let _settings: AppSettings
    private let _keyboardPulseMonitor: KeyboardPulseMonitor
    private let _skyLightHost = SkyLightSpaceHost()
    private var _panel: NotchOverlayPanel?
    private var _screenObserver: NSObjectProtocol?

    init(settings: AppSettings, keyboardPulseMonitor: KeyboardPulseMonitor) {
        self._settings = settings
        self._keyboardPulseMonitor = keyboardPulseMonitor
    }

    /// Creates or removes the panel to match the current settings.
    func sync() {
        if _settings.keyboardPulseEnabled && _settings.keyboardPulseLocation == .screenBottom {
            _show()
        } else {
            stop()
        }
    }

    func stop() {
        if let observer = _screenObserver {
            NotificationCenter.default.removeObserver(observer)
            _screenObserver = nil
        }
        _panel?.orderOut(nil)
        _panel = nil
        _skyLightHost.teardown()
    }

    private func _show() {
        guard let screen = NotchGeometry.primaryNotchScreen()?.screen ?? NSScreen.main else { return }
        let frame = KeyboardBottomBarGeometry.panelFrame(in: screen.frame)

        if let panel = _panel {
            panel.setFrame(frame, display: true)
        } else {
            let panel = NotchOverlayPanel(contentRect: frame)
            panel.contentView = NSHostingView(
                rootView: KeyboardBottomOverlayView(settings: _settings, keyboardPulseMonitor: _keyboardPulseMonitor)
            )
            _panel = panel
            panel.orderFrontRegardless()
            _skyLightHost.pin(panel)
        }

        if _screenObserver == nil {
            _screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.sync()
                }
            }
        }
    }
}
