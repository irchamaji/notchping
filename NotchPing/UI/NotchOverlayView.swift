import SwiftUI

/// Minimal 0.5pt Retina winged notch hairline driven by the unified priority queue compositor:
/// - Priority: Ping Alert (Red) > AI Needs Approval/Error (Amber/Red) > AI Running (Cyan) > Ping Moderate (Yellow) > Done/Good Sweep (Green).
/// - Color transitions sweep symmetrically outward from center bottom like a beat wave.
/// - Green sweeps in, holds briefly, then fades away cleanly so the notch stays invisible when idle.
/// - Hovering the notch reveals live status pill(s) and softly previews the hairline.
struct NotchOverlayView: View {
    let coordinator: NotchSignalCoordinator
    let settings: AppSettings
    let hoverMonitor: NotchHoverMonitor
    let musicBeatMonitor: MusicBeatMonitor
    let keyboardPulseMonitor: KeyboardPulseMonitor
    let geometry: NotchGeometry

    @Environment(\.accessibilityReduceMotion) private var _reduceMotion

    @State private var _hoverStrokeOpacity: Double = 0.0
    @State private var _previewStrokeOpacity: Double = 0.0

    private var _liveSnapshot: NotchSignalCoordinator.LiveSnapshot {
        coordinator.liveSnapshot
    }

    private var _resolvedSignal: NotchResolvedSignal {
        coordinator.resolvedSignal(from: _liveSnapshot)
    }

    private func _shouldShowPill(for signal: NotchResolvedSignal) -> Bool {
        guard !coordinator.isExpandingAlertActive else { return false }
        if hoverMonitor.isHovering {
            return true
        }
        if settings.musicBeatEnabled && settings.musicFocusMode {
            return false
        }
        return settings.shouldAutoShowPill(for: signal)
    }

    private var _shouldBeat: Bool {
        coordinator.renderedIdentity.behavior.shouldPulse && !_reduceMotion
    }

    private var _strokeStyle: NotchStrokeStyle {
        NotchStrokeStyle.resolve(
            strokeWidth: settings.strokeWidth,
            glowIntensity: settings.glowIntensity
        )
    }

    private func _notchShape(for style: NotchStrokeStyle) -> NotchOutlineShape {
        NotchOutlineShape(
            horizontalPadding: NotchGeometry.HORIZONTAL_PADDING,
            notchWidth: geometry.notchRect.width,
            notchHeight: geometry.notchRect.height,
            bottomCornerRadius: geometry.bottomCornerRadius,
            topCornerRadius: NotchGeometry.TOP_CORNER_RADIUS,
            wingLength: NotchGeometry.WING_LENGTH,
            outset: style.outset,
            topEdgeInset: style.topEdgeInset
        )
    }

