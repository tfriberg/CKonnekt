import AppKit
import Combine
import CKonnektKit
import SwiftData
import SwiftUI

/// Settings > Notifications: the apps that have sent alerts, and a switch
/// for each one.
///
/// A switch that is off stops the app. Its alerts do not reach the Mac,
/// and the phone keeps its own shade as it was.
struct NotificationSettings: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \NotificationApp.lastSeen, order: .reverse) private var apps: [NotificationApp]

    var body: some View {
        Group {
            Section {
                LabeledContent("Notification Center", value: model.notificationPermission.title)
                permissionHelp
            } header: {
                Text("Mac Delivery")
            }
            Section {
                Picker("Duration", selection: suppressionBinding) {
                    Text("Off").tag(NotificationSuppression.Duration?.none)
                    Text("30 Minutes").tag(NotificationSuppression.Duration?.some(.thirtyMinutes))
                    Text("One Hour").tag(NotificationSuppression.Duration?.some(.oneHour))
                    Text("Two Hours").tag(NotificationSuppression.Duration?.some(.twoHours))
                    Text("Until Turned Off").tag(NotificationSuppression.Duration?.some(.indefinite))
                }
                Label(suppressionStatus, systemImage: suppressionSymbol)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Quiet Mode")
            } footer: {
                Text("Alerts are still saved in CKonnekt while quiet mode is on, but they do not appear in Notification Center.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Copy likely verification codes automatically", isOn: automaticCopyBinding)
            } header: {
                Text("Verification Codes")
            } footer: {
                Text("Off by default. When on, a likely code in an alert is copied to this Mac as soon as the alert arrives.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Hide codes and passwords in notifications", isOn: hideSensitiveContentBinding)
            } header: {
                Text("Sensitive Content")
            } footer: {
                Text("On by default. A one-time code or a password in an alert is shown as dots, in Notification Center and in this app. The code can still be copied, and one alert at a time can be shown in full.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if apps.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No apps yet", systemImage: "bell.slash")
                    } description: {
                        Text("Apps that send notifications to this Mac will show up here")
                    }
                }
            } else {
                Section("Apps") {
                    ForEach(apps) { app in
                        Toggle(isOn: allowedBinding(for: app)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.appName)
                                HStack(spacing: Space.xs) {
                                    Text(app.isBlocked ? "Blocked" : "Allowed")
                                    if app.deviceId.isEmpty == false {
                                        Text("· \(model.deviceName(for: app.deviceId))")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .task {
            await model.refreshNotificationPermission()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.refreshNotificationPermission() }
        }
    }

    /// The quiet period chosen in Settings.
    private var suppressionBinding: Binding<NotificationSuppression.Duration?> {
        Binding(
            get: { model.notificationSuppressionChoice },
            set: { model.setNotificationSuppression($0) }
        )
    }

    /// Whether likely verification codes are copied without being asked for.
    private var automaticCopyBinding: Binding<Bool> {
        Binding(
            get: { model.copiesVerificationCodesAutomatically },
            set: { model.copiesVerificationCodesAutomatically = $0 }
        )
    }

    /// Whether the secrets in a phone's alerts are hidden.
    private var hideSensitiveContentBinding: Binding<Bool> {
        Binding(
            get: { model.hidesSensitiveContent },
            set: { model.hidesSensitiveContent = $0 }
        )
    }

    /// What the quiet-mode control says right now.
    private var suppressionStatus: String {
        guard let suppression = model.notificationSuppression,
              suppression.isActive()
        else { return "Off" }
        if suppression.duration == .indefinite {
            return "On until turned off"
        }
        guard let endsAt = suppression.endsAt else { return "On" }
        return "On until \(endsAt.formatted(date: .omitted, time: .shortened))"
    }

    /// The symbol that goes with the quiet-mode state.
    private var suppressionSymbol: String {
        model.notificationSuppressionChoice == nil ? "bell" : "moon.zzz.fill"
    }

    /// What to say about the app's Notification Center permission.
    @ViewBuilder
    private var permissionHelp: some View {
        switch model.notificationPermission {
        case .unknown:
            EmptyView()
        case .notDetermined:
            Button("Allow Notifications") {
                Task { await model.requestNotificationPermission() }
            }
        case .denied:
            if model.usesAdHocCodeSignature {
                Label(
                    "This build is signed ad hoc. macOS does not deliver CKonnekt's alerts to Notification Center until the app is signed with an Apple Development or Developer ID certificate.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.orange)
            } else {
                Label(
                    "Alerts stay in this app, but macOS will not show them in Notification Center.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.orange)
                Button("Open Notification Settings") {
                    model.openNotificationSettings()
                }
            }
        case .allowed:
            Label("Alerts can appear in Notification Center.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
        case .provisional:
            Label("Alerts can appear in Notification Center, without sound.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
        }
    }

    /// The switch for one app.
    ///
    /// The switch says whether the app is allowed. Turning it off blocks the
    /// app, and turning it on lets its alerts through again. The change goes
    /// straight into the store, so it survives a restart of the app.
    private func allowedBinding(for app: NotificationApp) -> Binding<Bool> {
        Binding(
            get: { model.allowsNotifications(for: app) },
            set: { model.setAllowed($0, for: app) }
        )
    }
}
