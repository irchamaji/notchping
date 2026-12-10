import AppKit
import Observation
import OSLog
import SwiftUI

enum NotchAlertStage: Equatable, Sendable {
    case hidden
    case expanded
}

enum NotchAlertMotion {
    static let hover = Animation.spring(response: 0.32, dampingFraction: 0.86)

    static func open(from value: Double) -> KeyframeTimeline<Double> {
        KeyframeTimeline(initialValue: value) {
            KeyframeTrack(\Double.self) {
                LinearKeyframe(1.018, duration: 0.44, timingCurve: curve(0.30, 0.55, 0.15, 1.0))
                LinearKeyframe(1.0, duration: 0.22, timingCurve: curve(0.45, 0.0, 0.55, 1.0))
            }
        }
    }

    static func close(from value: Double) -> KeyframeTimeline<Double> {
        KeyframeTimeline(initialValue: value) {
            KeyframeTrack(\Double.self) {
                LinearKeyframe(0.0, duration: 0.40, timingCurve: curve(0.55, 0.0, 0.15, 1.0))
            }
        }
    }

    private static func curve(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> UnitCurve {
        .bezier(startControlPoint: UnitPoint(x: x1, y: y1), endControlPoint: UnitPoint(x: x2, y: y2))
    }
}

/// Drives keyframe progress updates on the display refresh rate, with a safety fallback if CADisplayLink
/// cannot tick (e.g., hidden window, offscreen view, or display sleep).
protocol NotchAlertAnimating: AnyObject {
    func play(
        _ timeline: KeyframeTimeline<Double>,
        update: @escaping @MainActor (Double) -> Void,
        done: @escaping @MainActor () -> Void
    )
    func stop()
}

final class NotchAlertPlayer: NSObject, NotchAlertAnimating {
    private var _link: CADisplayLink?
    private var _timeline: KeyframeTimeline<Double>?
    private var _began: CFTimeInterval?
    private var _update: (@MainActor (Double) -> Void) = { _ in }
    private var _done: (@MainActor () -> Void) = {}
    private var _watchdogTask: Task<Void, Never>?
    private var _playToken: UInt64 = 0

    weak var view: NSView?

    func play(
        _ timeline: KeyframeTimeline<Double>,
        update: @escaping @MainActor (Double) -> Void,
        done: @escaping @MainActor () -> Void
    ) {
        stop()
        _playToken &+= 1
        let expectedToken = _playToken
        _timeline = timeline
        _update = update
        _done = done

        guard timeline.duration > 0.001,
              let view,
              let window = view.window,
              window.isVisible else {
            update(timeline.value(time: timeline.duration))
            done()
            return
        }

        let link = view.displayLink(target: self, selector: #selector(_step))
        link.add(to: .main, forMode: .common)
        _link = link

        // Safety watchdog ensures interrupted or stalled animations never wedge the stage machine.
        let timeout = timeline.duration + 0.25
        _watchdogTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(timeout))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self._playToken == expectedToken else { return }
            self._finish(finalValue: timeline.value(time: timeline.duration))
        }
    }

    func stop() {
        _playToken &+= 1
        _watchdogTask?.cancel()
        _watchdogTask = nil
        _link?.invalidate()
        _link = nil
        _began = nil
        _timeline = nil
    }

    @objc private func _step(_ link: CADisplayLink) {
        guard let timeline = _timeline else { return }
        let start = _began ?? link.timestamp
        _began = start
        let elapsed = max(0, link.targetTimestamp - start)
        _update(timeline.value(time: min(elapsed, timeline.duration)))
        if elapsed >= timeline.duration {
            _finish(finalValue: timeline.value(time: timeline.duration))
        }
    }

    private func _finish(finalValue: Double) {
        let completion = _done
        let update = _update
        stop()
        update(finalValue)
        completion()
    }
}

/// Observable state machine bridging `AlertQueue` with the expanding notch panel animations and timers.
@Observable
final class NotchAlertModel {
    private static let _logger = Logger(subsystem: "dev.ircham.NotchPing", category: "NotchAlertModel")

    private(set) var current: AgentAlert?
    private(set) var stage: NotchAlertStage = .hidden
    private(set) var progress: Double = 0.0
    private(set) var waiting: Int = 0
    private(set) var isClosing = false
    private(set) var isHeld = false

    var notchSize = CGSize(width: 185, height: 32)

    let animator: NotchAlertAnimating
    private var _queue = AlertQueue()
    private var _dismissTask: Task<Void, Never>?
    private var _revealTask: Task<Void, Never>?
    private var _turn: UInt64 = 0
    private var _sounded: Set<UUID> = []

    var onShow: () -> Void = {}
    var onIdle: () -> Void = {}
    var onSound: (AgentAlert) -> Void = { _ in }
    var onActivate: (AgentAlert) -> Void = { _ in }
    var onSettings: () -> Void = {}
    var canActivate: (AgentAlert) -> Bool = { _ in false }
    var durationForAlert: (AgentAlert) -> Double = { $0.blocked ? 12 : 6 }
    var revealDelaySeconds: Double = 0.03

