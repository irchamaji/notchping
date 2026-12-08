import SwiftUI

/// Open winged path (`‾\_/‾`) hugging the outer edge of the MacBook physical notch
/// with smooth top shoulder flares extending horizontally to the left and right.
nonisolated struct NotchOutlineShape: Shape {
    let horizontalPadding: CGFloat
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let bottomCornerRadius: CGFloat
    let topCornerRadius: CGFloat
    let wingLength: CGFloat
    let outset: CGFloat
    let topEdgeInset: CGFloat

    func path(in rect: CGRect) -> Path {
        let left = horizontalPadding - outset
        let right = horizontalPadding + notchWidth + outset
        let top = topEdgeInset
        let bottom = notchHeight + outset
        let bottomRadius = bottomCornerRadius + outset
        let topRadius = min(topCornerRadius, max(2, (bottom - top - bottomRadius) * 0.6))

        let leftWingEnd = left - wingLength
        let rightWingEnd = right + wingLength

        var path = Path()
        path.move(to: CGPoint(x: leftWingEnd, y: top))
        path.addArc(
            tangent1End: CGPoint(x: left, y: top),
            tangent2End: CGPoint(x: left, y: bottom),
            radius: topRadius
        )
        path.addArc(
            tangent1End: CGPoint(x: left, y: bottom),
            tangent2End: CGPoint(x: right, y: bottom),
            radius: bottomRadius
        )
        path.addArc(
            tangent1End: CGPoint(x: right, y: bottom),
            tangent2End: CGPoint(x: right, y: top),
            radius: bottomRadius
        )
        path.addArc(
            tangent1End: CGPoint(x: right, y: top),
            tangent2End: CGPoint(x: rightWingEnd, y: top),
            radius: topRadius
        )
        path.addLine(to: CGPoint(x: rightWingEnd, y: top))
        return path
    }
}
