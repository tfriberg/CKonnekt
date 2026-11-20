import OsxConnectKit
import SwiftUI

/// The first page: whether the phone is connected, how much battery it has,
/// and when it was last seen.
struct DashboardView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                if let device = model.primaryDevice {
                    PhoneSection(device: device)
                } else {
                    NoPhoneView()
                }
            }
            .padding(Space.margin)
            .frame(maxWidth: 560, alignment: .leading)
            .gridArea("page")
        }
        .navigationTitle("Dashboard")
    }
}

/// The phone, with its card.
private struct PhoneSection: View {
    let device: LiveDevice

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Phone")
                .font(.headline)
                .gridProbe("section", area: "page")
            DeviceCard(device: device)
        }
    }
}

/// The card that shows the phone: who it is, whether it is connected, how
/// much battery it has, and when it was last seen.
struct DeviceCard: View {
    @Environment(AppModel.self) private var model
    let device: LiveDevice

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(alignment: .top, spacing: Space.md) {
                DeviceGlyph(type: device.type)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(device.name)
                        .font(.headline)
                        .gridProbe("name", area: "card")
                    ConnectionStateLabel(status: device.status)
                        .gridProbe("state", area: "card")
                }
                Spacer(minLength: Space.md)
                BatteryPill(device: device)
                    .gridProbe("battery", area: "card", edge: "=trail>")
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                LastSeenLabel(date: device.lastSeen)
                    .gridProbe("last-seen", area: "card", edge: "foot")
                Spacer(minLength: Space.md)
                RingButton(device: device)
                    .gridProbe("ring", area: "card", edge: "=trail>")
            }
        }
        .padding(Space.lg)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        .gridArea("card", inset: Space.lg)
    }
}

/// The Ring action, with a short confirmation while the phone rings.
private struct RingButton: View {
    @Environment(AppModel.self) private var model
    let device: LiveDevice
    @State private var justRang = false

    var body: some View {
        Button {
            guard model.ring(deviceId: device.id) else { return }
            justRang = true
            Task {
                try? await Task.sleep(for: .seconds(3))
                justRang = false
            }
        } label: {
            Label(justRang ? "Ringing…" : "Ring", systemImage: "bell")
        }
        .disabled(device.status != .connected || justRang)
        .help("Make the phone ring, so you can find it")
        .accessibilityLabel(justRang ? "The phone is ringing" : "Ring the phone")
    }
}

/// The square with the kind of device in it.
private struct DeviceGlyph: View {
    let type: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Palette.accent)
            .frame(width: 32, height: 32)
            .background(Palette.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
    }

    private var symbol: String {
        switch type {
        case "tablet": "ipad"
        case "tv": "tv"
        case "laptop": "laptopcomputer"
        case "desktop": "desktopcomputer"
        default: "iphone.gen3"
        }
    }
}

/// The state of the link to the phone.
///
/// The state is a word, so it reads the same for everyone and never depends
/// on seeing a color.
private struct ConnectionStateLabel: View {
    let status: LiveDevice.Status

    var body: some View {
        HStack(spacing: Space.xs) {
            if isWorking {
                ProgressView()
                    .controlSize(.small)
            }
            Text(label)
                .foregroundStyle(.secondary)
        }
    }

    /// True while the link is being made.
    private var isWorking: Bool {
        status == .connecting || status == .discovered
    }

    private var label: String {
        switch status {
        case .connected: "Connected"
        case .connecting: "Connecting..."
        case .discovered: "Connecting..."
        case .offline: "Offline"
        }
    }
}

/// The battery, as a pill with a glyph and a number.
private struct BatteryPill: View {
    let device: LiveDevice

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
            Text(text)
                .monospacedDigit()
        }
        .font(.caption)
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .background(.quaternary, in: Capsule())
        .help("Battery level of your phone")
    }

    /// The glyph. A charging phone gets the bolt, the rest get the level.
    private var symbol: String {
        if device.isCharging == true { return "bolt.fill" }
        guard let percent = device.batteryPercent else { return "questionmark.circle" }
        return switch percent {
        case ..<25: "battery.0"
        case 25..<50: "battery.25"
        case 50..<75: "battery.50"
        case 75..<100: "battery.75"
        default: "battery.100"
        }
    }

    private var text: String {
        guard let percent = device.batteryPercent else { return "Battery unknown" }
        if device.isCharging == true { return "Charging \(percent)%" }
        return "\(percent)%"
    }
}

/// When the phone was last seen.
private struct LastSeenLabel: View {
    let date: Date?

    var body: some View {
        Text("Last seen \(RelativeTime.describe(date))")
            .font(.caption)
            .foregroundStyle(.tertiary)
    }
}

/// The state before a phone has been found.
private struct NoPhoneView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("No phone connected", systemImage: "iphone.slash")
        } description: {
            Text("Look for your phone on this network to get started.")
        } actions: {
            Button("Find Phone") { model.showFindPhone() }
                .buttonStyle(.borderedProminent)
        }
    }
}
