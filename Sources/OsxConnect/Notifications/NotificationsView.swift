import SwiftData
import SwiftUI

/// The alerts the phone has shown.
///
/// The phone sends the alerts it shows in its shade. They are listed here
/// newest first, the way Notification Center stacks them.
struct NotificationsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \PhoneNotification.timestamp, order: .reverse) private var alerts: [PhoneNotification]

    var body: some View {
        if alerts.isEmpty {
            ContentUnavailableView {
                Label("No notifications", systemImage: "bell")
            } description: {
                Text("Notifications will appear here when received")
            }
            .navigationTitle("Notifications")
        } else {
            List(alerts) { alert in
                AlertRow(alert: alert)
                    .contextMenu {
                        menu(for: alert)
                    }
            }
            .navigationTitle("Notifications")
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
        Button("Clear on Phone") { model.clear(alert) }
    }
}

/// One alert in the list.
private struct AlertRow: View {
    let alert: PhoneNotification

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(alert.appName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        }
        .padding(.vertical, Space.xs)
    }
}
