import AppKit
import SwiftUI

extension AgentAlert {
    var statusLabel: String {
        if isError { return "Error" }
        return blocked ? "Needs you" : "Finished"
    }

    var tint: Color {
        if isError { return NotchSignalColor.red.swiftUIColor }
        return Color(nsColor: blocked ? .systemOrange : .systemGreen)
    }

    /// The workspace/project names the notification; without one the agent name does.
    var title: String {
        space.isEmpty ? agent : space
    }

    var sourceDisplayLabel: String {
        switch source {
        case "herdr":
            return "Herdr"
        default:
            return agent.isEmpty ? agentKind.displayName : agent
        }
    }
}

/// Concave-shouldered notch silhouette that grows smoothly from the physical hardware notch.
/// Supports both a closed fill/clip polygon (`closed: true`) and an open symmetric wing-to-wing
/// contour (`closed: false`) for continuous `trimmedPath` beat/glow pulses.
nonisolated struct NotchExpandingShape: Shape {
    var width: CGFloat
    var height: CGFloat
    var top: CGFloat
    var bottom: CGFloat
    var closed: Bool = true
    var wingLength: CGFloat = 0
    var outset: CGFloat = 0
    var topEdgeInset: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(width, height), AnimatablePair(top, bottom)) }
        set {
            width = newValue.first.first
            height = newValue.first.second
            top = newValue.second.first
            bottom = newValue.second.second
        }
    }

    func path(in frame: CGRect) -> Path {
        let expandedWidth = width + outset * 2
        let expandedHeight = max(top + 2, height + outset - topEdgeInset)
        let r = CGRect(
            x: frame.midX - expandedWidth / 2,
            y: frame.minY + topEdgeInset,
            width: expandedWidth,
            height: expandedHeight
        )
        let safeTop = max(0, min(top, (r.height - 2) / 2, r.width / 4))
        let left = r.minX + safeTop
        let right = r.maxX - safeTop
        let b = min((bottom + outset * 0.5) * 1.28, max(2, r.height - safeTop), max(2, (right - left) / 2))
        let k = b * 0.64

        var p = Path()
        if wingLength > 0.5 {
            p.move(to: CGPoint(x: r.minX - wingLength, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        } else {
            p.move(to: CGPoint(x: r.minX, y: r.minY))
        }
        p.addCurve(
            to: CGPoint(x: left, y: r.minY + safeTop),
            control1: CGPoint(x: r.minX + safeTop * 0.6, y: r.minY),
            control2: CGPoint(x: left, y: r.minY + safeTop * 0.4)
        )
        p.addLine(to: CGPoint(x: left, y: r.maxY - b))
        p.addCurve(
            to: CGPoint(x: left + b, y: r.maxY),
            control1: CGPoint(x: left, y: r.maxY - b + k),
            control2: CGPoint(x: left + b - k, y: r.maxY)
        )
        p.addLine(to: CGPoint(x: right - b, y: r.maxY))
        p.addCurve(
            to: CGPoint(x: right, y: r.maxY - b),
            control1: CGPoint(x: right - b + k, y: r.maxY),
            control2: CGPoint(x: right, y: r.maxY - b + k)
        )
        p.addLine(to: CGPoint(x: right, y: r.minY + safeTop))
        p.addCurve(
            to: CGPoint(x: r.maxX, y: r.minY),
            control1: CGPoint(x: right, y: r.minY + safeTop * 0.4),
            control2: CGPoint(x: r.maxX - safeTop * 0.6, y: r.minY)
        )
        if wingLength > 0.5 {
            p.addLine(to: CGPoint(x: r.maxX + wingLength, y: r.minY))
        }
        if closed {
            p.closeSubpath()
        }
        return p
    }
}

nonisolated struct AlertCheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.28, y: r.minY + r.height * 0.53))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.44, y: r.minY + r.height * 0.68))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.73, y: r.minY + r.height * 0.35))
        return p
    }
}

struct AlertStatusGlyph: View {
    let alert: AgentAlert
    let shown: Bool
    let still: Bool

