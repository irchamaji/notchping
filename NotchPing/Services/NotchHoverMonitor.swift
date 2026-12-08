import AppKit
import Observation

/// Tracks pointer proximity to the notch without stealing mouse clicks from underlying windows.
@Observable
final class NotchHoverMonitor {
    private static let SHOW_DELAY: Duration = .milliseconds(60)
    private static let HIDE_DELAY: Duration = .milliseconds(220)

    private var _hitRect: CGRect = .zero
    private var _globalMonitor: Any?
    private var _localMonitor: Any?
    private var _transitionTask: Task<Void, Never>?

    private(set) var isHovering = false

    func start(hitRect: CGRect) {
        _hitRect = hitRect
        guard _globalMonitor == nil else { return }

        _globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?._evaluate(location: NSEvent.mouseLocation)
            }
        }

        _localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated {
                self?._evaluate(location: NSEvent.mouseLocation)
            }
            return event
        }

        _evaluate(location: NSEvent.mouseLocation)
    }

    func update(hitRect: CGRect) {
        _hitRect = hitRect
        _evaluate(location: NSEvent.mouseLocation)
    }

    func stop() {
        if let monitor = _globalMonitor {
            NSEvent.removeMonitor(monitor)
            _globalMonitor = nil
        }
        if let monitor = _localMonitor {
            NSEvent.removeMonitor(monitor)
            _localMonitor = nil
        }
        _transitionTask?.cancel()
        _transitionTask = nil
        isHovering = false
    }

    private func _evaluate(location: CGPoint) {
        let inside = !_hitRect.isEmpty && _hitRect.contains(location)
        guard inside != isHovering else {
            _transitionTask?.cancel()
            _transitionTask = nil
            return
        }

        _transitionTask?.cancel()
        let delay = inside ? Self.SHOW_DELAY : Self.HIDE_DELAY
        _transitionTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            let stillMatches = !self._hitRect.isEmpty && self._hitRect.contains(NSEvent.mouseLocation)
            if stillMatches == inside {
                self.isHovering = inside
            }
        }
    }
}
