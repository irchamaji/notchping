import Foundation
import SwiftUI
import Testing
@testable import NotchPing

@Suite("Notch Alert Model")
@MainActor
struct NotchAlertModelTests {
    private func alert(_ kind: String, _ terminal: String, message: String = "") -> AgentAlert {
        AgentAlert(kind: kind, agent: "Claude", space: "ping", tab: "", message: message, terminal: terminal)
    }

    @Test("Opens, promotes urgent alert over finished, and closes cleanly")
    func opensPromotesAndClosesCleanly() {
        let animator = FakeAnimator()
        let model = NotchAlertModel(animator: animator)
        model.revealDelaySeconds = 0

        var showCount = 0
        var idleCount = 0
        var soundedIDs: [UUID] = []
        model.onShow = { showCount += 1 }
        model.onIdle = { idleCount += 1 }
        model.onSound = { soundedIDs.append($0.id) }

        let doneAlert = alert("done", "t1")
        model.push(doneAlert)

        #expect(showCount == 1)
        #expect(model.stage == .expanded)
        #expect(model.current?.id == doneAlert.id)
        #expect(soundedIDs == [doneAlert.id])

        animator.finish()
        #expect(abs(model.progress - 1.0) < 0.001)

        // Blocked alert interrupts done alert in place without closing first.
        let blockedAlert = alert("blocked", "t2")
        model.push(blockedAlert)
        #expect(model.stage == .expanded)
        #expect(model.current?.id == blockedAlert.id)
        #expect(model.waiting == 1)
        #expect(soundedIDs == [doneAlert.id, blockedAlert.id])

        // Clearing blocked returns to the waiting done alert, which does NOT sound a second time.
        model.clear("t2")
        #expect(model.current?.id == doneAlert.id)
        #expect(model.waiting == 0)
        #expect(soundedIDs == [doneAlert.id, blockedAlert.id])

        // Dismissing final alert animates close and transitions back to hidden/idle.
        model.dismiss()
        #expect(model.stage == .hidden)
        #expect(model.isClosing)

        animator.finish()
        #expect(!model.isClosing)
        #expect(model.current == nil)
        #expect(model.progress == 0.0)
        #expect(idleCount == 1)
    }

    @Test("Recovers cleanly when new alert interrupts an active close animation")
    func recoversWhenNewAlertInterruptsActiveClose() {
        let animator = FakeAnimator()
        let model = NotchAlertModel(animator: animator)
        model.revealDelaySeconds = 0

        let first = alert("done", "t1")
        model.push(first)
        animator.finish()
        #expect(model.progress == 1.0)

        model.dismiss()
        #expect(model.stage == .hidden)
        #expect(model.isClosing)
        animator.advance(toFraction: 0.5)
        let midProgress = model.progress
        #expect(midProgress > 0 && midProgress < 1)

        // New alert arrives mid-close: must stop closing and re-open smoothly without getting stuck.
        let second = alert("blocked", "t2")
        model.push(second)
        #expect(!model.isClosing)
        #expect(model.stage == .expanded)
        #expect(model.current?.id == second.id)

        animator.finish()
        #expect(model.progress == 1.0)
        #expect(!model.isClosing)
    }

    @Test("Clears cleanly when dismissed during pre-reveal frame delay")
    func clearsDuringPreRevealDelay() async throws {
        let animator = FakeAnimator()
        let model = NotchAlertModel(animator: animator)
        model.revealDelaySeconds = 0.05

        var idleCount = 0
        model.onIdle = { idleCount += 1 }

        model.push(alert("done", "t1"))
        #expect(model.stage == .hidden)
        #expect(model.current != nil)
        #expect(model.progress == 0.0)

        // Clear immediately before the 50ms reveal fires.
        model.clear("t1")
        #expect(model.stage == .hidden)
        #expect(!model.isClosing)
        #expect(model.current == nil)
        #expect(idleCount == 1)

        // Even after waiting past the reveal delay, the cancelled reveal must not resurrect the alert.
        try await Task.sleep(for: .milliseconds(80))
        #expect(model.stage == .hidden)
        #expect(model.current == nil)
    }

    @Test("Holds current alert while pointer hovers and promotes when pointer leaves")
    func holdsWhileHovering() {
        let animator = FakeAnimator()
        let model = NotchAlertModel(animator: animator)
        model.revealDelaySeconds = 0

        let doneAlert = alert("done", "t1")
        model.push(doneAlert)
        animator.finish()

        model.hover(true)
        #expect(model.isHeld)

        let blockedAlert = alert("blocked", "t2")
        model.push(blockedAlert)
        #expect(model.current?.id == doneAlert.id)
        #expect(model.waiting == 1)

        model.hover(false)
        #expect(!model.isHeld)
        #expect(model.current?.id == blockedAlert.id)
        #expect(model.waiting == 1)
    }

    @Test("Hiding immediately clears queue and resets stage for fullscreen")
    func hideImmediatelyResetsForFullscreen() {
        let animator = FakeAnimator()
        let model = NotchAlertModel(animator: animator)
        model.revealDelaySeconds = 0

        var idleCount = 0
        model.onIdle = { idleCount += 1 }

        model.push(alert("blocked", "t1"))
        model.push(alert("done", "t2"))
        animator.finish()

        model.hideImmediately()
        #expect(model.stage == .hidden)
        #expect(!model.isClosing)
        #expect(model.current == nil)
        #expect(model.waiting == 0)
        #expect(model.progress == 0.0)
        #expect(idleCount == 1)
    }
}

@MainActor
private final class FakeAnimator: NotchAlertAnimating {
    private var _timeline: KeyframeTimeline<Double>?
    private var _update: ((Double) -> Void)?
    private var _done: (() -> Void)?

    func play(
        _ timeline: KeyframeTimeline<Double>,
        update: @escaping @MainActor (Double) -> Void,
        done: @escaping @MainActor () -> Void
    ) {
        _timeline = timeline
        _update = update
        _done = done
    }

    func stop() {
        _timeline = nil
        _update = nil
        _done = nil
    }

    func advance(toFraction fraction: Double) {
        guard let timeline = _timeline else { return }
        _update?(timeline.value(time: timeline.duration * fraction))
    }

    func finish() {
        guard let timeline = _timeline else { return }
        let update = _update
        let done = _done
        stop()
        update?(timeline.value(time: timeline.duration))
        done?()
    }
}
