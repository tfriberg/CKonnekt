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
                    Toggle(isOn: blockedBinding(for: app)) {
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

    /// The switch for one app.
    ///
    /// The change goes straight into the store, so the list of blocked apps
    /// survives a restart of the app.
    private func blockedBinding(for app: NotificationApp) -> Binding<Bool> {
        Binding(
            get: { app.isBlocked },
            set: { model.setBlocked($0, for: app) }
        )
    }
}
