import AppKit
import Combine
import OsxConnectKit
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
                                Text(app.isBlocked ? "Blocked" : "Allowed")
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
                    "This build is ad-hoc signed. macOS blocks Notification Center until OsxConnect is signed with an Apple Development identity.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.orange)
            } else {
                Label(
                    "Phone alerts stay in this app, but macOS will not show them in Notification Center.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.orange)
                Button("Open Notification Settings") {
                    model.openNotificationSettings()
                }
            }
        case .allowed:
            Label("Phone alerts can appear in Notification Center.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
        case .provisional:
            Label("Phone alerts can appear in Notification Center, without sound.", systemImage: "checkmark.circle.fill")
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