    /// Quadratic horizontal taper mask so the notch U-body stays crisp while both horizontal
    /// wings gradually thin and dissolve into the top bezel.
    private func _wingTaperMask(for style: NotchStrokeStyle) -> LinearGradient {
        let totalWidth = max(1, geometry.panelFrame.width)
        let leftShoulder = NotchGeometry.HORIZONTAL_PADDING - style.outset
        let rightShoulder = NotchGeometry.HORIZONTAL_PADDING + geometry.notchRect.width + style.outset
        let wing = NotchGeometry.WING_LENGTH

        func stop(_ x: CGFloat, opacity: Double) -> Gradient.Stop {
            Gradient.Stop(
                color: .white.opacity(opacity),
                location: min(1.0, max(0.0, x / totalWidth))
            )
        }

        return LinearGradient(
            stops: [
                stop(leftShoulder - wing, opacity: 0.0),
                stop(leftShoulder - wing * 0.68, opacity: 0.14),
                stop(leftShoulder - wing * 0.35, opacity: 0.48),
                stop(leftShoulder, opacity: 1.0),
                stop(rightShoulder, opacity: 1.0),
                stop(rightShoulder + wing * 0.35, opacity: 0.48),
                stop(rightShoulder + wing * 0.68, opacity: 0.14),
                stop(rightShoulder + wing, opacity: 0.0),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    var body: some View {
        let liveSnapshot = _liveSnapshot
        let resolvedSignal = coordinator.resolvedSignal(from: liveSnapshot)
        let strokeStyle = _strokeStyle
        let shape = _notchShape(for: strokeStyle)
        let renderedIdentity = coordinator.renderedIdentity
        let activeBehavior = renderedIdentity.behavior
        let isPreviewing = _previewStrokeOpacity > 0.01
        let hideForExpandedPulse = coordinator.isExpandingAlertActive && settings.expandingAlertPulseEnabled
        let musicFocusActive = settings.musicBeatEnabled && settings.musicFocusMode
        let hideOtherPulses = hideForExpandedPulse || musicFocusActive
        let currentOpacity = hideOtherPulses
            ? 0.0
            : max(coordinator.signalOpacity, _hoverStrokeOpacity, _previewStrokeOpacity)
        let pulseState = NotchPulseRenderState(
            behavior: activeBehavior,
            incomingColor: renderedIdentity.color.swiftUIColor,
            outgoingColor: coordinator.outgoingColor?.swiftUIColor,
            outgoingOpacity: coordinator.outgoingOpacity,
            outgoingPulsing: coordinator.outgoingPulsing,
            transitionStartDate: coordinator.transitionStartDate,
            isTransitioning: coordinator.isTransitioning,
            suppressBeatsAfterDate: coordinator.suppressBeatsAfterDate,
            strokeStyle: strokeStyle,
            reduceMotion: _reduceMotion,
            isPreviewing: isPreviewing,
            isHovered: hoverMonitor.isHovering,
            effectiveOpacity: currentOpacity
        )
        let shouldShowPill = _shouldShowPill(for: resolvedSignal)

        ZStack(alignment: .top) {
            TimelineView(
                .animation(
                    minimumInterval: 1.0 / 60.0,
                    paused: !pulseState.isAnimating || hideOtherPulses
                )
            ) { context in
                Canvas(opaque: false, rendersAsynchronously: false) { graphics, size in
                    let fullPath = shape.path(in: CGRect(origin: .zero, size: size))
                    NotchPulseRenderer.draw(
                        fullPath: fullPath,
                        in: &graphics,
                        date: context.date,
                        state: pulseState
                    )
                }
                .mask(_wingTaperMask(for: strokeStyle))
                .opacity(currentOpacity)
            }

            if (settings.musicBeatEnabled || !musicBeatMonitor.recentBeats.isEmpty),
               !_reduceMotion,
               !hideForExpandedPulse {
                let beats = musicBeatMonitor.recentBeats
                let telemetry = musicBeatMonitor.telemetry
                let pulseStyle = settings.musicPulseStyle
                let lowColor = settings.musicLowColor
                let highColor = settings.musicHighColor
                let glowScale = settings.musicAmplitudeGlowScale
                let isLiveSpectrumActive = settings.musicBeatEnabled
                    && musicBeatMonitor.isRunning
                    && pulseStyle.usesLiveSpectrum
                let isPaused = !isLiveSpectrumActive && beats.isEmpty
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isPaused)) { context in
                    Canvas(opaque: false, rendersAsynchronously: false) { graphics, size in
                        let fullPath = shape.path(in: CGRect(origin: .zero, size: size))
                        NotchPulseRenderer.drawMusicBeats(
                            fullPath: fullPath,
                            in: &graphics,
                            date: context.date,
                            style: pulseStyle,
                            beats: beats,
                            telemetry: telemetry,
                            lowColor: lowColor,
                            highColor: highColor,
                            amplitudeGlowScale: glowScale,
                            strokeStyle: strokeStyle
                        )
                    }
                    .mask(_wingTaperMask(for: strokeStyle))
                }
            }

            if settings.keyboardPulseLocation == .notch,
               !keyboardPulseMonitor.recentKeystrokes.isEmpty,
               !_reduceMotion,
               !hideForExpandedPulse {
                let keystrokes = keyboardPulseMonitor.recentKeystrokes
                let keyboardStyle = settings.keyboardPulseStyle
                let keyColor = settings.keyboardKeyColor
                let shortcutColor = settings.keyboardShortcutColor
                let keyboardGlowScale = settings.keyboardGlowScale
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                    Canvas(opaque: false, rendersAsynchronously: false) { graphics, size in
                        let fullPath = shape.path(in: CGRect(origin: .zero, size: size))
                        NotchPulseRenderer.drawKeyboardPulses(
                            fullPath: fullPath,
                            in: &graphics,
                            date: context.date,
                            style: keyboardStyle,
                            keystrokes: keystrokes,
                            keyColor: keyColor,
                            shortcutColor: shortcutColor,
                            glowScale: keyboardGlowScale,
                            strokeStyle: strokeStyle
                        )
                    }
                    .mask(_wingTaperMask(for: strokeStyle))
                }
            }

            // Status pill tucked cleanly beneath the notch (on hover, or automatically for enabled Amber/Red alerts)
            _hoverPill(for: resolvedSignal)
                .padding(.top, geometry.notchRect.height + 7)
                .opacity(shouldShowPill ? 1 : 0)
                .offset(y: shouldShowPill ? 0 : -6)
                .scaleEffect(shouldShowPill ? 1 : 0.92, anchor: .top)
                .animation(
                    _reduceMotion ? .none : .easeOut(duration: 0.16),
                    value: shouldShowPill
                )
        }
        .frame(width: geometry.panelFrame.width, height: geometry.panelFrame.height, alignment: .top)
        .allowsHitTesting(false)
        .onAppear {
            coordinator.syncQueue(with: liveSnapshot)
        }
        .onChange(of: liveSnapshot) { _, next in
            coordinator.syncQueue(with: next)
        }
        .task(id: resolvedSignal.identity) {
            await coordinator.handleTransition(
                to: resolvedSignal.identity,
                reduceMotion: _reduceMotion,
                hoverStrokeOpacity: _hoverStrokeOpacity
            )
        }
        .onChange(of: hoverMonitor.isHovering) { _, isHovering in
            let target = (isHovering && _resolvedSignal.showsStrokeOnHover) ? 0.75 : 0.0
            withAnimation(_reduceMotion ? .none : .easeOut(duration: 0.2)) {
                _hoverStrokeOpacity = target
            }
        }
        .onChange(of: settings.isPreviewingAppearance) { _, isPreviewing in
            withAnimation(_reduceMotion ? .none : .easeOut(duration: 0.2)) {
                _previewStrokeOpacity = isPreviewing ? 1.0 : 0.0
            }
        }
    }

    private func _hoverPill(for signal: NotchResolvedSignal) -> some View {
        let primary = signal.primaryPill
        let pillColor = primary.color.swiftUIColor
        return HStack(spacing: 5) {
            Circle()
                .fill(pillColor)
                .frame(width: 6, height: 6)
                .shadow(color: pillColor.opacity(0.75), radius: 3)

            ForEach(Array(signal.pillItems.enumerated()), id: \.element.slot) { index, item in
                HStack(spacing: 5) {
                    if index > 0 {
                        Text("·")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                    Text(item.text)
                        .font(.system(size: 11, weight: index == 0 ? .semibold : .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(index == 0 ? .white : .white.opacity(0.72))
                        .lineLimit(1)
                }
                .transition(.opacity)
            }
        }
        .animation(
            _reduceMotion ? .none : .spring(response: 0.4, dampingFraction: 0.82),
            value: signal.pillItems.map(\.slot)
        )
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .background {
            Capsule()
                .fill(Color.black.opacity(0.86))
                .overlay {
                    Capsule()
                        .strokeBorder(pillColor.opacity(0.42), lineWidth: 0.75)
                }
                .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        }
        .padding(.horizontal, 14)
    }
}
