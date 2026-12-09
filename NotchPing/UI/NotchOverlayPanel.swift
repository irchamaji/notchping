import AppKit

/// Transparent, non-activating, click-through overlay panel positioned around the MacBook notch.
final class NotchOverlayPanel: NSPanel {
    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        // Above the standard menu bar; SkyLightSpaceHost anchors this panel to an absolute Space
        // so it stays fixed to the notch during Space swipes, while `.fullScreenAuxiliary` acts as
        // the AppKit fallback and FullscreenDetector handles auto-hiding over fullscreen content.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
