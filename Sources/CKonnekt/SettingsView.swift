import AppKit
import Combine
import Foundation
import CKonnektKit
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
    @State private var remoteControlsAllowed = false
    @State private var announcedName = ""

    var body: some View {
        @Bindable var model = model
        return Form {
            Section("This Mac") {
                LabeledContent("Name", value: Host.current().localizedName ?? "Mac")
                LabeledContent("Protocol version", value: "\(NetworkPacket.protocolVersion)")
                if let device = model.primaryDevice {
                    LabeledContent("Selected device", value: model.deviceDisplayName(for: device.id))
                    LabeledContent("Device status", value: status(device))
                }
            }
            Section {
                TextField("Name on the phone", text: $announcedName)
                    .onSubmit { model.announcedDeviceName = announcedName }
                LabeledContent("Name on the phone now", value: model.announcedDeviceName)
            } header: {
                Text("Announced Name")
            } footer: {
                Text("The name is sent to every device on the network in the clear. The KDE Connect apps let you rename the device; this does the same, and keeps the name of this Mac as the starting point. Press Return to apply.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Share new copied text automatically", isOn: $model.sharesClipboardAutomatically)
                    .disabled(model.selectedDevice == nil)
                if let device = model.selectedDevice {
                    LabeledContent("Clipboard target", value: model.deviceDisplayName(for: device.id))
                }
            } header: {
                Text("Clipboard")
            } footer: {
                Text("Automatic sharing is off by default. When on, it sends newly copied text while the selected device is connected, without requiring background clipboard access on Android. Copies made while the device is offline are not queued.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent(
                    "Phone remote controls",
                    value: remoteControlsAllowed ? "Allowed" : "Needs permission"
                )
                Button("Allow Remote Controls") {
                    model.requestRemoteControlsAccess()
                    refreshRemoteInputPermission()
                }
                .disabled(remoteControlsAllowed)
                Toggle("Allow phones to type", isOn: $model.sendsRemoteKeystrokes)
                ForEach(model.remoteInputChoices(), id: \.device.id) { choice in
                    Toggle(
                        "Remote input from \(model.deviceDisplayName(for: choice.device.id))",
                        isOn: Binding(
                            get: { choice.allowed },
                            set: { model.setRemoteInput($0, for: choice.device.id) }
                        )
                    )
                }
            } header: {
                Text("Remote Control")
            } footer: {
                Text("The phone's pointer, keyboard, presenter buttons, and media keys need Accessibility permission. The presentation pointer itself does not. Remote input is on for every paired phone until you turn it off, the same as the KDE Connect apps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Open CKonnekt at login", isOn: Binding(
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
        }
        .onAppear {
            opensAtLogin = LoginItem.isEnabled
            announcedName = model.announcedDeviceName
            refreshRemoteInputPermission()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshRemoteInputPermission()
        }
    }

    private func refreshRemoteInputPermission() {
        remoteControlsAllowed = model.remoteControlsAccessibilityAllowed
        model.refreshRemoteControlsPermission()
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