    var body: some View {
        ZStack {
            if alert.blocked {
                if shown && !still {
                    Circle()
                        .stroke(alert.tint, lineWidth: 1.5)
                        .phaseAnimator([false, true]) { ring, out in
                            ring.scaleEffect(out ? 1.6 : 1).opacity(out ? 0 : 0.7)
                        } animation: { out in
                            out ? .easeOut(duration: 1.3) : .linear(duration: 0.01)
                        }
                }
                Circle().fill(alert.tint.opacity(0.22))
                Image(systemName: alert.isError ? "xmark" : "exclamationmark")
                    .font(.system(size: 9.5, weight: .heavy))
                    .foregroundStyle(alert.tint)
            } else {
                Circle().fill(alert.tint.opacity(0.22))
                AlertCheckShape()
                    .trim(from: 0, to: shown ? 1 : 0)
                    .stroke(alert.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .animation(.easeOut(duration: 0.32).delay(0.22), value: shown)
            }
        }
        .frame(width: 18, height: 18)
    }
}

/// Renders the agent's icon from Herdr's SVG icon directory when installed, or built-in vector emblems.
struct AgentAlertIconView: View {
    let alert: AgentAlert
    let useLiquidGlass: Bool

    private static let svgMarks: [(match: String, file: String, template: Bool)] = [
        ("claude", "claude", false),
        ("codex", "codex", false),
        ("antigravity", "antigravity", false),
        ("gemini", "gemini", true),
        ("copilot", "copilot", true),
        ("cursor", "cursor", true),
    ]

    private var _herdrSVG: (NSImage, Bool)? {
        let name = alert.agent.lowercased()
        let fallbackName = alert.agentKind.rawValue.lowercased()
        guard let mark = Self.svgMarks.first(where: { name.contains($0.match) || fallbackName.contains($0.match) }) else {
            return nil
        }
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/herdr-app/icons/\(mark.file).svg").path
        guard let svg = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let sized = svg.replacingOccurrences(of: "\"1em\"", with: "\"96\"")
        return NSImage(data: Data(sized.utf8)).map { ($0, mark.template) }
    }

    private var _fallbackSymbol: (symbol: String, accent: Color) {
        let lowered = alert.agent.lowercased()
        if lowered.contains("copilot") {
            return ("chevron.left.forwardslash.chevron.right", Color(red: 0.45, green: 0.72, blue: 1.0))
        }
        switch alert.agentKind {
        case .claude:
            return ("sparkles", Color(red: 0.92, green: 0.56, blue: 0.36))
        case .gemini:
            return ("sparkle", Color(red: 0.42, green: 0.68, blue: 1.0))
        case .antigravity:
            return ("paperplane.fill", Color(red: 0.22, green: 0.78, blue: 1.0))
        case .codex:
            return ("chevron.left.forwardslash.chevron.right", Color(red: 0.25, green: 0.86, blue: 0.55))
        case .cursor:
            return ("cursorarrow.rays", Color(red: 0.72, green: 0.58, blue: 1.0))
        case .generic:
            return ("terminal.fill", .white.opacity(0.88))
        }
    }

    var body: some View {
        let badge = ZStack {
            if let (picture, template) = _herdrSVG {
                Image(nsImage: picture)
                    .renderingMode(template ? .template : .original)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .foregroundStyle(.white)
                    .frame(width: 23, height: 23)
            } else {
                let fallback = _fallbackSymbol
                Image(systemName: fallback.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(fallback.accent)
            }
        }
        .frame(width: 38, height: 38)

        if #available(macOS 26, *), useLiquidGlass {
            badge
                .glassEffect(
                    .regular.tint(_fallbackSymbol.accent.opacity(0.18)),
                    in: .rect(cornerRadius: 11)
                )
        } else {
            badge
                .background {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.13), .white.opacity(0.07)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
                        }
                }
        }
    }
}

struct NotchAlertView: View {
    let model: NotchAlertModel
    let coordinator: NotchSignalCoordinator
    @Bindable var settings: AppSettings

    @Environment(\.accessibilityReduceMotion) private var _reduceMotion
    @State private var _hovering = false
    @State private var _pressed = false
    @State private var _previewPulseStart = Date.now

