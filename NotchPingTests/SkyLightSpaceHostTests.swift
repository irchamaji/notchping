import AppKit
import Testing
@testable import NotchPing

@Suite("SkyLight Space Pinning")
struct SkyLightSpaceHostTests {
    @Test("Panel includes fullScreenAuxiliary and disables window animations for fallback")
    func panelFallbackBehavior() {
        let panel = NotchOverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40))
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.stationary))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.collectionBehavior.contains(.ignoresCycle))
        #expect(panel.animationBehavior == .none)
    }

    @Test("Falls back cleanly when SkyLight framework cannot be loaded")
    func missingFrameworkFallsBackGracefully() {
        let host = SkyLightSpaceHost(frameworkPath: "/nonexistent/SkyLight.framework/SkyLight")
        let panel = NotchOverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 10, height: 10))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        defer {
            panel.orderOut(nil)
            host.teardown()
        }

        #expect(host.pin(panel) == false)
        #expect(host.isSpaceActive == false)
    }

    @Test("Pins overlay panel into an active SkyLight space and tears down cleanly")
    func pinsAndTearsDownSkyLightSpace() {
        let host = SkyLightSpaceHost()
        let panel = NotchOverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 10, height: 10))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        defer {
            panel.orderOut(nil)
            host.teardown()
        }

        let pinned = host.pin(panel)
        #expect(pinned == true)
        #expect(host.isSpaceActive == true)
        #expect(host.pin(panel) == true)

        host.teardown()
        #expect(host.isSpaceActive == false)
    }
}
