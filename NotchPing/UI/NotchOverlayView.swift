import SwiftUI

/// Minimal 0.5pt Retina winged notch hairline driven by the unified priority queue compositor:
/// - Priority: Ping Alert (Red) > AI Needs Approval/Error (Amber/Red) > AI Running (Cyan) > Ping Moderate (Yellow) > Done/Good Sweep (Green).
/// - Color transitions sweep symmetrically outward from center bottom like a beat wave.
/// - Green sweeps in, holds briefly, then fades away cleanly so the notch stays invisible when idle.
/// - Hovering the notch reveals live status pill(s) and softly previews the hairline.
struct NotchOverlayView: View {
    let monitor: PingMonitor
    let agentMonitor: AgentMonitor
    let batteryMonitor: BatteryMonitor
    let settings: AppSettings
    let hoverMonitor: NotchHoverMonitor
    let geometry: NotchGeometry

    @Environment(\.accessibilityReduceMotion) private var _reduceMotion

    @State private var _signalOpacity: Double = 0.0
    @State private var _hoverStrokeOpacity: Double = 0.0
    @State private var _previewStrokeOpacity: Double = 0.0
    @State private var _signalQueue = NotchSignalQueueCoordinator()
    @State private var _renderedIdentity: NotchVisualIdentity = NotchVisualIdentity(
        sourceKey: "ping.connecting",
        color: .neutral,
        behavior: .dimStatic(opacity: 0.45),
        transitionToken: 0
    )
    @State private var _outgoingColor: NotchSignalColor?
    @State private var _outgoingPulsing = false
    @State private var _outgoingOpacity: Double = 0.0
    @State private var _transitionStartDate: Date = .distantPast
    @State private var _isTransitioning = false
    @State private var _suppressBeatsAfterDate: Date?

    private struct _LiveSnapshot: Equatable {
        let winner: NotchResolvedSignal
        let candidates: [NotchResolvedSignal]
        let config: NotchPriorityConfig
    }

    private var _liveSnapshot: _LiveSnapshot {
        let config = settings.priorityConfig
        let result = NotchSignalCompositor.resolveWithCandidates(
            pingStatus: monitor.status,
            pingCategoryChangedAt: monitor.categoryChangedAt,
            pingTransitionToken: monitor.categoryTransitionToken,
            agentSessions: settings.aiAgentsEnabled ? agentMonitor.activeSessions : [],
            batterySignal: settings.batteryEnabled ? batteryMonitor.signalState : .none,
            batteryMilestonePercentage: settings.batteryEnabled ? batteryMonitor.activeMilestonePercentage : nil,
            priorityConfig: config,
            previewState: settings.previewState,
            previewToken: settings.previewToken
        )
        return _LiveSnapshot(winner: result.winner, candidates: result.candidates, config: config)
    }

    private var _resolvedSignal: NotchResolvedSignal {
        let live = _liveSnapshot
        if settings.previewState != nil {
            return live.winner
        }
        return _signalQueue.effectiveSignal ?? live.winner
    }

    private func _shouldShowPill(for signal: NotchResolvedSignal) -> Bool {
        if hoverMonitor.isHovering {
            return true
        }
        guard settings.autoShowAlertPill, signal.behavior != .hidden else {
            return false
        }
        return signal.color == .amber || signal.color == .red
    }

