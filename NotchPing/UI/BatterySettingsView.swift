import SwiftUI

/// Settings pane for the Battery & Charging module with live status and animation previews.
struct BatterySettingsView: View {
    let batteryMonitor: BatteryMonitor
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("Battery Monitor") {
                Toggle("Enable Battery & Charging Signals", isOn: $settings.batteryEnabled)

                HStack(spacing: 10) {
                    Circle()
                        .fill(_statusColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(batteryMonitor.statusSummary)
                            .font(.headline)
                            .monospacedDigit()
                        if let precise = batteryMonitor.preciseChargeSummary, settings.batteryEnabled {
                            Text("Raw pack: \(precise)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Text(_statusSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

            Section("Signal Patterns") {
                _patternInfoRow(
                    color: .green,
                    title: "Charger Connected",
                    detail: "3x slow inward burst (edge → center)"
                )
                _patternInfoRow(
                    color: .green,
                    title: "Every 5% Charging Milestone",
                    detail: "5x slow inward burst · hover badge while on milestone"
                )
                _patternInfoRow(
                    color: .amber,
                    title: "Low Battery (≤20%) / Not Charging (10m)",
                    detail: "Amber full-stroke glow pulse"
                )
                _patternInfoRow(
                    color: .red,
                    title: "Critical Battery (≤10%) / Not Charging (15m)",
                    detail: "Red urgent full-stroke glow pulse"
                )
            }
            .disabled(!settings.batteryEnabled)

            Section("Preview Battery States") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        NotchPreviewStateButton(.batteryPluggedIn, title: "Plug-in (3x In)", settings: settings)
                        NotchPreviewStateButton(.batteryMilestone, title: "Milestone (5x In)", settings: settings)
                        Spacer()
                    }
                    HStack(spacing: 8) {
                        NotchPreviewStateButton(.batteryLow, title: "Low (≤20%)", settings: settings)
                        NotchPreviewStateButton(.batteryCritical, title: "Critical (≤10%)", settings: settings)
                        Spacer()
                    }
                    HStack(spacing: 8) {
                        NotchPreviewStateButton(.batteryNotCharging, title: "No Charge 10m", settings: settings)
                        NotchPreviewStateButton(.batteryNotChargingCritical, title: "No Charge 15m", settings: settings)
                        Spacer()
                    }
                }
            }
            .disabled(!settings.batteryEnabled)
        }
        .formStyle(.grouped)
    }

    private var _statusColor: Color {
        guard settings.batteryEnabled, batteryMonitor.hasBattery else { return .secondary }
        switch batteryMonitor.signalState {
        case .lowBattery(_, let isCritical), .chargingStalled(_, _, let isCritical):
            return isCritical ? NotchSignalColor.red.swiftUIColor : NotchSignalColor.amber.swiftUIColor
        case .chargingStarted, .chargingMilestone:
            return NotchSignalColor.green.swiftUIColor
        case .none:
            if let snapshot = batteryMonitor.snapshot, snapshot.isPluggedIn {
                return NotchSignalColor.green.swiftUIColor.opacity(0.75)
            }
            return .secondary
        }
    }

    private var _statusSubtitle: String {
        guard settings.batteryEnabled else { return "Disabled" }
        guard batteryMonitor.hasBattery, let snapshot = batteryMonitor.snapshot else {
            return "Internal battery not available on this Mac"
        }
        if let milestone = batteryMonitor.activeMilestonePercentage {
            return "Active milestone hover badge: ⚡ \(milestone)%"
        }
        if snapshot.isPluggedIn && !snapshot.isFullyCharged {
            if let mins = batteryMonitor.stalledMinutes, mins > 0 {
                return "No charge increase for \(mins)m (warns at 10m & 15m)"
            }
            return "Watching 5% milestones & raw mAh stall timer (10m / 15m)"
        }
        return "Event-driven IOKit power monitor active"
    }

    private func _patternInfoRow(color: NotchSignalColor, title: String, detail: String) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color.swiftUIColor)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.callout)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}
