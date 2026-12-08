import CoreGraphics
import Testing
@testable import NotchPing

@Suite("Notch Geometry")
struct NotchGeometryTests {
    @Test("Returns nil on displays without a notch")
    func nonNotchDisplayReturnsNil() {
        let geometry = NotchGeometry.from(
            screenFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            safeAreaTop: 0,
            auxiliaryTopLeft: nil,
            auxiliaryTopRight: nil
        )
        #expect(geometry == nil)
    }

    @Test("Computes notch, overlay panel, and hover rects accurately on notched MacBook")
    func notchedMacBookGeometry() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let leftAux = CGRect(x: 0, y: 950, width: 660, height: 32)
        let rightAux = CGRect(x: 852, y: 950, width: 660, height: 32)

        let geometry = NotchGeometry.from(
            screenFrame: screen,
            safeAreaTop: 32,
            auxiliaryTopLeft: leftAux,
            auxiliaryTopRight: rightAux
        )

        #expect(geometry != nil)
        #expect(geometry?.notchRect == CGRect(x: 660, y: 950, width: 192, height: 32))
        #expect(geometry?.panelFrame.minX == 660 - NotchGeometry.HORIZONTAL_PADDING)
        #expect(geometry?.panelFrame.maxX == 852 + NotchGeometry.HORIZONTAL_PADDING)
        #expect(NotchGeometry.HORIZONTAL_PADDING > NotchGeometry.WING_LENGTH)
        #expect(geometry?.panelFrame.maxY == 982)
        #expect(geometry?.hoverHitRect.contains(CGPoint(x: 756, y: 966)) == true)
    }
}
