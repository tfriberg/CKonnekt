import Foundation
import OsxConnectKit
import SwiftUI

/// The Settings window (Command-Comma). One tab per topic, at most about
/// six. Each tab is a grouped Form that sizes to its content, so the
/// window grows to fit and shows no scroll bar it does not need.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            case .notifications: NotificationSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance, notifications

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .notifications: "Notifications"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .notifications: "bell"
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var opensAtLogin = LoginItem.isEnabled

    var body: some View {
        Section("This Mac") {
            LabeledContent("Name", value: Host.current().localizedName ?? "Mac")
            LabeledContent("Protocol version", value: "\(NetworkPacket.protocolVersion)")
            if let device = model.primaryDevice {
                LabeledContent("Phone", value: device.name)
                LabeledContent("Phone status", value: status(device))
            }
        }
        Section {
            Toggle("Open OsxConnect at login", isOn: Binding(
                get: { opensAtLogin },
                set: { wanted in opensAtLogin = LoginItem.setEnabled(wanted) }
            ))
        } header: {
            Text("Startup")
        } footer: {
            Text(LoginItem.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear { opensAtLogin = LoginItem.isEnabled }
    }

    /// The state of the link to the phone, in the words the dashboard uses.
    private func status(_ device: LiveDevice) -> String {
        switch device.status {
        case .connected: "Connected"
        case .connecting: "Connecting..."
        case .discovered: "Connecting..."
        case .offline: "Offline"
        }
    }
}
