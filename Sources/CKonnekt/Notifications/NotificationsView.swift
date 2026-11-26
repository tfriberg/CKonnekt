import SwiftData
import SwiftUI

/// The alerts the phone is showing.
///
/// The phone sends the alerts in its shade. They are listed here newest
/// first, the way Notification Center stacks them. A refresh asks the phone
/// for the shade again, so alerts removed while the Mac was away go away
/// here too.
struct NotificationsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \PhoneNotification.timestamp, order: .reverse) private var alerts: [PhoneNotification]

    var body: some View {
        Group {
            if alerts.isEmpty {
                ContentUnavailableView {
                    Label("No notifications", systemImage: "bell")
                } description: {
                    Text("Notifications will appear here when received")
                }
            } else {
                List(alerts) { alert in
                    AlertRow(alert: alert)
                        .contextMenu {
                            menu(for: alert)
                        }
                }
            }
        }
        .navigationTitle("Notifications")
        .onAppear {
            // Opening the mirrored notification list acknowledges the alerts
            // that are in it.
            model.markNotificationsRead()
        }
        .toolbar {
            Button {
                model.refreshNotifications()
            } label: {
                Label("Refresh Notifications", systemImage: "arrow.clockwise")
            }
            .disabled(model.selectedDevice?.status != .connected)
            .help("Ask the phone for the notifications it is showing now")
        }
    }

    /// The menu on an alert.
    ///
    /// The phone offers the actions, so they are the actions here. The
    /// alert can also be taken away on the phone.
    @ViewBuilder
    private func menu(for alert: PhoneNotification) -> some View {
        if alert.actionTitles.isEmpty == false {
            ForEach(alert.actionTitles, id: \.self) { title in
                Button(title) { model.trigger(action: title, on: alert) }
            }
            Divider()
        }
        if model.verificationCode(for: alert) != nil {
            Button("Copy Code") { model.copyVerificationCode(from: alert) }
        }
        Button("Clear on Phone") { model.clear(alert) }
    }
}

/// One alert in the list.
private struct AlertRow: View {
    @Environment(AppModel.self) private var model
    let alert: PhoneNotification

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(alert.appName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if alert.deviceId.isEmpty == false {
                    Text(model.deviceName(for: alert.deviceId))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: Space.md)
                Text(RelativeTime.describe(alert.timestamp))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            if alert.title.isEmpty == false {
                Text(alert.title)
                    .font(.headline)
            }
            if alert.text.isEmpty == false {
                Text(alert.text)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            if model.verificationCode(for: alert) != nil {
                HStack {
                    Spacer()
                    Button("Copy Code") { model.copyVerificationCode(from: alert) }
                        .buttonStyle(.link)
                        .help("Copy the likely verification code to this Mac")
                }
            }
        }
        .padding(.vertical, Space.xs)
    }
}
