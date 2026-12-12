import SwiftUI

/// Immutable snapshot passed into `NotchPulseRenderer` for each frame.
struct NotchPulseRenderState {
    let behavior: NotchSignalBehavior
    let incomingColor: Color
    let outgoingColor: Color?
    let outgoingOpacity: Double
    let outgoingPulsing: Bool
    let transitionStartDate: Date
    let isTransitioning: Bool
    let suppressBeatsAfterDate: Date?
    let strokeStyle: NotchStrokeStyle
    let reduceMotion: Bool
    let isPreviewing: Bool
    let isHovered: Bool
    let effectiveOpacity: Double

    var shouldBeat: Bool {
        behavior.shouldPulse && !reduceMotion
    }

    var isAnimating: Bool {
        shouldBeat || isTransitioning
    }
}

/// Shared SwiftUI `GraphicsContext` stroke/glow/beat-wave renderer used by both
/// the ambient hairline notch (`NotchOverlayView`) and expanding alerts (`NotchAlertView`).
enum NotchPulseRenderer {
    static func draw(
        fullPath: Path,
        in graphics: inout GraphicsContext,
        date: Date,
        state: NotchPulseRenderState
    ) {
        let activeBehavior = state.behavior
        let resolvedIncoming: Color = (state.isPreviewing && activeBehavior == .hidden)
            ? NotchSignalColor.green.swiftUIColor
            : state.incomingColor
        let shouldBeat = state.shouldBeat
        let isGlowPulse = activeBehavior.isGlowPulse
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

        let elapsed = date.timeIntervalSince(state.transitionStartDate)
        let rawProgress = state.reduceMotion ? 1.0 : (elapsed / NotchBeatWave.TRANSITION_DURATION_SECONDS)
        let inColorSweep = !state.reduceMotion && !isGlowPulse && rawProgress >= 0.0 && rawProgress < 1.0
        let inEntryBurst = !state.reduceMotion && !isGlowPulse && elapsed >= 0.0 && elapsed < entryBurstDuration
        let sweepFront = inColorSweep
            ? NotchBeatWave.transitionFront(forProgress: rawProgress)
            : 1.0
        let sweep = NotchColorSweep(front: sweepFront, direction: waveDirection)
        let waveLayers = pulseCount > 1 ? NotchBeatWave.BURST_LAYERS : NotchBeatWave.LAYERS
        let strokeStyle = state.strokeStyle

        // 1. Full-stroke breathing glow pulse (Low Battery / Charging Stall)
        if isGlowPulse {
            let factor = state.reduceMotion
                ? 0.85
                : NotchBeatWave.glowPulseFactor(elapsed: max(0.0, elapsed), period: period)
            let minCore = isUrgent ? 0.34 : 0.28
            let coreOpacity = minCore + (1.0 - minCore) * factor
            let glowOpacity = (isUrgent ? 0.14 : 0.10) + (isUrgent ? 0.72 : 0.56) * factor
            let glowBlur = strokeStyle.beatGlowBlur(baseBlur: isUrgent ? 3.2 : 2.6)
            _strokeFullGlowPulse(
                fullPath,
                in: &graphics,
                color: resolvedIncoming,
                style: strokeStyle,
                coreOpacity: coreOpacity,
                glowOpacity: glowOpacity,
                glowBlur: glowBlur,
                factor: factor
            )
            return
        }

        // 2. Outgoing color on regions not yet reached by the incoming wave
        if inColorSweep, let outgoingColor = state.outgoingColor, state.outgoingOpacity > 0.01 {
            let outBaseCore = (state.outgoingPulsing ? 0.34 : 0.85) * state.outgoingOpacity
            let outBaseGlow = (state.outgoingPulsing ? 0.10 : 0.20) * state.outgoingOpacity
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

        // 3. Incoming color on the region swept outward or inward
        for incomingRange in sweep.incomingRanges {
            let useDimBase = shouldBeat || pulseCount > 1
            let inBaseCore = useDimBase ? (isUrgent ? 0.32 : 0.38) : 0.85
            let inBaseGlow = useDimBase ? 0.10 : 0.20
            let arc = fullPath.trimmedPath(from: incomingRange.lowerBound, to: incomingRange.upperBound)
            _strokeArc(
                arc,
                in: &graphics,
                color: resolvedIncoming,
                style: strokeStyle,
                coreOpacity: inBaseCore,
                glowOpacity: inBaseGlow
            )
        }

        // 4. Entry color-sweep highlight or multi-pulse entry burst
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
                        color: resolvedIncoming,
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
                    color: resolvedIncoming,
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

        // 5. Ongoing symmetrical beat for pulsing signals
        guard shouldBeat else { return }
        if let cutoff = state.suppressBeatsAfterDate, date >= cutoff {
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
                    color: resolvedIncoming,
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
        let phaseOffset = period * NotchBeatWave.ACTIVE_FRACTION
        let cycleProgress = NotchBeatWave.cycleProgress(
            elapsed: beatElapsed + phaseOffset,
            period: period
        )
        let waveCenter = NotchBeatWave.waveCenter(forCycleProgress: cycleProgress)

        _strokeBeatWave(
            fullPath: fullPath,
            in: &graphics,
            color: resolvedIncoming,
            style: strokeStyle,
            layers: waveLayers,
            waveCenter: waveCenter,
            coreGain: isUrgent ? 1.0 : 0.85,
            glowGain: isUrgent ? 1.25 : 0.95,
            glowBlur: isUrgent ? 2.2 : 1.8
        )
    }

    /// Renders the active Music Beat Pulse style along the notch outline, coloring by frequency
    /// gradient (bass → treble) and scaling glow intensity & blur directly by beat amplitude.
    static func drawMusicBeats(
        fullPath: Path,
        in graphics: inout GraphicsContext,
        date: Date,
        style: MusicPulseStyle,
        beats: [MusicBeat],
        telemetry: MusicBeatTelemetry,
        lowColor: MusicBeatRGB,
        highColor: MusicBeatRGB,
        amplitudeGlowScale: Double,
        strokeStyle: NotchStrokeStyle
    ) {
        switch style {
        case .rimFlash:
            _drawMusicRimFlash(
                fullPath: fullPath,
                in: &graphics,
                date: date,
                beats: beats,
                lowColor: lowColor,
                highColor: highColor,
                amplitudeGlowScale: amplitudeGlowScale,
                strokeStyle: strokeStyle
            )
        case .amplitudeBar:
            _drawMusicAmplitudeBar(
                fullPath: fullPath,
                in: &graphics,
                date: date,
                beats: beats,
                telemetry: telemetry,
                lowColor: lowColor,
                highColor: highColor,
                amplitudeGlowScale: amplitudeGlowScale,
                strokeStyle: strokeStyle
            )
        case .spectrumZones:
            _drawMusicSpectrumZones(
                fullPath: fullPath,
                in: &graphics,
                date: date,
                telemetry: telemetry,
                lowColor: lowColor,
                highColor: highColor,
                amplitudeGlowScale: amplitudeGlowScale,
                strokeStyle: strokeStyle
            )
        case .inwardWave:
            _drawMusicWave(
                fullPath: fullPath,
                in: &graphics,
                date: date,
                beats: beats,
                inward: true,
                lowColor: lowColor,
                highColor: highColor,
                amplitudeGlowScale: amplitudeGlowScale,
                strokeStyle: strokeStyle
            )
        case .outwardWave:
            _drawMusicWave(
                fullPath: fullPath,
                in: &graphics,
                date: date,
                beats: beats,
                inward: false,
                lowColor: lowColor,
                highColor: highColor,
                amplitudeGlowScale: amplitudeGlowScale,
                strokeStyle: strokeStyle
            )
        }
    }

    private static func _drawMusicRimFlash(
        fullPath: Path,
        in graphics: inout GraphicsContext,
        date: Date,
        beats: [MusicBeat],
        lowColor: MusicBeatRGB,
        highColor: MusicBeatRGB,
        amplitudeGlowScale: Double,
        strokeStyle: NotchStrokeStyle
    ) {
        let flashLifetime = 0.58
        for beat in beats {
            let elapsed = date.timeIntervalSince(beat.date)
            guard elapsed >= 0, elapsed < flashLifetime else { continue }
            let normalized = elapsed / flashLifetime
            let attack = min(1.0, elapsed / 0.035)
            let decay = exp(-4.2 * normalized)
            let envelope = attack * decay
            let amp = min(1.0, max(0.0, beat.amplitude))
            let glowFactor = amp * amplitudeGlowScale
            let beatColor = MusicBeatRGB.lerp(lowColor, highColor, t: beat.frequencyPosition).swiftUIColor

            _strokeFullGlowPulse(
                fullPath,
                in: &graphics,
                color: beatColor,
                style: strokeStyle,
                coreOpacity: min(1.0, (0.45 + 0.55 * amp) * envelope),
                glowOpacity: min(1.0, (0.28 + 0.72 * glowFactor) * envelope),
                glowBlur: strokeStyle.beatGlowBlur(baseBlur: CGFloat(1.4 + 3.4 * glowFactor)),
                factor: min(1.4, glowFactor * envelope)
            )
        }
    }

    private static func _drawMusicAmplitudeBar(
        fullPath: Path,
        in graphics: inout GraphicsContext,
        date: Date,
        beats: [MusicBeat],
        telemetry: MusicBeatTelemetry,
        lowColor: MusicBeatRGB,
        highColor: MusicBeatRGB,
        amplitudeGlowScale: Double,
        strokeStyle: NotchStrokeStyle
    ) {
        let age = max(0, date.timeIntervalSince(telemetry.updatedAt))
        let freshness = max(0.0, 1.0 - age / 0.45)
        var level = telemetry.amplitude * freshness
        var freqPos = telemetry.frequencyPosition

        // Boost symmetrically on fresh beat hits for punchy kick response
        if let latest = beats.last {
            let beatElapsed = date.timeIntervalSince(latest.date)
            if beatElapsed >= 0, beatElapsed < 0.35 {
                let kick = latest.amplitude * exp(-6.0 * (beatElapsed / 0.35))
                if kick > level {
                    level = kick
                    freqPos = latest.frequencyPosition
                }
            }
        }

        guard level > 0.015 else { return }

        let halfSpan = min(0.5, 0.04 + 0.46 * pow(level, 0.85))
        let glowFactor = level * amplitudeGlowScale
        let barColor = MusicBeatRGB.lerp(lowColor, highColor, t: freqPos).swiftUIColor

        let innerStart = max(0.0, 0.5 - halfSpan)
        let innerEnd = min(1.0, 0.5 + halfSpan)
        let arc = fullPath.trimmedPath(from: innerStart, to: innerEnd)

        if strokeStyle.isGlowEnabled {
            let glowOpacity = min(1.0, (0.25 + 0.75 * glowFactor) * strokeStyle.glowOpacityScale)
            if glowOpacity > 0.005 {
                graphics.drawLayer { glow in
                    glow.opacity = glowOpacity
                    glow.addFilter(.blur(radius: strokeStyle.beatGlowBlur(baseBlur: CGFloat(1.2 + 3.2 * glowFactor))))
                    glow.stroke(
                        arc,
                        with: .color(barColor),
                        style: StrokeStyle(
                            lineWidth: styleLineWidth(strokeStyle.beatGlowLineWidth, glowFactor: glowFactor),
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                }
            }
        }

        graphics.stroke(
            arc,
            with: .color(barColor.opacity(min(1.0, 0.55 + 0.45 * level))),
            style: StrokeStyle(lineWidth: strokeStyle.coreLineWidth * CGFloat(1.0 + 0.25 * level), lineCap: .round, lineJoin: .round)
        )
    }

    private static func _drawMusicSpectrumZones(
        fullPath: Path,
        in graphics: inout GraphicsContext,
        date: Date,
        telemetry: MusicBeatTelemetry,
        lowColor: MusicBeatRGB,
        highColor: MusicBeatRGB,
        amplitudeGlowScale: Double,
        strokeStyle: NotchStrokeStyle
    ) {
        let age = max(0, date.timeIntervalSince(telemetry.updatedAt))
        let freshness = max(0.0, 1.0 - age / 0.45)
        guard freshness > 0.01 else { return }

        let midColor = MusicBeatRGB.lerp(lowColor, highColor, t: 0.5).swiftUIColor
        let zones: [(ranges: [ClosedRange<Double>], level: Double, color: Color)] = [
            // Bass: bottom center of the notch
            ([0.33...0.67], telemetry.bassLevel * freshness, lowColor.swiftUIColor),
            // Mid: left & right shoulders/sides
            ([0.15...0.36, 0.64...0.85], telemetry.midLevel * freshness, midColor),
            // Treble: outer left & right wings
            ([0.00...0.18, 0.82...1.00], telemetry.trebleLevel * freshness, highColor.swiftUIColor),
        ]

        for zone in zones {
            let level = min(1.0, max(0.0, zone.level))
            guard level > 0.02 else { continue }
            let glowFactor = level * amplitudeGlowScale

            for range in zone.ranges {
                let arc = fullPath.trimmedPath(from: range.lowerBound, to: range.upperBound)
                if strokeStyle.isGlowEnabled {
                    let glowOpacity = min(1.0, (0.22 + 0.78 * glowFactor) * strokeStyle.glowOpacityScale)
                    if glowOpacity > 0.005 {
                        graphics.drawLayer { glow in
                            glow.opacity = glowOpacity
                            glow.addFilter(.blur(radius: strokeStyle.beatGlowBlur(baseBlur: CGFloat(1.2 + 3.0 * glowFactor))))
                            glow.stroke(
                                arc,
                                with: .color(zone.color),
                                style: StrokeStyle(
                                    lineWidth: styleLineWidth(strokeStyle.beatGlowLineWidth, glowFactor: glowFactor),
                                    lineCap: .round,
                                    lineJoin: .round
                                )
                            )
                        }
                    }
                }

                graphics.stroke(
                    arc,
                    with: .color(zone.color.opacity(min(1.0, 0.35 + 0.65 * level))),
                    style: StrokeStyle(lineWidth: strokeStyle.coreLineWidth * CGFloat(0.95 + 0.3 * level), lineCap: .round, lineJoin: .round)
                )
            }
        }
    }

    private static func _drawMusicWave(
        fullPath: Path,
        in graphics: inout GraphicsContext,
        date: Date,
        beats: [MusicBeat],
        inward: Bool,
        lowColor: MusicBeatRGB,
        highColor: MusicBeatRGB,
        amplitudeGlowScale: Double,
        strokeStyle: NotchStrokeStyle
    ) {
        for beat in beats {
            let elapsed = date.timeIntervalSince(beat.date)
            guard elapsed >= 0, elapsed < MusicBeatMonitor.BEAT_LIFETIME else { continue }
            let normalized = elapsed / MusicBeatMonitor.BEAT_LIFETIME
            let eased = 1.0 - pow(1.0 - normalized, 1.6)
            let fade = 1.0 - normalized * normalized
            let amp = min(1.0, max(0.0, beat.amplitude))
            let glowFactor = amp * amplitudeGlowScale
            let beatColor = MusicBeatRGB.lerp(lowColor, highColor, t: beat.frequencyPosition).swiftUIColor
            let waveCenter = inward ? (1.22 - eased * 1.44) : (-0.22 + eased * 1.50)

            // Amplitude-driven full-notch soft bloom on punchy beats
            if strokeStyle.isGlowEnabled, glowFactor > 0.2 {
                let bloomOpacity = min(0.55, glowFactor * 0.26 * fade * strokeStyle.glowOpacityScale)
                if bloomOpacity > 0.005 {
                    graphics.drawLayer { bloom in
                        bloom.opacity = bloomOpacity
                        bloom.addFilter(.blur(radius: strokeStyle.beatGlowBlur(baseBlur: CGFloat(1.6 + 2.8 * glowFactor))))
                        bloom.stroke(
                            fullPath,
                            with: .color(beatColor),
                            style: StrokeStyle(
                                lineWidth: styleLineWidth(strokeStyle.beatGlowLineWidth, glowFactor: glowFactor),
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                    }
                }
            }

            _strokeBeatWave(
                fullPath: fullPath,
                in: &graphics,
                color: beatColor,
                style: strokeStyle,
                layers: NotchBeatWave.BURST_LAYERS,
                waveCenter: waveCenter,
                coreGain: (0.75 + 1.35 * amp) * fade,
                glowGain: (0.35 + 2.15 * glowFactor) * fade,
                glowBlur: CGFloat(1.0 + 3.2 * glowFactor)
            )
        }
    }

    // MARK: - Keyboard Typing Pulse

    /// Renders key presses along the notch or the bottom line. Typing and special keys use `keyColor` (white by default),
    /// ⌘/⌃/⌥ shortcuts use `shortcutColor`. Each special key has its own motion; `style` only changes
    /// how ordinary letters look.
    static func drawKeyboardPulses(
        fullPath: Path,
        in graphics: inout GraphicsContext,
        date: Date,
        style: KeyboardPulseStyle,
        keystrokes: [KeyboardKeystroke],
        keyColor: MusicBeatRGB,
        shortcutColor: MusicBeatRGB,
        glowScale: Double,
        strokeStyle: NotchStrokeStyle,
        surface: KeyboardPulseSurface = .notch
    ) {
        let key = keyColor.swiftUIColor
        let accent = shortcutColor.swiftUIColor
        let painter = _KeyPainter(
            fullPath: fullPath,
            strokeStyle: strokeStyle,
            glowScale: glowScale,
            spanScale: surface.spanScale
        )
        let isLine = surface == .bottomLine

        if style == .speedGlow {
            _drawKeyboardSpeedGlow(
                painter: painter,
                in: &graphics,
                date: date,
                keystrokes: keystrokes.filter { $0.action == .character },
                color: key
            )
        }

        for keystroke in keystrokes {
            let elapsed = date.timeIntervalSince(keystroke.date)
            guard elapsed >= 0 else { continue }
            let intensity = keystroke.intensity
            let keyPathPosition = surface.pathPosition(forKeyboardPosition: keystroke.position)

            switch keystroke.action {
            case .character:
                switch style {
                case .keyPosition:
                    _drawKeySpark(painter: painter, in: &graphics, elapsed: elapsed, center: keyPathPosition, color: key, intensity: intensity)
                case .centerRipple:
                    _drawKeyWave(painter: painter, in: &graphics, elapsed: elapsed, lifetime: 0.62, inward: false, color: key, intensity: intensity)
                case .speedGlow:
                    break
                }

            case .space:
                // Wide wave radiating from the center out to both wings.
                _drawKeyWave(painter: painter, in: &graphics, elapsed: elapsed, lifetime: 0.7, inward: false, color: key, intensity: 1.0)

            case .delete where isLine:
                // Above the Delete key, a dash slides back to the left and shrinks, like a cursor erasing.
                let lifetime = 0.45
                guard elapsed < lifetime else { continue }
                let t = 1.0 - pow(1.0 - elapsed / lifetime, 1.8)
                let gain = 0.95 * _attack(elapsed) * (1.0 - pow(elapsed / lifetime, 2.0))
                painter.segment(in: &graphics, center: keyPathPosition - 0.07 * t, halfSpan: 0.035 * (1.0 - 0.8 * t), color: key, gain: gain)

            case .delete:
                // The bottom edge lights up and retracts into the center, like text being erased.
                let lifetime = 0.45
                guard elapsed < lifetime else { continue }
                let t = elapsed / lifetime
                let halfSpan = 0.25 * (1.0 - pow(t, 0.8))
                painter.segment(in: &graphics, center: 0.5, halfSpan: halfSpan, color: key, gain: 0.9 * (1.0 - t * t) * _attack(elapsed))

            case .enter where isLine:
                // A bright burst above Return spreads out along the line.
                let lifetime = 0.6
                guard elapsed < lifetime else { continue }
                let t = 1.0 - pow(1.0 - elapsed / lifetime, 2.0)
                let envelope = _attack(elapsed) * exp(-3.6 * elapsed / lifetime)
                painter.segment(in: &graphics, center: keyPathPosition, halfSpan: 0.03, color: key, gain: envelope)
                painter.segment(in: &graphics, center: keyPathPosition, halfSpan: 0.03 + 0.17 * t, color: key, gain: 0.55 * envelope)

            case .enter:
                // Whole rim flashes, then a fast ripple confirms outward.
                let lifetime = 0.55
                guard elapsed < lifetime else { continue }
                let envelope = _attack(elapsed) * exp(-4.2 * elapsed / lifetime)
                painter.rim(in: &graphics, color: key, gain: envelope)
                _drawKeyWave(painter: painter, in: &graphics, elapsed: elapsed - 0.08, lifetime: 0.45, inward: false, color: key, intensity: 0.8)

            case .tab(let reverse):
                // A comet crosses the full notch: left → right, or right → left for Shift+Tab.
                let lifetime = 0.5
                guard elapsed < lifetime else { continue }
                let t = 1.0 - pow(1.0 - elapsed / lifetime, 1.6)
                let head = reverse ? (0.92 - 0.84 * t) : (0.08 + 0.84 * t)
                let trailDirection = reverse ? 1.0 : -1.0
                let fade = 1.0 - pow(elapsed / lifetime, 3.0)
                for index in 0..<5 {
                    let offset = Double(index) * 0.022 * trailDirection
                    let gain = fade * (1.0 - Double(index) * 0.19)
                    painter.segment(in: &graphics, center: head + offset, halfSpan: 0.02, color: key, gain: gain)
                }

            case .capsLock(let isOn) where isLine:
                // The spot above Caps Lock blinks: twice when turned on, once (dimmer) when off.
                for gain in _capsLockBlinks(elapsed: elapsed, isOn: isOn) {
                    painter.segment(in: &graphics, center: keyPathPosition, halfSpan: 0.035, color: key, gain: gain)
                }

            case .capsLock(let isOn):
                // Both bottom corners blink: twice when Caps Lock turns on, once (dimmer) when off.
                for gain in _capsLockBlinks(elapsed: elapsed, isOn: isOn) {
                    painter.segment(in: &graphics, center: 0.27, halfSpan: 0.05, color: key, gain: gain)
                    painter.segment(in: &graphics, center: 0.73, halfSpan: 0.05, color: key, gain: gain)
                }

            case .arrow(let direction) where isLine:
                // Above the arrow keys: ← → slide sideways, ↑ swells, ↓ shrinks.
                let lifetime = 0.38
                guard elapsed < lifetime else { continue }
                let t = 1.0 - pow(1.0 - elapsed / lifetime, 2.2)
                let gain = _attack(elapsed) * (1.0 - pow(elapsed / lifetime, 2.0))
                switch direction {
                case .left:
                    painter.segment(in: &graphics, center: keyPathPosition - 0.06 * t, halfSpan: 0.025, color: key, gain: gain)
                case .right:
                    painter.segment(in: &graphics, center: keyPathPosition + 0.06 * t, halfSpan: 0.025, color: key, gain: gain)
                case .up:
                    painter.segment(in: &graphics, center: keyPathPosition, halfSpan: 0.008 + 0.035 * t, color: key, gain: gain)
                case .down:
                    painter.segment(in: &graphics, center: keyPathPosition, halfSpan: 0.043 - 0.037 * t, color: key, gain: gain)
                }

            case .arrow(let direction):
                // A short dash nudges in the arrow's direction.
                let lifetime = 0.38
                guard elapsed < lifetime else { continue }
                let t = 1.0 - pow(1.0 - elapsed / lifetime, 2.2)
                let gain = _attack(elapsed) * (1.0 - pow(elapsed / lifetime, 2.0))
                let paths: [(Double, Double)] = switch direction {
                case .left: [(0.5, 0.33)]
                case .right: [(0.5, 0.67)]
                case .up: [(0.28, 0.15), (0.72, 0.85)]
                case .down: [(0.15, 0.28), (0.85, 0.72)]
                }
                for (from, to) in paths {
                    painter.segment(in: &graphics, center: from + (to - from) * t, halfSpan: 0.03, color: key, gain: gain)
                }

            case .shortcut(.copy, _):
                // The key's spark splits into two copies that drift apart.
                let lifetime = 0.6
                guard elapsed < lifetime else { continue }
                let t = 1.0 - pow(1.0 - elapsed / lifetime, 2.0)
                let gain = _attack(elapsed) * (1.0 - pow(elapsed / lifetime, 2.0))
                let split = 0.1 * t
                painter.segment(in: &graphics, center: keyPathPosition - split, halfSpan: 0.026, color: accent, gain: gain)
                painter.segment(in: &graphics, center: keyPathPosition + split, halfSpan: 0.026, color: accent, gain: gain)

            case .shortcut(.paste, _) where isLine:
                // Two sparks pour in from either side and land as a bloom above the V key.
                let travel = 0.36
                if elapsed < travel {
                    let t = 1.0 - pow(1.0 - elapsed / travel, 1.8)
                    let gain = _attack(elapsed) * (0.6 + 0.4 * t)
                    let distance = 0.16 * (1.0 - t)
                    painter.segment(in: &graphics, center: keyPathPosition - distance, halfSpan: 0.022, color: accent, gain: gain)
                    painter.segment(in: &graphics, center: keyPathPosition + distance, halfSpan: 0.022, color: accent, gain: gain)
                }
                _drawPasteBloom(painter: painter, in: &graphics, elapsed: elapsed, center: keyPathPosition, start: travel - 0.04, color: accent)

            case .shortcut(.paste, _):
                // Waves pour in from both wings and land as a bloom at the center.
                _drawKeyWave(painter: painter, in: &graphics, elapsed: elapsed, lifetime: 0.5, inward: true, color: accent, intensity: 0.9)
                _drawPasteBloom(painter: painter, in: &graphics, elapsed: elapsed, center: 0.5, start: 0.38, color: accent)

            case .shortcut(.other, let modifierPositions):
                // A bridge lights up between the held modifier key(s) and the pressed key.
                let lifetime = 0.6
                guard elapsed < lifetime else { continue }
                let gain = _attack(elapsed) * (1.0 - pow(elapsed / lifetime, 2.0))
                let points = (modifierPositions + [keystroke.position]).map(surface.pathPosition(forKeyboardPosition:))
                let low = points.min() ?? keyPathPosition
                let high = points.max() ?? keyPathPosition
                let grow = min(1.0, elapsed / 0.14)
                let bridgeHalf = (high - low) * 0.5 * grow
                painter.segment(
                    in: &graphics,
                    center: (low + high) * 0.5,
                    halfSpan: bridgeHalf + 0.012 * surface.spanScale,
                    color: accent,
                    gain: 0.5 * gain,
                    scalesSpan: false
                )
                for point in points {
                    painter.segment(in: &graphics, center: point, halfSpan: 0.022, color: accent, gain: gain)
                }
            }
        }
    }

    private static func _attack(_ elapsed: TimeInterval) -> Double {
        min(1.0, max(0.0, elapsed / 0.025))
    }

    /// Gains of the Caps Lock blinks active at `elapsed`: two blinks when turned on, one dimmer blink when off.
    private static func _capsLockBlinks(elapsed: TimeInterval, isOn: Bool) -> [Double] {
        let blinkLength = 0.22
        let starts = isOn ? [0.0, 0.26] : [0.0]
        let peak = isOn ? 1.0 : 0.55
        return starts.compactMap { start in
            let local = elapsed - start
            guard local >= 0, local < blinkLength else { return nil }
            return peak * sin(.pi * local / blinkLength)
        }
    }

    private static func _drawPasteBloom(
        painter: _KeyPainter,
        in graphics: inout GraphicsContext,
        elapsed: TimeInterval,
        center: Double,
        start: TimeInterval,
        color: Color
    ) {
        let bloomLength = 0.4
        let local = elapsed - start
        guard local >= 0, local < bloomLength else { return }
        let gain = sin(.pi * min(1.0, local / 0.06) * 0.5) * (1.0 - local / bloomLength)
        painter.segment(in: &graphics, center: center, halfSpan: 0.06 + 0.06 * local / bloomLength, color: color, gain: gain)
    }

    private static func _drawKeySpark(
        painter: _KeyPainter,
        in graphics: inout GraphicsContext,
        elapsed: TimeInterval,
        center: Double,
        color: Color,
        intensity: Double
    ) {
        let lifetime = 0.6
        guard elapsed < lifetime else { return }
        let t = elapsed / lifetime
        let gain = _attack(elapsed) * (1.0 - t) * (1.0 - t) * (0.55 + 0.45 * intensity)
        let spread = 0.022 * (1.0 + 1.4 * (1.0 - pow(1.0 - t, 2.0)))
        painter.segment(in: &graphics, center: center, halfSpan: spread, color: color, gain: gain)
    }

    private static func _drawKeyWave(
        painter: _KeyPainter,
        in graphics: inout GraphicsContext,
        elapsed: TimeInterval,
        lifetime: TimeInterval,
        inward: Bool,
        color: Color,
        intensity: Double
    ) {
        guard elapsed >= 0, elapsed < lifetime else { return }
        let normalized = elapsed / lifetime
        let eased = 1.0 - pow(1.0 - normalized, 1.6)
        let fade = 1.0 - normalized * normalized
        let glowFactor = intensity * painter.glowScale
        _strokeBeatWave(
            fullPath: painter.fullPath,
            in: &graphics,
            color: color,
            style: painter.strokeStyle,
            layers: NotchBeatWave.BURST_LAYERS,
            waveCenter: inward ? (1.22 - eased * 1.44) : (-0.22 + eased * 1.50),
            coreGain: (0.6 + 1.0 * intensity) * fade,
            glowGain: (0.3 + 1.6 * glowFactor) * fade,
            glowBlur: CGFloat(1.0 + 2.6 * glowFactor)
        )
    }

    private static func _drawKeyboardSpeedGlow(
        painter: _KeyPainter,
        in graphics: inout GraphicsContext,
        date: Date,
        keystrokes: [KeyboardKeystroke],
        color: Color
    ) {
        // Each key adds a decaying contribution, so the sum tracks typing tempo.
        var level = 0.0
        for keystroke in keystrokes {
            let elapsed = date.timeIntervalSince(keystroke.date)
            guard elapsed >= 0, elapsed < KeyboardPulseTuning.KEYSTROKE_LIFETIME else { continue }
            level += 0.24 * min(1.0, elapsed / 0.04) * exp(-3.0 * elapsed)
        }
        level = min(1.0, level)
        guard level > 0.01 else { return }
        painter.rim(in: &graphics, color: color, gain: level)
    }

    /// Shared drawing primitives for keyboard motions: a feathered glowing segment and a full-rim glow.
    private struct _KeyPainter {
        let fullPath: Path
        let strokeStyle: NotchStrokeStyle
        let glowScale: Double
        let spanScale: Double

        /// Feathered segment centered at path position `center` (`0...1`), clipped to the path ends.
        /// `halfSpan` is multiplied by `spanScale` unless `scalesSpan` is `false` (for spans between two key positions).
        func segment(
            in graphics: inout GraphicsContext,
            center: Double,
            halfSpan rawHalfSpan: Double,
            color: Color,
            gain: Double,
            scalesSpan: Bool = true
        ) {
            let halfSpan = scalesSpan ? rawHalfSpan * spanScale : rawHalfSpan
            guard gain > 0.005, halfSpan > 0 else { return }
            let featherScales: [Double] = [1.0, 0.72, 0.48, 0.28]
            let coreOpacities: [Double] = [0.16, 0.22, 0.30, 0.42]

            func trimmed(_ scale: Double) -> Path? {
                let low = max(0.0, center - halfSpan * scale)
                let high = min(1.0, center + halfSpan * scale)
                guard high > low else { return nil }
                return fullPath.trimmedPath(from: low, to: high)
            }

            if strokeStyle.isGlowEnabled {
                let glowOpacity = min(1.0, gain * (0.35 + 0.65 * glowScale) * strokeStyle.glowOpacityScale)
                if glowOpacity > 0.005, let arc = trimmed(1.15) {
                    graphics.drawLayer { glow in
                        glow.opacity = glowOpacity
                        glow.addFilter(.blur(radius: strokeStyle.beatGlowBlur(baseBlur: CGFloat(1.2 + 2.2 * glowScale))))
                        glow.stroke(
                            arc,
                            with: .color(color),
                            style: StrokeStyle(lineWidth: strokeStyle.beatGlowLineWidth, lineCap: .round, lineJoin: .round)
                        )
                    }
                }
            }

            for (scale, opacity) in zip(featherScales, coreOpacities) {
                guard let arc = trimmed(scale) else { continue }
                graphics.stroke(
                    arc,
                    with: .color(color.opacity(min(1.0, opacity * gain * 2.2))),
                    style: StrokeStyle(lineWidth: strokeStyle.beatCoreLineWidth, lineCap: .round, lineJoin: .round)
                )
            }
        }

        func rim(in graphics: inout GraphicsContext, color: Color, gain: Double) {
            guard gain > 0.005 else { return }
            let glowFactor = gain * glowScale
            NotchPulseRenderer._strokeFullGlowPulse(
                fullPath,
                in: &graphics,
                color: color,
                style: strokeStyle,
                coreOpacity: min(1.0, 0.9 * gain),
                glowOpacity: min(1.0, gain * (0.35 + 0.65 * glowScale)),
                glowBlur: strokeStyle.beatGlowBlur(baseBlur: CGFloat(1.2 + 2.6 * glowFactor)),
                factor: min(1.4, glowFactor)
            )
        }
    }

    private static func styleLineWidth(_ base: CGFloat, glowFactor: Double) -> CGFloat {
        base * CGFloat(0.9 + 0.55 * min(2.0, glowFactor))
    }

    private static func _strokeFullGlowPulse(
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

    private static func _strokeArc(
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

    private static func _strokeBeatWave(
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
}
