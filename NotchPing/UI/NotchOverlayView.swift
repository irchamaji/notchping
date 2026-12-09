import SwiftUI

/// Minimal 0.5pt Retina winged notch hairline:
/// - Category color changes sweep symmetrically outward from center bottom like a beat wave.
/// - Green sweeps in, holds briefly, then fades away cleanly.
/// - Yellow and red/RTO stay visible with an ongoing center-outward beat pulse.
/// - Hovering the notch reveals the latency pill and softly previews the hairline.
struct NotchOverlayView: View {
    private static let GREEN_HOLD_DURATION: Duration = .seconds(1.5)
    private static let GREEN_FADE_OUT_SECONDS = 3.5

    let monitor: PingMonitor
    let settings: AppSettings
    let hoverMonitor: NotchHoverMonitor
    let geometry: NotchGeometry

    @Environment(\.accessibilityReduceMotion) private var _reduceMotion

    @State private var _categoryOpacity: Double = 0.0
    @State private var _hoverStrokeOpacity: Double = 0.0
    @State private var _previewStrokeOpacity: Double = 0.0
    @State private var _renderedCategory: PingCategory = .connecting
    @State private var _outgoingCategory: PingCategory?
    @State private var _outgoingOpacity: Double = 0.0
    @State private var _transitionStartDate: Date = .distantPast
    @State private var _isTransitioning = false
    @State private var _suppressBeatsAfterDate: Date?

    private var _category: PingCategory {
        monitor.status.category
    }