    static let width: CGFloat = 390
    static let maxBody: CGFloat = 92
    private static let overlayHorizontalMargin: CGFloat = 60
    private static let textLeading: CGFloat = 84
    private static let textTrailing: CGFloat = 28

    private var _bodyHeight: CGFloat {
        guard let message = model.current?.message, !message.isEmpty else { return 62 }
        let oneLine = (message as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12)]).width
        return oneLine <= Self.width - Self.textLeading - Self.textTrailing ? 76 : Self.maxBody
    }

    var body: some View {
        let notch = model.notchSize
        let expanded = model.stage == .expanded
        let p = _reduceMotion ? (expanded ? 1.0 : 0.0) : model.progress
        let fade = min(max((p - 0.30) / 0.60, 0), 1)
        let currentWidth = _mix(notch.width, Self.width, p)
        let currentHeight = _mix(notch.height, notch.height + _bodyHeight, p)
        let currentTop = _mix(0, 12, p)
        let currentBottom = _mix(9, 28, p)
        let shape = NotchExpandingShape(
            width: currentWidth,
            height: currentHeight,
            top: currentTop,
            bottom: currentBottom
        )
        let strokeStyle = NotchStrokeStyle.resolve(
            strokeWidth: settings.strokeWidth,
            glowIntensity: settings.glowIntensity
        )
        let outlineWing = _mix(NotchGeometry.WING_LENGTH * 0.55, 18, p)
        let outlineShape = NotchExpandingShape(
            width: currentWidth,
            height: currentHeight,
            top: max(2, _mix(4, 12, p)),
            bottom: currentBottom,
            closed: false,
            wingLength: outlineWing,
            outset: strokeStyle.outset,
            topEdgeInset: strokeStyle.topEdgeInset
        )

        let canvas = ZStack(alignment: .topLeading) {
            Color.clear
            if let alert = model.current {
                _header(alert)
                _details(alert)
                AgentAlertIconView(alert: alert, useLiquidGlass: settings.liquidGlassAlertsEnabled)
                    .position(x: 50, y: notch.height + _bodyHeight / 2 - 5)
                    .id(alert.id)
                    .transition(.opacity)
                AlertStatusGlyph(alert: alert, shown: expanded, still: _reduceMotion)
                    .position(x: Self.width - 37, y: notch.height / 2)
                    .id(alert.id)
            }
        }
        .frame(width: Self.width, height: notch.height + _bodyHeight, alignment: .topLeading)
        .scaleEffect(_mix(0.55, 1, p), anchor: .top)
        .blur(radius: _reduceMotion ? 0 : 8 * (1 - fade))
        .opacity(fade)

        ZStack(alignment: .topLeading) {
            shape.fill(.black)
            canvas
            shape
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.35),
                            .init(
                                color: _rimColor(for: model.current),
                                location: 1
                            ),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
                .opacity(fade)
        }
        .frame(width: Self.width, height: notch.height + Self.maxBody, alignment: .topLeading)
        .clipShape(shape)
        .contentShape(shape)
        .shadow(
            color: .black.opacity(fade * (_hovering ? 0.52 : 0.38)),
            radius: _hovering ? 24 : 18,
            y: _hovering ? 11 : 8
        )
        .overlay(alignment: .top) {
            if settings.expandingAlertPulseEnabled {
                _rimPulseOverlay(
                    outlineShape: outlineShape,
                    expandedWidth: currentWidth,
                    wingLength: outlineWing,
                    strokeStyle: strokeStyle
                )
            }
        }
        .opacity(_reduceMotion ? fade : 1)
        .scaleEffect(_pressed ? 0.975 : (_hovering && expanded && !_reduceMotion ? 1.016 : 1), anchor: .top)
        .animation(NotchAlertMotion.hover, value: _hovering)
        .animation(NotchAlertMotion.hover, value: _pressed)
        .onHover { inside in
            _hovering = inside
            model.hover(inside)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in _pressed = true }
                .onEnded { drag in
                    _pressed = false
                    if drag.predictedEndTranslation.height < -30 {
                        model.dismiss()
                    } else if abs(drag.translation.width) < 12 && abs(drag.translation.height) < 12 {
                        model.activate()
                    }
                }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contextMenu {
            Toggle("Mute Alert Sounds", isOn: $settings.alertSoundsMuted)
            Button("AI Agents Settings…") {
                model.onSettings()
            }
            Divider()
            Button("Dismiss") {
                model.dismiss()
            }
        }
        .onChange(of: model.current?.id) { _, _ in
            _previewPulseStart = .now
        }
        .onChange(of: model.stage) { _, stage in
            if stage == .hidden {
                _hovering = false
                _pressed = false
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func _resolvedPulseState(style: NotchStrokeStyle) -> NotchPulseRenderState {
        let renderedIdentity = coordinator.renderedIdentity
        let compositorActive = coordinator.signalOpacity > 0.01

        // When the user triggers a Settings preview alert while the ambient compositor is idle,
        // synthesize the matching agent signal pulse so the rim pulse toggle can be inspected live.
        if !compositorActive,
           settings.previewState == nil,
           let alert = model.current,
           alert.preview {
            let previewKind: NotchPreviewState = alert.isError
                ? .agentError
                : (alert.blocked ? .agentApproval : .agentDone)
            let previewSignal = previewKind.resolvedSignal(token: 1)
            return NotchPulseRenderState(
                behavior: previewSignal.behavior,
                incomingColor: previewSignal.color.swiftUIColor,
                outgoingColor: nil,
                outgoingOpacity: 0.0,
                outgoingPulsing: false,
                transitionStartDate: _previewPulseStart,
                isTransitioning: true,
                suppressBeatsAfterDate: nil,
                strokeStyle: style,
                reduceMotion: _reduceMotion,
                isPreviewing: true,
                isHovered: _hovering,
                effectiveOpacity: 1.0
            )
        }

        let effectiveOpacity = _hovering && coordinator.signalOpacity > 0.01
            ? max(coordinator.signalOpacity, 0.78)
            : coordinator.signalOpacity

        return NotchPulseRenderState(
            behavior: renderedIdentity.behavior,
            incomingColor: renderedIdentity.color.swiftUIColor,
            outgoingColor: coordinator.outgoingColor?.swiftUIColor,
            outgoingOpacity: coordinator.outgoingOpacity,
            outgoingPulsing: coordinator.outgoingPulsing,
            transitionStartDate: coordinator.transitionStartDate,
            isTransitioning: coordinator.isTransitioning,
            suppressBeatsAfterDate: coordinator.suppressBeatsAfterDate,
            strokeStyle: style,
            reduceMotion: _reduceMotion,
            isPreviewing: settings.isPreviewingAppearance,
            isHovered: _hovering,
            effectiveOpacity: effectiveOpacity
        )
    }

    private func _rimPulseOverlay(
        outlineShape: NotchExpandingShape,
        expandedWidth: CGFloat,
        wingLength: CGFloat,
        strokeStyle: NotchStrokeStyle
    ) -> some View {
        let overlayWidth = Self.width + Self.overlayHorizontalMargin
        let overlayHeight = model.notchSize.height + Self.maxBody + 24
        let pulseState = _resolvedPulseState(style: strokeStyle)

        return TimelineView(
            .animation(
                minimumInterval: 1.0 / 60.0,
                paused: !pulseState.isAnimating || model.progress <= 0.001
            )
        ) { context in
            Canvas(opaque: false, rendersAsynchronously: false) { graphics, size in
                let fullPath = outlineShape.path(in: CGRect(origin: .zero, size: size))
                NotchPulseRenderer.draw(
                    fullPath: fullPath,
                    in: &graphics,
                    date: context.date,
                    state: pulseState
                )
            }
            .mask(
                _expandedWingMask(
                    totalWidth: overlayWidth,
                    expandedWidth: expandedWidth,
                    wingLength: wingLength,
                    outset: strokeStyle.outset
                )
            )
            .opacity(pulseState.effectiveOpacity * min(1.0, max(0.0, model.progress * 2.2)))
        }
        .frame(width: overlayWidth, height: overlayHeight, alignment: .top)
        .allowsHitTesting(false)
    }

    private func _expandedWingMask(
        totalWidth: CGFloat,
        expandedWidth: CGFloat,
        wingLength: CGFloat,
        outset: CGFloat
    ) -> LinearGradient {
        let safeTotal = max(1, totalWidth)
        let center = safeTotal / 2
        let leftShoulder = center - expandedWidth / 2 - outset
        let rightShoulder = center + expandedWidth / 2 + outset
        let wing = max(1, wingLength)

        func stop(_ x: CGFloat, opacity: Double) -> Gradient.Stop {
            Gradient.Stop(
                color: .white.opacity(opacity),
                location: min(1.0, max(0.0, x / safeTotal))
            )
        }

        return LinearGradient(
            stops: [
                stop(leftShoulder - wing, opacity: 0.0),
                stop(leftShoulder - wing * 0.62, opacity: 0.16),
                stop(leftShoulder - wing * 0.30, opacity: 0.55),
                stop(leftShoulder, opacity: 1.0),
                stop(rightShoulder, opacity: 1.0),
                stop(rightShoulder + wing * 0.30, opacity: 0.55),
                stop(rightShoulder + wing * 0.62, opacity: 0.16),
                stop(rightShoulder + wing, opacity: 0.0),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private func _mix(_ from: CGFloat, _ to: CGFloat, _ progress: CGFloat) -> CGFloat {
        from + (to - from) * progress
    }

    private func _rimColor(for alert: AgentAlert?) -> Color {
        if #available(macOS 26, *), settings.liquidGlassAlertsEnabled, let alert {
            return alert.tint.opacity(_hovering ? 0.32 : 0.14)
        }
        return .white.opacity(_hovering ? 0.16 : 0.07)
    }

    private func _header(_ alert: AgentAlert) -> some View {
        let canFocus = model.canActivate(alert)
        let titleText = (_hovering && canFocus) ? "Open ↗" : alert.sourceDisplayLabel
        return HStack(spacing: 6) {
            Text(titleText)
                .contentTransition(.opacity)
                .foregroundStyle(.white.opacity((_hovering && canFocus) ? 0.85 : 0.38))
            Spacer()
            if model.waiting > 0 {
                _waitingBadge
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.leading, 30)
        .padding(.trailing, 30)
        .frame(width: Self.width, height: model.notchSize.height)
    }

    @ViewBuilder
    private var _waitingBadge: some View {
        let label = Text("+\(model.waiting)")
            .contentTransition(.numericText())
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.78))
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)

        if #available(macOS 26, *), settings.liquidGlassAlertsEnabled {
            label
                .glassEffect(.regular, in: .capsule)
                .padding(.trailing, 24)
        } else {
            label
                .background(Capsule().fill(.white.opacity(0.13)))
                .padding(.trailing, 24)
        }
    }

    private func _details(_ alert: AgentAlert) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(alert.title)
                .font(.system(size: 14.5, weight: .semibold))
                .tracking(-0.15)
                .foregroundStyle(.white)
            HStack(spacing: 5) {
                if !alert.space.isEmpty {
                    Text(alert.agent).foregroundStyle(.white.opacity(0.78))
                    Text("·").foregroundStyle(.white.opacity(0.30))
                }
                Text(alert.statusLabel).foregroundStyle(alert.tint)
                if !alert.tab.isEmpty {
                    Text("·  \(alert.tab)").foregroundStyle(.white.opacity(0.36))
                }
            }
            .font(.system(size: 12, weight: .medium))

            if !alert.message.isEmpty {
                Text(alert.message)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.52))
                    .lineLimit(2)
                    .padding(.top, 2)
            }
        }
        .lineLimit(1)
        .frame(
            width: Self.width - Self.textLeading - Self.textTrailing,
            height: _bodyHeight - 10,
            alignment: .leading
        )
        .offset(x: Self.textLeading, y: model.notchSize.height)
        .id(alert.id)
        .transition(.opacity)
    }
}
