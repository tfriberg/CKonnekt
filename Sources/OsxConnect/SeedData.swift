import Foundation
import OsxConnectKit
import SwiftData

/// Sample data for snapshots: APP_SEED=1 with APP_STORE in /tmp fills an empty
/// store with realistic items (short and long titles, starred and not).
/// Seed only what a person can create in the app, or the snapshots show
/// features no one can use.
@MainActor
enum SeedData {
    /// The device id of the sample phone. It has the shape the protocol wants:
    /// 32 to 38 letters, digits, underscore and dash.
    static let sampleDeviceId = "osxconnectsamplephone000000000001"

    static func insertIfRequested(into model: AppModel) {
        guard ProcessInfo.processInfo.environment["APP_SEED"] == "1" else { return }
        guard Store.isOverridden else {
            print("APP_SEED ignored: APP_STORE must be a file in /tmp")
            return
        }
        let context = model.container.mainContext
        guard ((try? context.fetchCount(FetchDescriptor<Device>())) ?? 0) == 0 else { return }

        insertDevices(into: context)
        insertThreads(into: context)
        insertNotifications(into: context)
        insertNotificationApps(into: context)
        insertClipboard(into: context)
        insertTransfers(into: context)
        try? context.save()

        // The dashboard reads the live state, so the sample phone is put on
        // it directly. The store keeps the durable record.
        model.showSampleDevices([
            LiveDevice(
                id: sampleDeviceId,
                name: "Sample Phone",
                type: "phone",
                host: "192.0.2.42",
                port: 1716,
                status: .connected,
                isPaired: true,
                lastSeen: Date(timeIntervalSinceNow: -45),
                batteryPercent: 82,
                isCharging: false
            )
        ])
    }

    /// The phone, as the store keeps it.
    private static func insertDevices(into context: ModelContext) {
        let phone = Device(deviceId: sampleDeviceId, name: "Sample Phone", type: "phone")
        phone.isReachable = true
        phone.batteryPercent = 82
        phone.isCharging = false
        phone.lastSeen = Date(timeIntervalSinceNow: -45)
        context.insert(phone)
    }

    /// Two conversations with a few messages in them.
    private static func insertThreads(into context: ModelContext) {
        let anna = MessageThread(threadId: "thread-anna", address: "+1 202 555 0100", contactName: "Alex")
        let messages: [(String, String, Bool, Int)] = [
            ("m1", "Are you coming to the party tonight?", false, 180),
            ("m2", "Yes! Leaving in twenty minutes.", true, 176),
            ("m3", "Bring the good bread", false, 174),
        ]
        for (id, body, outgoing, secondsAgo) in messages {
            let message = Message(
                messageId: id,
                body: body,
                date: Date(timeIntervalSinceNow: TimeInterval(-secondsAgo)),
                isOutgoing: outgoing
            )
            message.thread = anna
            context.insert(message)
        }
        anna.unreadCount = 1
        anna.snippet = "Bring the good bread"
        anna.lastMessageDate = Date(timeIntervalSinceNow: -174)
        context.insert(anna)

        let work = MessageThread(threadId: "thread-work", address: "+1 202 555 0101", contactName: "Jordan at work")
        let workMessage = Message(
            messageId: "m4",
            body: "The build is green again.",
            date: Date(timeIntervalSinceNow: -3600),
            isOutgoing: false
        )
        workMessage.thread = work
        context.insert(workMessage)
        work.snippet = "The build is green again."
        work.lastMessageDate = Date(timeIntervalSinceNow: -3600)
        work.unreadCount = 2
        context.insert(work)
    }

    /// A couple of alerts that came in from the phone.
    private static func insertNotifications(into context: ModelContext) {
        let chat = PhoneNotification(
            notificationId: "n1",
            appName: "Signal",
            title: "Alex",
            text: "Bring the good bread"
        )
        chat.timestamp = Date(timeIntervalSinceNow: -120)
        chat.replyId = "reply-1"
        chat.actionTitles = ["Mark as Read", "Reply"]
        context.insert(chat)

        let mail = PhoneNotification(
            notificationId: "n2",
            appName: "Gmail",
            title: "Jordan",
            text: "The build is green again."
        )
        mail.timestamp = Date(timeIntervalSinceNow: -3600)
        context.insert(mail)
    }

    /// The apps that have sent alerts, so the settings screen has something
    /// to show.
    private static func insertNotificationApps(into context: ModelContext) {
        let signal = NotificationApp(appName: "Signal")
        signal.lastSeen = Date(timeIntervalSinceNow: -120)
        context.insert(signal)

        let mail = NotificationApp(appName: "Gmail")
        mail.lastSeen = Date(timeIntervalSinceNow: -3600)
        context.insert(mail)

        let game = NotificationApp(appName: "Steam", isBlocked: true)
        game.lastSeen = Date(timeIntervalSinceNow: -7200)
        context.insert(game)
    }

    /// The last thing that was on a clipboard.
    private static func insertClipboard(into context: ModelContext) {
        let fromPhone = ClipboardEntry(kind: "text", content: "https://example.org/tickets/4821", source: "phone")
        fromPhone.timestamp = Date(timeIntervalSinceNow: -300)
        context.insert(fromPhone)

        let fromMac = ClipboardEntry(kind: "text", content: "See you at seven", source: "mac")
        fromMac.timestamp = Date(timeIntervalSinceNow: -900)
        context.insert(fromMac)
    }

    /// One transfer that is done and one that is running.
    private static func insertTransfers(into context: ModelContext) {
        let sent = Transfer(transferId: "t1", filename: "holiday-photo.jpg", direction: "toPhone")
        sent.bytesSent = 2_411_724
        sent.totalBytes = 2_411_724
        sent.state = "done"
        sent.timestamp = Date(timeIntervalSinceNow: -7200)
        context.insert(sent)

        let received = Transfer(transferId: "t2", filename: "invoice.pdf", direction: "fromPhone")
        received.bytesReceived = 184_320
        received.bytesSent = 524_288
        received.totalBytes = 2_097_152
        received.state = "running"
        received.timestamp = Date(timeIntervalSinceNow: -120)
        context.insert(received)
    }
}