    private var _shouldBeat: Bool {
        _renderedCategory.shouldPulse && !_reduceMotion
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
        let strokeStyle = _strokeStyle
        let shape = _notchShape(for: strokeStyle)
        let activeCategory = _renderedCategory
        let isPreviewing = _previewStrokeOpacity > 0.01
        let incomingColor = (isPreviewing && activeCategory == .paused)
            ? _color(for: .good)
            : _color(for: activeCategory)
        let outgoingColor = _outgoingCategory.map(_color(for:))
        let outgoingOpacity = _outgoingOpacity
        let shouldBeat = _shouldBeat
        let isAnimating = shouldBeat || _isTransitioning
        let period = activeCategory.pulsePeriodSeconds
        let transitionStart = _transitionStartDate
        let suppressBeatsAfterDate = _suppressBeatsAfterDate
        let reduceMotion = _reduceMotion
        let currentOpacity = max(_categoryOpacity, _hoverStrokeOpacity, _previewStrokeOpacity)

        ZStack(alignment: .top) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isAnimating)) { context in
                let elapsed = context.date.timeIntervalSince(transitionStart)
                let rawProgress = reduceMotion ? 1.0 : (elapsed / NotchBeatWave.TRANSITION_DURATION_SECONDS)
                let inTransition = !reduceMotion && rawProgress >= 0.0 && rawProgress < 1.0
                let sweepFront = inTransition
                    ? NotchBeatWave.transitionFront(forProgress: rawProgress)
                    : 1.0
                let sweep = NotchColorSweep(front: sweepFront)

                Canvas(opaque: false, rendersAsynchronously: false) { graphics, size in
                    let fullPath = shape.path(in: CGRect(origin: .zero, size: size))

                    // 1. Outgoing color on outer regions not yet reached by the incoming wave
                    if inTransition, let outgoingColor, outgoingOpacity > 0.01 {
                        let outBaseCore = (_isPulsingCategory(_outgoingCategory) ? 0.34 : 0.85) * outgoingOpacity
                        let outBaseGlow = (_isPulsingCategory(_outgoingCategory) ? 0.10 : 0.20) * outgoingOpacity
                        for range in sweep.outerRanges {
                            let arc = fullPath.trimmedPath(from: range.lowerBound, to: range.upperBound)
                            _strokeArc(
                                arc,
                                in: &graphics,
                                color: outgoingColor,
                                style: strokeStyle,
                                coreOpacity: outBaseCore,
                                glowOpacity: outBaseGlow
                            )
                        }
                    }

                    // 2. Incoming color on the inner region swept outward from center
                    if let innerRange = sweep.innerRange {
                        let isAlert = activeCategory == .alert
                        let inBaseCore = shouldBeat ? (isAlert ? 0.32 : 0.36) : 0.85
                        let inBaseGlow = shouldBeat ? 0.10 : 0.20
                        let arc = fullPath.trimmedPath(from: innerRange.lowerBound, to: innerRange.upperBound)
                        _strokeArc(
                            arc,
                            in: &graphics,
                            color: incomingColor,
                            style: strokeStyle,
                            coreOpacity: inBaseCore,
                            glowOpacity: inBaseGlow
                        )
                    }

                    // 3. Leading beat highlight during color transition sweep
                    if inTransition {
                        let fadeNearTip = 1.0 - max(0.0, (sweepFront - 0.78) / 0.22)
                        _strokeBeatWave(
                            fullPath: fullPath,
                            in: &graphics,
                            color: incomingColor,
                            style: strokeStyle,
                            waveCenter: sweepFront,
                            coreGain: 0.95 * fadeNearTip,
                            glowGain: 1.15 * fadeNearTip,
                            glowBlur: 2.0
                        )
                        return
                    }

                    // 4. Ongoing symmetrical center-outward beat for yellow & red/RTO
                    guard shouldBeat else { return }
                    if let cutoff = suppressBeatsAfterDate, context.date >= cutoff {
                        return
                    }
                    let isAlert = activeCategory == .alert
                    let beatElapsed = max(0.0, elapsed - NotchBeatWave.TRANSITION_DURATION_SECONDS)
                    // Start steady beat after a brief calm rest so transition hands off seamlessly
                    let phaseOffset = period * NotchBeatWave.ACTIVE_FRACTION
                    let cycleProgress = NotchBeatWave.cycleProgress(
                        elapsed: beatElapsed + phaseOffset,
                        period: period
                    )
                    let waveCenter = NotchBeatWave.waveCenter(forCycleProgress: cycleProgress)

                    _strokeBeatWave(
                        fullPath: fullPath,
                        in: &graphics,
                        color: incomingColor,
                        style: strokeStyle,
                        waveCenter: waveCenter,
                        coreGain: isAlert ? 1.0 : 0.85,
                        glowGain: isAlert ? 1.25 : 0.95,
                        glowBlur: isAlert ? 2.2 : 1.8
                    )
                }
                .mask(_wingTaperMask(for: strokeStyle))
                .opacity(currentOpacity)
            }

            // Hover latency pill tucked cleanly beneath the notch
            _hoverPill
                .padding(.top, geometry.notchRect.height + 7)
                .opacity(hoverMonitor.isHovering ? 1 : 0)
                .offset(y: hoverMonitor.isHovering ? 0 : -6)
                .scaleEffect(hoverMonitor.isHovering ? 1 : 0.92, anchor: .top)
                .animation(
                    _reduceMotion ? .none : .easeOut(duration: 0.16),
                    value: hoverMonitor.isHovering
                )
        }
        .frame(width: geometry.panelFrame.width, height: geometry.panelFrame.height, alignment: .top)
        .allowsHitTesting(false)
        .task(id: _category) {
            await _handleCategoryTransition(_category)
        }
        .onChange(of: hoverMonitor.isHovering) { _, isHovering in
            let target = (isHovering && _category != .paused) ? 0.75 : 0.0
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

    private func _handleCategoryTransition(_ newCategory: PingCategory) async {
        if newCategory == .paused {
            _suppressBeatsAfterDate = nil
            _renderedCategory = .paused
            _outgoingCategory = nil
            _outgoingOpacity = 0.0
            _isTransitioning = false
            withAnimation(_reduceMotion ? .none : .easeOut(duration: 0.3)) {
                _categoryOpacity = 0.0
            }
            return
        }

        // If the target reverted back to the already-rendered category before a queued handoff,
        // keep the current wave running uninterrupted and finish any remaining sweep lifecycle.
        if newCategory == _renderedCategory {
            _suppressBeatsAfterDate = nil
            if newCategory == .connecting {
                _setCategoryOpacityImmediately(0.45)
                _isTransitioning = false
                return
            }

            let remainingSweep = NotchBeatWave.remainingTransitionDuration(
                elapsed: Date.now.timeIntervalSince(_transitionStartDate),
                reduceMotion: _reduceMotion
            )
            if remainingSweep > 0 {
                do {
                    try await Task.sleep(for: .seconds(remainingSweep))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
            }
            _isTransitioning = false
            _outgoingCategory = nil
            _outgoingOpacity = 0.0

            if newCategory == .good, _categoryOpacity > 0.01 {
                await _holdAndFadeOutGreen()
            }
            return
        }

        // Let any in-flight glow (color sweep or beat wave) finish traveling to the outer edge
        // before igniting the new color from center.
        let now = Date.now
        let remainingWave = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: now.timeIntervalSince(_transitionStartDate),
            renderedCategory: _renderedCategory,
            reduceMotion: _reduceMotion
        )
        if remainingWave > 0 {
            _suppressBeatsAfterDate = now.addingTimeInterval(remainingWave)
            do {
                try await Task.sleep(for: .seconds(remainingWave))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
        }
        _suppressBeatsAfterDate = nil

        let previousCategory = _renderedCategory
        let previousVisibleOpacity = max(_categoryOpacity, _hoverStrokeOpacity)
        _renderedCategory = newCategory

        // Launch a center-outward color sweep for every meaningful category transition
        if !_reduceMotion, newCategory != .connecting {
            _outgoingCategory = (previousCategory != newCategory && previousVisibleOpacity > 0.02)
                ? previousCategory
                : nil
            _outgoingOpacity = _outgoingCategory != nil ? previousVisibleOpacity : 0.0
            _transitionStartDate = .now
            _isTransitioning = true
        } else {
            _outgoingCategory = nil
            _outgoingOpacity = 0.0
            _isTransitioning = false
        }

        switch newCategory {
        case .good:
            _setCategoryOpacityImmediately(1.0)
            if _isTransitioning {
                do {
                    try await Task.sleep(for: .seconds(NotchBeatWave.TRANSITION_DURATION_SECONDS))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                _isTransitioning = false
                _outgoingCategory = nil
                _outgoingOpacity = 0.0
            }
            await _holdAndFadeOutGreen()

        case .moderate, .alert:
            _setCategoryOpacityImmediately(1.0)
            if _isTransitioning {
                do {
                    try await Task.sleep(for: .seconds(NotchBeatWave.TRANSITION_DURATION_SECONDS))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                _isTransitioning = false
                _outgoingCategory = nil
                _outgoingOpacity = 0.0
            }

        case .connecting:
            _setCategoryOpacityImmediately(0.45)
            _isTransitioning = false

        case .paused:
            break
        }
    }

    private func _holdAndFadeOutGreen() async {
        do {
            try await Task.sleep(for: Self.GREEN_HOLD_DURATION)
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        withAnimation(_reduceMotion ? .none : .easeOut(duration: Self.GREEN_FADE_OUT_SECONDS)) {
            _categoryOpacity = 0.0
        }
    }

    private func _setCategoryOpacityImmediately(_ value: Double) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            _categoryOpacity = value
        }
    }

    private func _strokeArc(
        _ arc: Path,
        in graphics: inout GraphicsContext,
        color: Color,
        style: NotchStrokeStyle,
        coreOpacity: Double,
        glowOpacity: Double
    ) {
        if style.isGlowEnabled {
            let scaledGlowOpacity = min(1.0, glowOpacity * style.glowOpacityScale)
            if scaledGlowOpacity > 0.001 {
                graphics.drawLayer { glowLayer in
                    glowLayer.opacity = scaledGlowOpacity
                    glowLayer.addFilter(.blur(radius: style.baseGlowBlur))
                    glowLayer.stroke(
                        arc,
                        with: .color(color),
                        style: StrokeStyle(
                            lineWidth: style.baseGlowLineWidth,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                }
            }
        }

        graphics.stroke(
            arc,
            with: .color(color.opacity(coreOpacity)),
            style: StrokeStyle(lineWidth: style.coreLineWidth, lineCap: .round, lineJoin: .round)
        )
    }

    private func _strokeBeatWave(
        fullPath: Path,
        in graphics: inout GraphicsContext,
        color: Color,
        style: NotchStrokeStyle,
        waveCenter: Double,
        coreGain: Double,
        glowGain: Double,
        glowBlur: CGFloat
    ) {
        if style.isGlowEnabled {
            let effectiveGlowGain = glowGain * style.glowOpacityScale
            if effectiveGlowGain > 0.001 {
                graphics.drawLayer { beatGlowLayer in
                    beatGlowLayer.addFilter(.blur(radius: style.beatGlowBlur(baseBlur: glowBlur)))
                    for layer in NotchBeatWave.LAYERS {
                        let ranges = NotchBeatWave.pathRanges(waveCenter: waveCenter, halfSpan: layer.halfSpan)
                        let opacity = min(1.0, layer.glowOpacity * effectiveGlowGain)
                        for range in ranges {
                            let arc = fullPath.trimmedPath(from: range.lowerBound, to: range.upperBound)
                            beatGlowLayer.stroke(
                                arc,
                                with: .color(color.opacity(opacity)),
                                style: StrokeStyle(
                                    lineWidth: style.beatGlowLineWidth,
                                    lineCap: .round,
                                    lineJoin: .round
                                )
                            )
                        }
                    }
                }
            }
        }

        for layer in NotchBeatWave.LAYERS {
            let ranges = NotchBeatWave.pathRanges(waveCenter: waveCenter, halfSpan: layer.halfSpan)
            for range in ranges {
                let arc = fullPath.trimmedPath(from: range.lowerBound, to: range.upperBound)
                graphics.stroke(
                    arc,
                    with: .color(color.opacity(layer.coreOpacity * coreGain)),
                    style: StrokeStyle(lineWidth: style.beatCoreLineWidth, lineCap: .round, lineJoin: .round)
                )
            }
        }
    }

    private var _hoverPill: some View {
        let pillColor = _color(for: _category)
        return HStack(spacing: 5) {
            Circle()
                .fill(pillColor)
                .frame(width: 6, height: 6)
                .shadow(color: pillColor.opacity(0.75), radius: 3)

            Text(monitor.status.pillText)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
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
    }

    private func _color(for category: PingCategory) -> Color {
        switch category {
        case .good:
            Color(red: 0.19, green: 0.86, blue: 0.43)
        case .moderate:
            Color(red: 1.0, green: 0.77, blue: 0.14)
        case .alert:
            Color(red: 1.0, green: 0.27, blue: 0.25)
        case .connecting, .paused:
            Color.white.opacity(0.42)
        }
    }

    private func _isPulsingCategory(_ category: PingCategory?) -> Bool {
        category?.shouldPulse == true
    }
}
