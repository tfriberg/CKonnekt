import AppKit
import Combine
import Foundation
import SwiftUI

import CKonnektKit

/// The Settings window (Command-Comma). One tab per topic, at most about
/// six. Each tab is a set of cards that sizes to its content, so the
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
        ScrollView {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            case .notifications: NotificationSettings()
            case .build: BuildSettings()
            }
        }
        .fitsContent()
        .frame(width: 560)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance, notifications, build

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .notifications: "Notifications"
        case .build: "Build"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .notifications: "bell"
        case .build: "wrench.and.screwdriver"
        }
    }
}

/// Settings > Build: which build is running.
///
/// The version is always here. The commit, the configuration and the time
/// the build was made are for the person building CKonnekt, so that it is
/// clear which binary is running and whether its inputs were clean, rather
/// than merely being present in the source. A release build shows the
/// version only.
struct BuildSettings: View {
    private let build = BuildInfo.current

    var body: some View {
        SettingsPage {
            SettingsSection("This Mac", footer: "The version of CKonnekt that is running now.") {
                SettingsRow("Version") {
                    Text(build.version)
                        .textSelection(.enabled)
                }
                SettingsRow("Signature") {
                    Text(build.signingDescription)
                        .textSelection(.enabled)
                }
            }
            if build.showsBuildDetails {
                SettingsSection(
                    "Build",
                    footer: "This is a development build. The branch, the commit, the build number and the build time are only shown while CKonnekt is being worked on."
                ) {
                    SettingsRow("Source") {
                        Text(build.sourceDescription)
                            .textSelection(.enabled)
                    }
                    SettingsRow("Build number") {
                        Text(build.number)
                            .textSelection(.enabled)
                    }
                    SettingsRow("Configuration") {
                        Text(build.configuration.capitalized)
                    }
                    SettingsRow("Built") {
                        Text(build.builtAtDescription)
                    }
                }
            }
        }
    }
}

/// Settings > General: the name of this Mac, the clipboard, the phone's
/// remote controls, and the login item.
///
/// The panel stays short on purpose. Every row is something the person can
/// change, the sentences under the cards say what a change means, and
/// nothing is read from the system while the panel draws.
struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var opensAtLogin = false
    @State private var loginItem = LoginItem.State.notRegistered
    @State private var remoteControlsAllowed = false
    @State private var announcedName = ""
    @FocusState private var nameIsFocused: Bool
    @State private var hostName = "Mac"

    var body: some View {
        @Bindable var model = model
        return SettingsPage {
            SettingsSection("This Mac", footer: nameFooter) {
                SettingsRow("Mac name") {
                    Text(hostName)
                }
                SettingsRow("Name on the phone") {
                    TextField("Name on the phone", text: $announcedName)
                        .frame(maxWidth: .infinity)
                        .focused($nameIsFocused)
                        .onSubmit { applyAnnouncedName() }
                        .onChange(of: nameIsFocused) { _, focused in
                            // A name that is written and then left alone is a
                            // name the person meant. The field keeps what was
                            // typed, so the name never falls back to the old
                            // one behind the person's back.
                            if focused == false { applyAnnouncedName() }
                        }
                }
            }
            SettingsSection(
                "Clipboard",
                footer: "Off by default. Copies made when the phone is offline are not queued."
            ) {
                SettingsRow("Share copied text") {
                    SettingsSwitch(name: "Share copied text", isOn: $model.sharesClipboardAutomatically)
                        .disabled(model.selectedDevice == nil)
                }
                if let device = model.selectedDevice {
                    SettingsRow("Sent to") {
                        Text(model.deviceDisplayName(for: device.id))
                    }
                }
            }
            SettingsSection(
                "Remote Control",
                footer: "The pointer, keyboard and media keys need Accessibility permission. Remote input is on for every paired phone until you turn it off."
            ) {
                SettingsRow("Accessibility") {
                    Text(remoteControlsAllowed ? "Allowed" : "Needs permission")
                }
                if remoteControlsAllowed == false {
                    SettingsRow("Remote controls") {
                        Button("Allow Remote Controls") {
                            model.requestRemoteControlsAccess()
                            refreshRemoteInputPermission()
                        }
                    }
                }
                SettingsRow("Allow phones to type") {
                    SettingsSwitch(name: "Allow phones to type", isOn: $model.sendsRemoteKeystrokes)
                }
                ForEach(model.remoteInputChoices(), id: \.device.id) { choice in
                    let name = "Input from \(model.deviceDisplayName(for: choice.device.id))"
                    SettingsRow(name) {
                        SettingsSwitch(name: name, isOn: Binding(
                            get: { choice.allowed },
                            set: { model.setRemoteInput($0, for: choice.device.id) }
                        ))
                    }
                }
            }
            SettingsSection(
                "Startup",
                footer: loginItem.needsAttention ? loginItem.statusText : nil
            ) {
                SettingsRow("Open CKonnekt at login") {
                    SettingsSwitch(name: "Open CKonnekt at login", isOn: Binding(
                        get: { opensAtLogin },
                        set: { wanted in
                            loginItem = LoginItem.setEnabled(wanted)
                            opensAtLogin = loginItem == .enabled
                        }
                    ))
                }
            }
        }
        .onAppear {
            refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshRemoteInputPermission()
        }
    }

    /// What the name section says.
    ///
    /// While the name in the field is not the name the phone has, the text
    /// says so, instead of showing the name in a row of its own.
    private var nameFooter: String {
        let applied = model.announcedDeviceName
        if AnnouncedName.sanitize(announcedName) == applied || announcedName.isEmpty {
            return "Sent to every device on the network."
        }
        return "Not applied yet. Press Return to use “\(announcedName)”."
    }

    /// Reads everything the panel shows that is not the model's own state.
    ///
    /// The login item and the name of this Mac are asked of the system, and
    /// asking costs a call. They are read here, when the panel opens, and
    /// not while it draws.
    private func refresh() {
        hostName = Host.current().localizedName ?? "Mac"
        loginItem = LoginItem.state
        opensAtLogin = loginItem == .enabled
        announcedName = model.announcedDeviceName
        refreshRemoteInputPermission()
    }

    /// Puts the name in the field on the phone.
    ///
    /// The name is cleaned up the way the phone cleans it up, so a character
    /// the phone would not take cannot be announced. The field keeps what was
    /// typed, so the person sees their own spelling, with its case.
    private func applyAnnouncedName() {
        let announced = AnnouncedName.sanitize(announcedName)
        guard announced.isEmpty == false else { return }
        // The name is only put on the phone when it is a different one, so
        // leaving the field alone does not announce the same name again.
        guard announced != model.announcedDeviceName else { return }
        model.announcedDeviceName = announced
    }

    private func refreshRemoteInputPermission() {
        remoteControlsAllowed = model.remoteControlsAccessibilityAllowed
        model.refreshRemoteControlsPermission()
    }
}
