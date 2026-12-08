import AppKit
import CoreGraphics

/// Pure geometric description of a MacBook display's physical notch and overlay bounds.
nonisolated struct NotchGeometry: Equatable, Sendable {
    static let WING_LENGTH: CGFloat = 60
    static let HORIZONTAL_PADDING: CGFloat = WING_LENGTH + 18
    static let BOTTOM_PADDING: CGFloat = 42
    static let STROKE_OUTSET: CGFloat = 0.25
    static let TOP_CORNER_RADIUS: CGFloat = 7.0
    static let TOP_EDGE_INSET: CGFloat = 0.5

    let screenFrame: CGRect
    let notchRect: CGRect
    let panelFrame: CGRect
    let hoverHitRect: CGRect
    let bottomCornerRadius: CGFloat

    /// Computes notch geometry from raw screen metrics. Returns `nil` for screens without a notch.
    static func from(
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryTopLeft: CGRect?,
        auxiliaryTopRight: CGRect?
    ) -> NotchGeometry? {
        guard safeAreaTop > 0,
              let leftArea = auxiliaryTopLeft,
              let rightArea = auxiliaryTopRight else {
            return nil
        }

        let notchMinX = leftArea.maxX
        let notchMaxX = rightArea.minX
        let notchWidth = notchMaxX - notchMinX
        guard notchWidth > 20 else { return nil }

        let notchHeight = safeAreaTop
        let notchRect = CGRect(
            x: notchMinX,
            y: screenFrame.maxY - notchHeight,
            width: notchWidth,
            height: notchHeight
        )

        let panelFrame = CGRect(
            x: notchRect.minX - HORIZONTAL_PADDING,
            y: notchRect.minY - BOTTOM_PADDING,
            width: notchRect.width + HORIZONTAL_PADDING * 2,
            height: notchRect.height + BOTTOM_PADDING
        )

        // Slightly forgiving hit zone around the physical notch so hovering feels natural.
        let hoverHitRect = CGRect(
            x: notchRect.minX - 10,
            y: notchRect.minY - 8,
            width: notchRect.width + 20,
            height: notchRect.height + 12
        )

        let bottomCornerRadius = min(11, max(8, notchHeight * 0.30))

        return NotchGeometry(
            screenFrame: screenFrame,
            notchRect: notchRect,
            panelFrame: panelFrame,
            hoverHitRect: hoverHitRect,
            bottomCornerRadius: bottomCornerRadius
        )
    }

    @MainActor
    static func from(screen: NSScreen) -> NotchGeometry? {
        from(
            screenFrame: screen.frame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryTopLeft: screen.auxiliaryTopLeftArea,
            auxiliaryTopRight: screen.auxiliaryTopRightArea
        )
    }

    @MainActor
    static func primaryNotchScreen() -> (screen: NSScreen, geometry: NotchGeometry)? {
        for screen in NSScreen.screens {
            if let geometry = from(screen: screen) {
                return (screen, geometry)
            }
        }
        return nil
    }
}
