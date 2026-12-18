import CKonnektKit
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
            .help("Ask the device for the notifications it is showing now")
        }
    }

    /// The menu on an alert.
    ///
    /// The phone offers the actions, so they are the actions here. The
    /// alert can also be taken away on the phone.
    @ViewBuilder
    private func menu(for alert: PhoneNotification) -> some View {
        if alert.actionTitles.isEmpty == false {
            ForEach(Array(alert.actionTitles.enumerated()), id: \.offset) { index, title in
                Button(shownActionTitle(index, title, for: alert)) { model.trigger(action: title, on: alert) }
            }
            Divider()
        }
        if model.verificationCode(for: alert) != nil {
            Button("Copy Code") { model.copyVerificationCode(from: alert) }
        }
        if model.hidesSensitiveContent && masked(alert).holdsSecret {
            Button(alert.isRevealed ? "Hide Content" : "Show Content") {
                model.setRevealed(alert.isRevealed == false, for: alert)
            }
            Divider()
        }
        Button("Clear on Device") { model.clear(alert) }
    }

    /// The alert with its secrets hidden.
    private func masked(_ alert: PhoneNotification) -> SensitiveContent.Masked {
        SensitiveContent.mask(
            title: alert.title,
            text: alert.text,
            actionTitles: alert.actionTitles,
            appName: alert.appName,
            conversation: alert.conversation
        )
    }

    /// The name of an action, with the secret in it hidden.
    ///
    /// The phone still gets its own title back, so the action it offered is
    /// the action that happens.
    private func shownActionTitle(
        _ index: Int,
        _ title: String,
        for alert: PhoneNotification
    ) -> String {
        guard model.hidesSensitiveContent, alert.isRevealed == false else { return title }
        let hidden = masked(alert)
        guard index < hidden.actionTitles.count else { return title }
        return hidden.actionTitles[index]
    }
}

/// One alert in the list.
private struct AlertRow: View {
    @Environment(AppModel.self) private var model
    let alert: PhoneNotification

    var body: some View {
        // The mask is worked out once, so a long list does not run the same
        // rules over every row again and again.
        let masked = SensitiveContent.mask(
            title: alert.title,
            text: alert.text,
            actionTitles: alert.actionTitles,
            appName: alert.appName,
            conversation: alert.conversation
        )
        let hidesSecret = model.hidesSensitiveContent
            && alert.isRevealed == false
            && masked.holdsSecret
        let title = hidesSecret ? masked.title : alert.title
        let text = AlertBody.text(
            title: alert.title,
            body: alert.text,
            conversation: alert.conversation,
            masked: hidesSecret ? masked : nil
        )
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
            if title.isEmpty == false {
                Text(title)
                    .font(.headline)
            }
            if text.isEmpty == false {
                Text(text)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            HStack {
                if hidesSecret {
                    Button("Show Content") { model.setRevealed(true, for: alert) }
                        .buttonStyle(.link)
                        .help("Show the hidden part of this alert in full")
                }
                if model.verificationCode(for: alert) != nil {
                    Button("Copy Code") { model.copyVerificationCode(from: alert) }
                        .buttonStyle(.link)
                        .help("Copy the likely verification code to this Mac")
                }
                Spacer()
            }
        }
        .padding(.vertical, Space.xs)
    }
}