    private var _shouldBeat: Bool {
        _renderedIdentity.behavior.shouldPulse && !_reduceMotion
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
        let resolvedSignal = settings.previewState != nil
            ? liveSnapshot.winner
            : (_signalQueue.effectiveSignal ?? liveSnapshot.winner)
        let strokeStyle = _strokeStyle
        let shape = _notchShape(for: strokeStyle)
        let activeBehavior = _renderedIdentity.behavior
        let isPreviewing = _previewStrokeOpacity > 0.01
        let incomingColor: Color = (isPreviewing && activeBehavior == .hidden)
            ? NotchSignalColor.green.swiftUIColor
            : _renderedIdentity.color.swiftUIColor
        let outgoingColor = _outgoingColor?.swiftUIColor
        let outgoingOpacity = _outgoingOpacity
        let outgoingPulsing = _outgoingPulsing
        let shouldBeat = _shouldBeat
        let isGlowPulse = activeBehavior.isGlowPulse
        let isAnimating = shouldBeat || _isTransitioning
        let period = activeBehavior.pulsePeriodSeconds
        let isUrgent = activeBehavior.isUrgentPulse
        let pulseCount = activeBehavior.pulseCount
        let waveDirection = activeBehavior.waveDirection
        let burstStagger = activeBehavior.burstStaggerSeconds
        let burstWaveDuration = activeBehavior.burstWaveDurationSeconds
        let entryBurstDuration = pulseCount > 1
            ? max(
                NotchBeatWave.TRANSITION_DURATION_SECONDS,
                NotchBeatWave.burstActiveDuration(
                    pulseCount: pulseCount,
                    staggerSeconds: burstStagger,
                    waveDurationSeconds: burstWaveDuration
                )
            )
            : NotchBeatWave.TRANSITION_DURATION_SECONDS
        let transitionStart = _transitionStartDate
        let suppressBeatsAfterDate = _suppressBeatsAfterDate
        let reduceMotion = _reduceMotion
        let currentOpacity = max(_signalOpacity, _hoverStrokeOpacity, _previewStrokeOpacity)
        let shouldShowPill = _shouldShowPill(for: resolvedSignal)

        ZStack(alignment: .top) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isAnimating)) { context in
                let elapsed = context.date.timeIntervalSince(transitionStart)
                let rawProgress = reduceMotion ? 1.0 : (elapsed / NotchBeatWave.TRANSITION_DURATION_SECONDS)
                let inColorSweep = !reduceMotion && !isGlowPulse && rawProgress >= 0.0 && rawProgress < 1.0
                let inEntryBurst = !reduceMotion && !isGlowPulse && elapsed >= 0.0 && elapsed < entryBurstDuration
                let sweepFront = inColorSweep
                    ? NotchBeatWave.transitionFront(forProgress: rawProgress)
                    : 1.0
                let sweep = NotchColorSweep(front: sweepFront, direction: waveDirection)
                let waveLayers = pulseCount > 1 ? NotchBeatWave.BURST_LAYERS : NotchBeatWave.LAYERS

                Canvas(opaque: false, rendersAsynchronously: false) { graphics, size in
                    let fullPath = shape.path(in: CGRect(origin: .zero, size: size))

                    // Full-stroke breathing glow pulse (Low Battery / Charging Stall)
                    if isGlowPulse {
                        let factor = reduceMotion
                            ? 0.85
                            : NotchBeatWave.glowPulseFactor(elapsed: max(0.0, elapsed), period: period)
                        let minCore = isUrgent ? 0.34 : 0.28
                        let coreOpacity = minCore + (1.0 - minCore) * factor
                        let glowOpacity = (isUrgent ? 0.14 : 0.10) + (isUrgent ? 0.72 : 0.56) * factor
                        let glowBlur = strokeStyle.beatGlowBlur(baseBlur: isUrgent ? 3.2 : 2.6)
                        _strokeFullGlowPulse(
                            fullPath,
                            in: &graphics,
                            color: incomingColor,
                            style: strokeStyle,
                            coreOpacity: coreOpacity,
                            glowOpacity: glowOpacity,
                            glowBlur: glowBlur,
                            factor: factor
                        )
                        return
                    }

                    // 1. Outgoing color on regions not yet reached by the incoming wave
                    if inColorSweep, let outgoingColor, outgoingOpacity > 0.01 {
                        let outBaseCore = (outgoingPulsing ? 0.34 : 0.85) * outgoingOpacity
                        let outBaseGlow = (outgoingPulsing ? 0.10 : 0.20) * outgoingOpacity
                        for range in sweep.outgoingRanges {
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

                    // 2. Incoming color on the region swept outward or inward
                    for incomingRange in sweep.incomingRanges {
                        let useDimBase = shouldBeat || pulseCount > 1
                        let inBaseCore = useDimBase ? (isUrgent ? 0.32 : 0.38) : 0.85
                        let inBaseGlow = useDimBase ? 0.10 : 0.20
                        let arc = fullPath.trimmedPath(from: incomingRange.lowerBound, to: incomingRange.upperBound)
                        _strokeArc(
                            arc,
                            in: &graphics,
                            color: incomingColor,
                            style: strokeStyle,
                            coreOpacity: inBaseCore,
                            glowOpacity: inBaseGlow
                        )
                    }

                    // 3. Entry color-sweep highlight or multi-pulse entry burst (outward or inward)
                    if inEntryBurst {
                        if pulseCount > 1 {
                            let burstCenters = NotchBeatWave.burstWaveCenters(
                                burstElapsed: elapsed,
                                pulseCount: pulseCount,
                                direction: waveDirection,
                                staggerSeconds: burstStagger,
                                waveDurationSeconds: burstWaveDuration
                            )
                            for waveCenter in burstCenters {
                                _strokeBeatWave(
                                    fullPath: fullPath,
                                    in: &graphics,
                                    color: incomingColor,
                                    style: strokeStyle,
                                    layers: waveLayers,
                                    waveCenter: waveCenter,
                                    coreGain: 1.0,
                                    glowGain: 1.25,
                                    glowBlur: 2.1
                                )
                            }
                        } else if inColorSweep {
                            let fadeNearTip = 1.0 - max(0.0, (sweepFront - 0.78) / 0.22)
                            let wavePosition = waveDirection == .inward ? (1.0 - sweepFront) : sweepFront
                            _strokeBeatWave(
                                fullPath: fullPath,
                                in: &graphics,
                                color: incomingColor,
                                style: strokeStyle,
                                layers: waveLayers,
                                waveCenter: wavePosition,
                                coreGain: 0.98 * fadeNearTip,
                                glowGain: 1.20 * fadeNearTip,
                                glowBlur: 2.0
                            )
                        }
                        return
                    }

                    // 4. Ongoing symmetrical beat (single or multi-wave burst) for pulsing signals
                    guard shouldBeat else { return }
                    if let cutoff = suppressBeatsAfterDate, context.date >= cutoff {
                        return
                    }

                    if pulseCount > 1 {
                        let activeDuration = NotchBeatWave.burstActiveDuration(
                            pulseCount: pulseCount,
                            staggerSeconds: burstStagger,
                            waveDurationSeconds: burstWaveDuration
                        )
                        let effectivePeriod = max(period, activeDuration + 0.35)
                        let restDuration = effectivePeriod - activeDuration
                        let postEntryElapsed = max(0.0, elapsed - entryBurstDuration)
                        let cycleOffset = postEntryElapsed.truncatingRemainder(dividingBy: effectivePeriod)
                        guard cycleOffset >= restDuration else { return }

                        let burstElapsed = cycleOffset - restDuration
                        let centers = NotchBeatWave.burstWaveCenters(
                            burstElapsed: burstElapsed,
                            pulseCount: pulseCount,
                            direction: waveDirection,
                            staggerSeconds: burstStagger,
                            waveDurationSeconds: burstWaveDuration
                        )
                        for waveCenter in centers {
                            _strokeBeatWave(
                                fullPath: fullPath,
                                in: &graphics,
                                color: incomingColor,
                                style: strokeStyle,
                                layers: waveLayers,
                                waveCenter: waveCenter,
                                coreGain: isUrgent ? 1.0 : 0.88,
                                glowGain: isUrgent ? 1.28 : 1.0,
                                glowBlur: isUrgent ? 2.2 : 1.9
                            )
                        }
                        return
                    }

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
                        layers: waveLayers,
                        waveCenter: waveCenter,
                        coreGain: isUrgent ? 1.0 : 0.85,
                        glowGain: isUrgent ? 1.25 : 0.95,
                        glowBlur: isUrgent ? 2.2 : 1.8
                    )
                }
                .mask(_wingTaperMask(for: strokeStyle))
                .opacity(currentOpacity)
            }

            // Status pill tucked cleanly beneath the notch (on hover, or automatically for Amber/Red alerts)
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
            guard settings.previewState == nil else { return }
            _signalQueue.sync(
                liveWinner: liveSnapshot.winner,
                liveCandidates: liveSnapshot.candidates,
                config: liveSnapshot.config
            )
        }
        .onChange(of: liveSnapshot) { _, next in
            guard settings.previewState == nil else { return }
            _signalQueue.sync(
                liveWinner: next.winner,
                liveCandidates: next.candidates,
                config: next.config
            )
        }
        .task(id: resolvedSignal.identity) {
            await _handleSignalTransition(resolvedSignal.identity)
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

    private func _handleSignalTransition(_ newIdentity: NotchVisualIdentity) async {
        // Handle hidden and silent-hoverable states cleanly without re-triggering a color sweep.
        switch newIdentity.behavior {
        case .hidden, .silentHoverable:
            _suppressBeatsAfterDate = nil
            let shouldFade = _signalOpacity > 0.01
            _outgoingColor = nil
            _outgoingPulsing = false
            _outgoingOpacity = 0.0
            _isTransitioning = false
            if shouldFade {
                withAnimation(_reduceMotion ? .none : .easeOut(duration: 0.3)) {
                    _signalOpacity = 0.0
                }
            } else {
                _setSignalOpacityImmediately(0.0)
            }
            _renderedIdentity = newIdentity
            return

        case .dimStatic(let opacity):
            _suppressBeatsAfterDate = nil
            _renderedIdentity = newIdentity
            _outgoingColor = nil
            _outgoingPulsing = false
            _outgoingOpacity = 0.0
            _isTransitioning = false
            _setSignalOpacityImmediately(opacity)
            return

        case .glowPulse:
            _suppressBeatsAfterDate = nil
            _outgoingColor = nil
            _outgoingPulsing = false
            _outgoingOpacity = 0.0
            _isTransitioning = false
            if newIdentity != _renderedIdentity {
                _renderedIdentity = newIdentity
                _transitionStartDate = .now
            }
            withAnimation(_reduceMotion ? .none : .easeOut(duration: 0.25)) {
                _signalOpacity = 1.0
            }
            return

        case .sweepThenFade, .pulse:
            break
        }

        let entryBurstDuration = newIdentity.behavior.pulseCount > 1
            ? max(
                NotchBeatWave.TRANSITION_DURATION_SECONDS,
                NotchBeatWave.burstActiveDuration(
                    pulseCount: newIdentity.behavior.pulseCount,
                    staggerSeconds: newIdentity.behavior.burstStaggerSeconds,
                    waveDurationSeconds: newIdentity.behavior.burstWaveDurationSeconds
                )
            )
            : NotchBeatWave.TRANSITION_DURATION_SECONDS

        // If the identity matches the already-rendered signal, finish any remaining sweep/burst lifecycle.
        if newIdentity == _renderedIdentity {
            _suppressBeatsAfterDate = nil
            let remainingSweep = NotchBeatWave.remainingTransitionDuration(
                elapsed: Date.now.timeIntervalSince(_transitionStartDate),
                transitionDuration: entryBurstDuration,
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
            _outgoingColor = nil
            _outgoingPulsing = false
            _outgoingOpacity = 0.0

            if case .sweepThenFade(let holdSeconds, let fadeOutSeconds, _, _, _, _) = newIdentity.behavior,
               _signalOpacity > 0.01 {
                await _holdAndFadeOut(holdSeconds: holdSeconds, fadeOutSeconds: fadeOutSeconds)
            }
            return
        }

        // Let any in-flight glow (color sweep or beat wave) finish traveling to the outer edge
        // before igniting the new color from center.
        let now = Date.now
        let remainingWave = NotchBeatWave.remainingActiveWaveDuration(
            elapsed: now.timeIntervalSince(_transitionStartDate),
            behavior: _renderedIdentity.behavior,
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

        let previousIdentity = _renderedIdentity
        let previousVisibleOpacity = max(_signalOpacity, _hoverStrokeOpacity)
        _renderedIdentity = newIdentity

        // Launch a center-outward color sweep (and multi-wave entry burst if configured)
        if !_reduceMotion {
            let hasVisibleOutgoing = previousIdentity.color != newIdentity.color && previousVisibleOpacity > 0.02
            _outgoingColor = hasVisibleOutgoing ? previousIdentity.color : nil
            _outgoingPulsing = previousIdentity.behavior.shouldPulse
            _outgoingOpacity = hasVisibleOutgoing ? previousVisibleOpacity : 0.0
            _transitionStartDate = .now
            _isTransitioning = true
        } else {
            _outgoingColor = nil
            _outgoingPulsing = false
            _outgoingOpacity = 0.0
            _isTransitioning = false
        }

        _setSignalOpacityImmediately(1.0)

        if _isTransitioning {
            do {
                try await Task.sleep(for: .seconds(entryBurstDuration))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            _isTransitioning = false
            _outgoingColor = nil
            _outgoingPulsing = false
            _outgoingOpacity = 0.0
        }

        if case .sweepThenFade(let holdSeconds, let fadeOutSeconds, _, _, _, _) = newIdentity.behavior {
            await _holdAndFadeOut(holdSeconds: holdSeconds, fadeOutSeconds: fadeOutSeconds)
        }
    }

    private func _holdAndFadeOut(holdSeconds: Double, fadeOutSeconds: Double) async {
        do {
            try await Task.sleep(for: .seconds(holdSeconds))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        withAnimation(_reduceMotion ? .none : .easeOut(duration: fadeOutSeconds)) {
            _signalOpacity = 0.0
        }
    }

    private func _setSignalOpacityImmediately(_ value: Double) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            _signalOpacity = value
        }
    }

    private func _strokeFullGlowPulse(
        _ fullPath: Path,
        in graphics: inout GraphicsContext,
        color: Color,
        style: NotchStrokeStyle,
        coreOpacity: Double,
        glowOpacity: Double,
        glowBlur: CGFloat,
        factor: Double
    ) {
        if style.isGlowEnabled {
            let scaledGlow = min(1.0, glowOpacity * style.glowOpacityScale)
            if scaledGlow > 0.001 {
                // Wide outer breathing halo
                graphics.drawLayer { outerHalo in
                    outerHalo.opacity = scaledGlow * 0.72
                    outerHalo.addFilter(.blur(radius: glowBlur * (1.0 + 0.45 * factor)))
                    outerHalo.stroke(
                        fullPath,
                        with: .color(color),
                        style: StrokeStyle(
                            lineWidth: style.beatGlowLineWidth * (1.15 + 0.45 * factor),
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                }

                // Tight inner luminous glow
                graphics.drawLayer { innerGlow in
                    innerGlow.opacity = scaledGlow
                    innerGlow.addFilter(.blur(radius: style.baseGlowBlur))
                    innerGlow.stroke(
                        fullPath,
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

        let dynamicCoreWidth = style.coreLineWidth + (style.beatCoreLineWidth - style.coreLineWidth) * factor
        graphics.stroke(
            fullPath,
            with: .color(color.opacity(coreOpacity)),
            style: StrokeStyle(lineWidth: dynamicCoreWidth, lineCap: .round, lineJoin: .round)
        )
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
        layers: [NotchBeatWave.Layer],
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
                    for layer in layers {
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

        for layer in layers {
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
