import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

@Observable
final class SettingsRouter {
    var selectedPane: SettingsView.SettingsPane = .overview
}

/// Sidebar-driven native macOS Settings window organized into Overview, Modules (Ping, AI Agents),
/// and App preferences (Appearance, Updates), with live per-state notch previews.
struct SettingsView: View {
    let monitor: PingMonitor
    let agentMonitor: AgentMonitor
    let herdrMonitor: HerdrMonitor
    let batteryMonitor: BatteryMonitor
    let hookInstaller: AgentHookInstaller
    let soundPlayer: AlertSoundPlayer
    @Bindable var settings: AppSettings
    @Bindable var updater: UpdateController
    @Bindable var router: SettingsRouter
    let onPreviewAlert: (Bool) -> Void

    @State private var _previewResetTask: Task<Void, Never>?

    enum SettingsPane: String, Hashable, Identifiable {
        case overview
        case ping
        case aiAgents
        case battery
        case appearance
        case updates

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: "Overview"
            case .ping: "Ping"
            case .aiAgents: "AI Agents"
            case .battery: "Battery"
            case .appearance: "Appearance"
            case .updates: "Updates"
            }
        }

        var subtitle: String {
            switch self {
            case .overview: "Live signals & notch priority queue"
            case .ping: "ICMP latency target and interval"
            case .aiAgents: "Hooks, local socket & active sessions"
            case .battery: "Charging milestones, low battery & stall alerts"
            case .appearance: "Hairline thickness, glow, alerts & menu bar"
            case .updates: "Sparkle automatic updates"
            }
        }

        var symbolName: String {
            switch self {
            case .overview: "macbook"
            case .ping: "waveform.path.ecg"
            case .aiAgents: "sparkles"
            case .battery: "battery.100percent.bolt"
            case .appearance: "slider.horizontal.3"
            case .updates: "arrow.triangle.2.circlepath"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            _sidebar
                .frame(width: 192)

            Divider()

            VStack(spacing: 0) {
                _detailHeader
                Divider()
                _detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 620, minHeight: 460)
        .onChange(of: settings.aiAgentsEnabled) { _, isEnabled in
            if isEnabled {
                try? hookInstaller.ensureHelperScriptsInstalled()
                agentMonitor.start()
                if settings.herdrMonitorEnabled {
                    herdrMonitor.start()
                }
            } else {
                herdrMonitor.stop()
                agentMonitor.stop()
                if let active = settings.previewState,
                   [.agentRunning, .agentApproval, .agentDone, .agentError].contains(active) {
                    settings.clearPreview()
                }
            }
        }
        .onChange(of: settings.herdrMonitorEnabled) { _, isEnabled in
            if isEnabled && settings.aiAgentsEnabled {
                herdrMonitor.start()
            } else {
                herdrMonitor.stop()
            }
        }
        .onChange(of: settings.batteryEnabled) { _, isEnabled in
            if isEnabled {
                batteryMonitor.start()
            } else {
                batteryMonitor.stop()
                if let active = settings.previewState,
                   [
                       .batteryPluggedIn,
                       .batteryMilestone,
                       .batteryLow,
                       .batteryCritical,
                       .batteryNotCharging,
                       .batteryNotChargingCritical,
                   ].contains(active) {
                    settings.clearPreview()
                }
            }
        }
        .onChange(of: settings.strokeWidth) { _, _ in
            _triggerAppearancePreview()
        }
        .onChange(of: settings.glowIntensity) { _, _ in
            _triggerAppearancePreview()
        }
        .onDisappear {
            _previewResetTask?.cancel()
            _previewResetTask = nil
            settings.isPreviewingAppearance = false
            settings.clearPreview()
        }
    }

    private var _sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $router.selectedPane) {
                _sidebarRow(.overview)

                Section("Modules") {
                    _sidebarRow(.ping, badgeColor: _pingStatusColor)
                    _sidebarRow(
                        .aiAgents,
                        badgeText: _activeAgentBadgeText,
                        badgeColor: _activeAgentBadgeColor
                    )
                    _sidebarRow(
                        .battery,
                        badgeText: _batteryBadgeText,
                        badgeColor: _batteryBadgeColor
                    )
                }

                Section("App") {
                    _sidebarRow(.appearance)
                    _sidebarRow(.updates)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.automatic)

            Divider()

            HStack(spacing: 8) {
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("Quit NotchPing", systemImage: "power")
                        .font(.callout)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut("q")

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private var _detailHeader: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(router.selectedPane.title)
                    .font(.headline)
                Text(router.selectedPane.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if let activePreview = settings.previewState {
                HStack(spacing: 6) {
                    Circle()
                        .fill(activePreview.color.swiftUIColor)
                        .frame(width: 7, height: 7)
                    Text("Preview: \(activePreview.shortLabel)")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Button {
                        settings.clearPreview()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Stop preview")
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(activePreview.color.swiftUIColor.opacity(0.14), in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(activePreview.color.swiftUIColor.opacity(0.32), lineWidth: 0.75)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private func _sidebarRow(
        _ pane: SettingsPane,
        badgeText: String? = nil,
        badgeColor: Color? = nil
    ) -> some View {
        HStack(spacing: 8) {
            Label(pane.title, systemImage: pane.symbolName)
            Spacer(minLength: 4)
            if let badgeText {
                Text(badgeText)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background((badgeColor ?? .secondary).opacity(0.18), in: Capsule())
                    .foregroundStyle(badgeColor ?? .secondary)
            } else if let badgeColor {
                Circle()
                    .fill(badgeColor)
                    .frame(width: 6, height: 6)
            }
        }
        .tag(pane)
    }

    @ViewBuilder
    private var _detailPane: some View {
        switch router.selectedPane {
        case .overview:
            _OverviewSettingsPane(
                monitor: monitor,
                agentMonitor: agentMonitor,
                batteryMonitor: batteryMonitor,
                settings: settings,
                pingColor: _pingStatusColor,
                onSelectPane: { router.selectedPane = $0 }
            )

        case .ping:
            _PingSettingsPane(
                monitor: monitor,
                settings: settings,
                statusColor: _pingStatusColor
            )

        case .aiAgents:
            AgentSettingsView(
                agentMonitor: agentMonitor,
                herdrMonitor: herdrMonitor,
                hookInstaller: hookInstaller,
                soundPlayer: soundPlayer,
                settings: settings,
                onPreviewAlert: onPreviewAlert
            )

        case .battery:
            BatterySettingsView(
                batteryMonitor: batteryMonitor,
                settings: settings
            )

        case .appearance:
            _AppearanceSettingsPane(
                settings: settings,
                onTriggerPreview: _triggerAppearancePreview
            )

        case .updates:
            _UpdatesSettingsPane(updater: updater)
        }
    }

    private var _pingStatusColor: Color {
        switch monitor.status.category {
        case .good:
            NotchSignalColor.green.swiftUIColor
        case .moderate:
            NotchSignalColor.yellow.swiftUIColor
        case .alert:
            NotchSignalColor.red.swiftUIColor
        case .connecting, .paused:
            .secondary
        }
    }

    private var _activeAgentBadgeText: String? {
        guard settings.aiAgentsEnabled else { return nil }
        let count = agentMonitor.activeSessions.count
        return count > 0 ? "\(count)" : nil
    }

    private var _activeAgentBadgeColor: Color? {
        guard settings.aiAgentsEnabled, let top = agentMonitor.topSession else { return nil }
        switch top.state {
        case .attention: return NotchSignalColor.amber.swiftUIColor
        case .error: return NotchSignalColor.red.swiftUIColor
        case .running: return NotchSignalColor.cyan.swiftUIColor
        case .done: return NotchSignalColor.green.swiftUIColor
        case .clear: return nil
        }
    }

    private var _batteryBadgeText: String? {
        guard settings.batteryEnabled, batteryMonitor.hasBattery, let snapshot = batteryMonitor.snapshot else {
            return nil
        }
        return "\(snapshot.percentage)%"
    }

    private var _batteryBadgeColor: Color? {
        guard settings.batteryEnabled, batteryMonitor.hasBattery else { return nil }
        switch batteryMonitor.signalState {
        case .lowBattery(_, let isCritical), .chargingStalled(_, _, let isCritical):
            return isCritical ? NotchSignalColor.red.swiftUIColor : NotchSignalColor.amber.swiftUIColor
        case .chargingStarted, .chargingMilestone:
            return NotchSignalColor.green.swiftUIColor
        case .none:
            if let snapshot = batteryMonitor.snapshot, snapshot.isPluggedIn {
                return NotchSignalColor.green.swiftUIColor
            }
            return nil
        }
    }

    private func _triggerAppearancePreview() {
        settings.isPreviewingAppearance = true
        _previewResetTask?.cancel()
        _previewResetTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(1500))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            settings.isPreviewingAppearance = false
        }
    }
}

// MARK: - Reusable State Preview Pill Button

/// Compact, color-coded button for triggering or stopping any live notch preview state.
struct NotchPreviewStateButton: View {
    let state: NotchPreviewState
    let title: String
    let settings: AppSettings

    init(_ state: NotchPreviewState, title: String? = nil, settings: AppSettings) {
        self.state = state
        self.title = title ?? state.shortLabel
        self.settings = settings
    }

    private var _isActive: Bool {
        settings.previewState == state
    }

    var body: some View {
        Button {
            settings.togglePreview(state)
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(state.color.swiftUIColor)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.caption.weight(_isActive ? .semibold : .regular))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                _isActive
                    ? state.color.swiftUIColor.opacity(0.20)
                    : Color.primary.opacity(0.06),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        _isActive
                            ? state.color.swiftUIColor.opacity(0.65)
                            : Color.primary.opacity(0.10),
                        lineWidth: _isActive ? 1.0 : 0.5
                    )
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Overview Pane

private struct _OverviewSettingsPane: View {
    let monitor: PingMonitor
    let agentMonitor: AgentMonitor
    let batteryMonitor: BatteryMonitor
    let settings: AppSettings
    let pingColor: Color
    let onSelectPane: (SettingsView.SettingsPane) -> Void

    @State private var _draggingKind: NotchSignalKind?

    var body: some View {
        Form {
            Section("Live Signals") {
                HStack(spacing: 10) {
                    Circle()
                        .fill(pingColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(monitor.menuHeader)
                            .font(.headline)
                            .monospacedDigit()
                        Text(monitor.statistics.menuSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Button(monitor.isPaused ? "Resume" : "Pause") {
                        monitor.togglePause()
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 10) {
                    Circle()
                        .fill(_agentDotColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI Agents")
                            .font(.headline)
                        Text(_agentSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if !agentMonitor.activeSessions.isEmpty {
                        Button("Clear") {
                            agentMonitor.clearAll()
                        }
                        .controlSize(.small)
                    } else {
                        Button("Configure") {
                            onSelectPane(.aiAgents)
                        }
                        .controlSize(.small)
                    }
                }

                HStack(spacing: 10) {
                    Circle()
                        .fill(_batteryDotColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Battery")
                            .font(.headline)
                        Text(settings.batteryEnabled ? batteryMonitor.statusSummary : "Disabled")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Configure") {
                        onSelectPane(.battery)
                    }
                    .controlSize(.small)
                }
            }

            Section {
                ForEach(Array(settings.signalPriorityOrder.enumerated()), id: \.element.id) { index, kind in
                    _priorityRow(rank: index + 1, kind: kind)
                        .opacity(_draggingKind == kind ? 0.45 : 1.0)
                        .onDrag {
                            _draggingKind = kind
                            return NSItemProvider(object: kind.rawValue as NSString)
                        }
                        .onDrop(
                            of: [.text],
                            delegate: _PriorityRowDropDelegate(
                                targetKind: kind,
                                draggingKind: $_draggingKind,
                                settings: settings
                            )
                        )
                }
            } header: {
                HStack(spacing: 8) {
                    Text("Notch Priority Queue")
                    Spacer()
                    Text("Drag to reorder · Toggle Queue")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !settings.isDefaultPriorityQueue {
                        Button("Reset") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                settings.resetPriorityQueueSettings()
                            }
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            } footer: {
                Text("Signals with Queue enabled wait in line if a higher-priority signal is active, then play automatically once it clears.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var _agentDotColor: Color {
        guard settings.aiAgentsEnabled else { return .secondary }
        guard let top = agentMonitor.topSession else {
            return agentMonitor.isListening ? NotchSignalColor.green.swiftUIColor.opacity(0.6) : .secondary
        }
        switch top.state {
        case .running: return NotchSignalColor.cyan.swiftUIColor
        case .attention: return NotchSignalColor.amber.swiftUIColor
        case .done: return NotchSignalColor.green.swiftUIColor
        case .error: return NotchSignalColor.red.swiftUIColor
        case .clear: return .secondary
        }
    }

    private var _agentSubtitle: String {
        guard settings.aiAgentsEnabled else { return "Disabled" }
        let active = agentMonitor.activeSessions
        if let top = active.first {
            let extra = active.count > 1 ? " (+\(active.count - 1) more)" : ""
            return "\(top.menuSummary)\(extra)"
        }
        return agentMonitor.isListening ? "Listening · No active sessions" : "Socket stopped"
    }

    private var _batteryDotColor: Color {
        guard settings.batteryEnabled, batteryMonitor.hasBattery else { return .secondary }
        switch batteryMonitor.signalState {
        case .lowBattery(_, let isCritical), .chargingStalled(_, _, let isCritical):
            return isCritical ? NotchSignalColor.red.swiftUIColor : NotchSignalColor.amber.swiftUIColor
        case .chargingStarted, .chargingMilestone:
            return NotchSignalColor.green.swiftUIColor
        case .none:
            if let snapshot = batteryMonitor.snapshot, snapshot.isPluggedIn {
                return NotchSignalColor.green.swiftUIColor.opacity(0.65)
            }
            return .secondary
        }
    }

    private func _priorityRow(
        rank: Int,
        kind: NotchSignalKind
    ) -> some View {
        let state = kind.previewState
        let isActive = settings.previewState == state
        let isQueued = settings.queuedSignalKinds.contains(kind)
        return HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 12)

            Text("\(rank).")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .leading)

            Circle()
                .fill(state.color.swiftUIColor)
                .frame(width: 7, height: 7)

            Text(kind.title)
                .font(.callout)
                .lineLimit(1)

            Spacer(minLength: 6)

            Text(state.patternLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Button {
                settings.toggleQueueEnabled(for: kind)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: isQueued ? "tray.and.arrow.down.fill" : "tray")
                        .font(.system(size: 9, weight: .semibold))
                    Text("Queue")
                        .font(.caption2.weight(isQueued ? .semibold : .regular))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    isQueued ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(
                            isQueued ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.10),
                            lineWidth: 0.5
                        )
                }
                .foregroundStyle(isQueued ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(
                isQueued
                    ? "Queued if blocked by higher priority (click to disable)"
                    : "Not queued when blocked (click to enable queueing)"
            )

            Button {
                settings.togglePreview(state)
            } label: {
                Image(systemName: (isActive && !state.isOneShot) ? "stop.fill" : "play.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 22, height: 18)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .tint(isActive ? state.color.swiftUIColor : nil)
            .help((isActive && !state.isOneShot) ? "Stop preview" : "Preview \(kind.title)")
        }
        .contentShape(Rectangle())
    }
}

private struct _PriorityRowDropDelegate: DropDelegate {
    let targetKind: NotchSignalKind
    @Binding var draggingKind: NotchSignalKind?
    let settings: AppSettings

    func dropEntered(info: DropInfo) {
        guard let dragged = draggingKind, dragged != targetKind else { return }
        withAnimation(.easeInOut(duration: 0.16)) {
            settings.moveSignalPriority(dragged: dragged, to: targetKind)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingKind = nil
        return true
    }
}

// MARK: - Ping Pane

private struct _PingSettingsPane: View {
    let monitor: PingMonitor
    let settings: AppSettings
    let statusColor: Color

    @State private var _selectedPreset: TargetPreset = .cloudflare
    @State private var _selectedInterval: PingInterval = .oneAndHalfSeconds
    @State private var _customHostText: String = ""
    @State private var _customHostError: String?

    private enum TargetPreset: Hashable {
        case cloudflare
        case google
        case custom
    }

    var body: some View {
        Form {
            Section("Status") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(monitor.menuHeader)
                            .font(.headline)
                            .monospacedDigit()
                        Text(monitor.statistics.menuSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                }
            }

            Section("Monitoring") {
                Picker("Target", selection: $_selectedPreset) {
                    Text("Cloudflare (1.1.1.1)").tag(TargetPreset.cloudflare)
                    Text("Google (8.8.8.8)").tag(TargetPreset.google)
                    Text("Custom").tag(TargetPreset.custom)
                }
                .onChange(of: _selectedPreset) { _, newValue in
                    _handlePresetSelection(newValue)
                }

                if _selectedPreset == .custom {
                    HStack(spacing: 8) {
                        TextField("IP or hostname", text: $_customHostText)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(_applyCustomHost)

                        Button("Apply", action: _applyCustomHost)
                            .disabled(PingTarget.sanitizedHost(from: _customHostText) == nil)
                    }

                    if let error = _customHostError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Picker("Interval", selection: $_selectedInterval) {
                    ForEach(PingInterval.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .onChange(of: _selectedInterval) { _, newValue in
                    monitor.selectInterval(newValue)
                }
            }

            Section("Preview Ping States") {
                HStack(spacing: 8) {
                    NotchPreviewStateButton(.pingGood, title: "Healthy (<50 ms)", settings: settings)
                    NotchPreviewStateButton(.pingModerate, title: "Moderate", settings: settings)
                    NotchPreviewStateButton(.pingAlert, title: "Alert / RTO", settings: settings)
                    Spacer()
                }
            }

            Section("Controls") {
                HStack(spacing: 10) {
                    Button(monitor.isPaused ? "Resume Ping" : "Pause Ping") {
                        monitor.togglePause()
                    }

                    Button("Reset Stats") {
                        monitor.resetStatistics()
                    }

                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: _syncFromMonitor)
        .onChange(of: monitor.target) { _, _ in
            _syncFromMonitor()
        }
        .onChange(of: monitor.interval) { _, newValue in
            if _selectedInterval != newValue {
                _selectedInterval = newValue
            }
        }
    }

    private func _syncFromMonitor() {
        switch monitor.target {
        case .cloudflare:
            _selectedPreset = .cloudflare
        case .google:
            _selectedPreset = .google
        case .custom(let host):
            _selectedPreset = .custom
            _customHostText = host
        }
        if _customHostText.isEmpty, let lastCustom = monitor.lastCustomHost {
            _customHostText = lastCustom
        }
        _selectedInterval = monitor.interval
        _customHostError = nil
    }

    private func _handlePresetSelection(_ preset: TargetPreset) {
        _customHostError = nil
        switch preset {
        case .cloudflare:
            monitor.selectTarget(.cloudflare)
        case .google:
            monitor.selectTarget(.google)
        case .custom:
            if let existing = PingTarget.sanitizedHost(from: _customHostText) {
                monitor.selectTarget(.custom(existing))
            }
        }
    }

    private func _applyCustomHost() {
        guard let sanitized = PingTarget.sanitizedHost(from: _customHostText) else {
            _customHostError = "Enter a valid IP address or hostname."
            return
        }
        _customHostError = nil
        _customHostText = sanitized
        monitor.selectTarget(.custom(sanitized))
    }
}

// MARK: - Appearance Pane

private struct _AppearanceSettingsPane: View {
    @Bindable var settings: AppSettings
    let onTriggerPreview: () -> Void

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Stroke Thickness")
                        Spacer()
                        Text(String(format: "%.2f pt", settings.strokeWidth))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $settings.strokeWidth,
                        in: AppSettings.STROKE_WIDTH_RANGE,
                        step: 0.25
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Glow")
                        Spacer()
                        Text(_glowLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $settings.glowIntensity,
                        in: AppSettings.GLOW_INTENSITY_RANGE,
                        step: 0.1
                    )
                }
            } header: {
                HStack {
                    Text("Notch Hairline")
                    Spacer()
                    if !settings.isDefaultAppearance {
                        Button("Reset") {
                            settings.resetAppearance()
                            onTriggerPreview()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            }

            Section("Preview Colors While Adjusting") {
                HStack(spacing: 8) {
                    NotchPreviewStateButton(.pingGood, title: "Green", settings: settings)
                    NotchPreviewStateButton(.pingModerate, title: "Yellow", settings: settings)
                    NotchPreviewStateButton(.pingAlert, title: "Red", settings: settings)
                    NotchPreviewStateButton(.agentRunning, title: "Cyan", settings: settings)
                    NotchPreviewStateButton(.agentApproval, title: "Amber", settings: settings)
                    Spacer()
                }
            }

            Section("Status Pill") {
                Toggle("Auto-show label below notch on Amber & Red", isOn: $settings.autoShowAlertPill)
                Text("When enabled, Amber and Red alerts automatically reveal their status label below the notch without hovering.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Menu Bar") {
                Toggle("Show Menu Bar Icon", isOn: $settings.showMenuBarIcon)

                if !settings.showMenuBarIcon {
                    Text("Reopen NotchPing from Spotlight or Finder anytime to open Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var _glowLabel: String {
        settings.glowIntensity <= 0.001
            ? "Off"
            : "\(Int((settings.glowIntensity * 100).rounded()))%"
    }
}

// MARK: - Updates Pane

private struct _UpdatesSettingsPane: View {
    @Bindable var updater: UpdateController

    var body: some View {
        Form {
            Section("Software Updates") {
                Toggle("Automatically Check for Updates", isOn: $updater.automaticallyChecksForUpdates)

                HStack {
                    Text(UpdateController.appVersionDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Check for Updates...") {
                        updater.checkForUpdates()
                    }
                    .disabled(!updater.canCheckForUpdates)
                }
            }
        }
        .formStyle(.grouped)
    }
}