    init(animator: NotchAlertAnimating = NotchAlertPlayer()) {
        self.animator = animator
    }

    var debugState: String {
        "current=\(current?.terminal ?? "-") stage=\(stage) progress=\(String(format: "%.2f", progress)) "
            + "waiting=\(waiting) closing=\(isClosing) held=\(isHeld)"
    }

    func push(_ alert: AgentAlert, stamp: Double = 0) {
        _queue.push(alert, stamp: stamp, held: isHeld)
        _sync()
    }

    func clear(_ terminal: String, stamp: Double = 0) {
        _queue.clear(terminal, stamp: stamp, held: isHeld)
        _sync()
    }

    func clearAll() {
        _queue.clearAll()
        _sync()
    }

    /// Dismisses the currently displayed alert, advancing to the next queued alert or closing into the notch.
    func dismiss() {
        _queue.advance()
        _sync()
    }

    func hover(_ inside: Bool) {
        isHeld = inside
        Self._logger.debug("hover \(inside): \(self.debugState, privacy: .public)")
        guard stage != .hidden else { return }
        if inside {
            _dismissTask?.cancel()
            _dismissTask = nil
            return
        }
        _queue.promote(held: false)
        if _queue.current?.id == current?.id {
            _scheduleDismiss(seconds: 3)
        } else {
            _sync()
        }
    }

    func activate() {
        guard let alert = current else { return }
        defer { dismiss() }
        guard !alert.preview else { return }
        onActivate(alert)
    }

    /// Cancels timers and forces the panel back to idle (e.g. when entering fullscreen).
    func hideImmediately() {
        _dismissTask?.cancel()
        _dismissTask = nil
        _revealTask?.cancel()
        _revealTask = nil
        _turn &+= 1
        animator.stop()
        isClosing = false
        isHeld = false
        stage = .hidden
        progress = 0.0
        current = nil
        _sounded.removeAll()
        _queue.clearAll()
        waiting = 0
        onIdle()
    }

    private func _sync() {
        withAnimation(NotchAlertMotion.hover) {
            waiting = _queue.waiting.count
        }
        if let next = _queue.current {
            if next.id != current?.id || isClosing {
                _show(next)
            }
        } else if current != nil && !isClosing {
            _close()
        }
    }

    private func _show(_ alert: AgentAlert) {
        isClosing = false
        onShow()
        _turn &+= 1
        let expectedTurn = _turn

        _revealTask?.cancel()
        _revealTask = nil

        if stage == .hidden {
            animator.stop()
            current = alert
            if revealDelaySeconds <= 0 {
                _reveal(expectedTurn: expectedTurn)
            } else {
                _revealTask = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(self?.revealDelaySeconds ?? 0.03))
                    } catch {
                        return
                    }
                    guard let self, !Task.isCancelled, self._turn == expectedTurn else { return }
                    self._reveal(expectedTurn: expectedTurn)
                }
            }
        } else {
            withAnimation(NotchAlertMotion.hover) {
                current = alert
            }
        }

        _dismissTask?.cancel()
        _dismissTask = nil
        if !isHeld {
            _scheduleDismiss(seconds: max(1.0, durationForAlert(alert)))
        }
        if _sounded.insert(alert.id).inserted {
            onSound(alert)
        }
    }

    private func _reveal(expectedTurn: UInt64) {
        guard _turn == expectedTurn, current != nil, !isClosing else { return }
        stage = .expanded
        animator.play(
            NotchAlertMotion.open(from: progress),
            update: { [weak self] value in
                guard let self, self._turn == expectedTurn else { return }
                self.progress = value
            },
            done: {}
        )
    }

    private func _close() {
        _dismissTask?.cancel()
        _dismissTask = nil
        _revealTask?.cancel()
        _revealTask = nil
        _turn &+= 1
        let expectedTurn = _turn

        isClosing = true
        isHeld = false
        stage = .hidden
        Self._logger.debug("close began: \(self.debugState, privacy: .public)")

        if progress <= 0.001 {
            progress = 0.0
            isClosing = false
            current = nil
            _sounded.removeAll()
            Self._logger.debug("close ended (immediate): \(self.debugState, privacy: .public)")
            onIdle()
            return
        }

        animator.play(
            NotchAlertMotion.close(from: progress),
            update: { [weak self] value in
                guard let self, self._turn == expectedTurn else { return }
                self.progress = value
            },
            done: { [weak self] in
                guard let self, self._turn == expectedTurn else { return }
                self.isClosing = false
                self.current = nil
                self._sounded.removeAll()
                Self._logger.debug("close ended: \(self.debugState, privacy: .public)")
                self.onIdle()
            }
        )
    }

    private func _scheduleDismiss(seconds: Double) {
        _dismissTask?.cancel()
        _turn &+= 0
        let expectedAlertID = current?.id
        _dismissTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(seconds))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.current?.id == expectedAlertID else { return }
            self.dismiss()
        }
    }
}
