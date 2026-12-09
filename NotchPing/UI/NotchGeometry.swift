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

/// Computed stroke thickness, outset, and glow metrics derived from user appearance settings.
nonisolated struct NotchStrokeStyle: Equatable, Sendable {
    let coreLineWidth: CGFloat
    let beatCoreLineWidth: CGFloat
    let baseGlowLineWidth: CGFloat
    let beatGlowLineWidth: CGFloat
    let baseGlowBlur: CGFloat
    let glowOpacityScale: Double
    let beatGlowBlurScale: CGFloat
    let beatGlowBlurOffset: CGFloat
    let outset: CGFloat
    let topEdgeInset: CGFloat

    var isGlowEnabled: Bool {
        glowOpacityScale > 0.001
    }

    func beatGlowBlur(baseBlur: CGFloat) -> CGFloat {
        baseBlur * beatGlowBlurScale + beatGlowBlurOffset
    }

    static func resolve(strokeWidth: Double, glowIntensity: Double) -> NotchStrokeStyle {
        let clampedStroke = min(
            AppSettings.STROKE_WIDTH_RANGE.upperBound,
            max(AppSettings.STROKE_WIDTH_RANGE.lowerBound, strokeWidth)
        )
        let clampedGlow = min(
            AppSettings.GLOW_INTENSITY_RANGE.upperBound,
            max(AppSettings.GLOW_INTENSITY_RANGE.lowerBound, glowIntensity)
        )

        let core = CGFloat(clampedStroke)
        let extraStroke = max(0, core - CGFloat(AppSettings.DEFAULT_STROKE_WIDTH))
        let glowWidthScale = CGFloat(0.75 + 0.25 * clampedGlow)
        let blurScale = CGFloat(0.65 + 0.35 * clampedGlow)
        let blurOffset = extraStroke * 0.4

        return NotchStrokeStyle(
            coreLineWidth: core,
            beatCoreLineWidth: core * 1.3,
            baseGlowLineWidth: max(1.2, core * 2.4) * glowWidthScale,
            beatGlowLineWidth: max(1.4, core * 2.8) * glowWidthScale,
            baseGlowBlur: 1.5 * blurScale + blurOffset,
            glowOpacityScale: clampedGlow,
            beatGlowBlurScale: blurScale,
            beatGlowBlurOffset: blurOffset,
            outset: max(NotchGeometry.STROKE_OUTSET, core * 0.5),
            topEdgeInset: max(NotchGeometry.TOP_EDGE_INSET, core * 0.5)
        )
    }
}
