import AppKit
import Foundation
import CKonnektKit
import SwiftData

/// Sample data for snapshots: APP_SEED=1 with APP_STORE in /tmp fills an empty
/// store with realistic items (short and long titles, starred and not).
/// Seed only what a person can create in the app, or the snapshots show
/// features no one can use.
@MainActor
enum SeedData {
    /// The device id of the sample phone. It has the shape the protocol wants:
    /// 32 to 38 letters, digits, underscore and dash.
    static let sampleDeviceId = "ckonnektsamplephone000000000001"
    /// The device id of the sample computer.
    static let sampleComputerId = "ckonnektsamplecomputer0000000001"

    /// What the sample phone says it accepts.
    ///
    /// The sample phone is an ordinary phone without the Telephony plugin,
    /// so the features sheet has one row that is not advertised and the rest
    /// that are.
    static let samplePhoneAccepts: Set<String> = [
        NetworkPacket.PacketType.identity.rawValue,
        NetworkPacket.PacketType.pair.rawValue,
        NetworkPacket.PacketType.battery.rawValue,
        NetworkPacket.PacketType.clipboard.rawValue,
        NetworkPacket.PacketType.shareRequest.rawValue,
        NetworkPacket.PacketType.shareRequestUpdate.rawValue,
        NetworkPacket.PacketType.smsRequest.rawValue,
        NetworkPacket.PacketType.smsRequestConversations.rawValue,
        NetworkPacket.PacketType.smsRequestConversation.rawValue,
        NetworkPacket.PacketType.smsRequestAttachment.rawValue,
        NetworkPacket.PacketType.contactsRequestAllUIDsTimestamps.rawValue,
        NetworkPacket.PacketType.contactsRequestVCardsByUID.rawValue,
        NetworkPacket.PacketType.sftpRequest.rawValue,
        NetworkPacket.PacketType.findMyPhone.rawValue,
        NetworkPacket.PacketType.mousepadKeyboardState.rawValue,
        NetworkPacket.PacketType.mpris.rawValue,
        NetworkPacket.PacketType.ping.rawValue,
    ]
    /// What the sample phone says it sends.
    static let samplePhoneSends: Set<String> = [
        NetworkPacket.PacketType.identity.rawValue,
        NetworkPacket.PacketType.pair.rawValue,
        NetworkPacket.PacketType.battery.rawValue,
        NetworkPacket.PacketType.clipboard.rawValue,
        NetworkPacket.PacketType.notification.rawValue,
        NetworkPacket.PacketType.smsMessages.rawValue,
        NetworkPacket.PacketType.smsAttachmentFile.rawValue,
        NetworkPacket.PacketType.contactsResponseUIDsTimestamps.rawValue,
        NetworkPacket.PacketType.contactsResponseVCards.rawValue,
        NetworkPacket.PacketType.shareRequest.rawValue,
        NetworkPacket.PacketType.shareRequestUpdate.rawValue,
        NetworkPacket.PacketType.mousepadRequest.rawValue,
        NetworkPacket.PacketType.presenter.rawValue,
        NetworkPacket.PacketType.mprisRequest.rawValue,
        NetworkPacket.PacketType.ping.rawValue,
    ]
    /// What the sample computer says it accepts.
    static let sampleDesktopAccepts: Set<String> = [
        NetworkPacket.PacketType.identity.rawValue,
        NetworkPacket.PacketType.pair.rawValue,
        NetworkPacket.PacketType.battery.rawValue,
        NetworkPacket.PacketType.clipboard.rawValue,
        NetworkPacket.PacketType.shareRequest.rawValue,
        NetworkPacket.PacketType.mousepadKeyboardState.rawValue,
        NetworkPacket.PacketType.mpris.rawValue,
        NetworkPacket.PacketType.ping.rawValue,
    ]
    /// What the sample computer says it sends.
    static let sampleDesktopSends: Set<String> = [
        NetworkPacket.PacketType.identity.rawValue,
        NetworkPacket.PacketType.pair.rawValue,
        NetworkPacket.PacketType.battery.rawValue,
        NetworkPacket.PacketType.clipboard.rawValue,
        NetworkPacket.PacketType.ping.rawValue,
    ]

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
        insertContacts(into: context)
        insertCalls(into: context)
        try? context.save()
        // The search for a recipient looks at the contacts in memory.
        model.reloadContacts()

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
                isCharging: false,
                incomingCapabilities: samplePhoneAccepts,
                outgoingCapabilities: samplePhoneSends,
                hasAdvertisedCapabilities: true
            ),
            LiveDevice(
                id: sampleComputerId,
                name: "Sample Desktop",
                type: "desktop",
                host: "192.0.2.77",
                port: 1716,
                status: .offline,
                isPaired: true,
                lastSeen: Date(timeIntervalSinceNow: -5_400),
                incomingCapabilities: sampleDesktopAccepts,
                outgoingCapabilities: sampleDesktopSends,
                hasAdvertisedCapabilities: true
            )
        ])
        // The sample phone is the one that is connected, so it is the one
        // the app sends new work to.
        model.selectDevice(sampleDeviceId)

        // The Clipboard page shows what is on the Mac clipboard, so the
        // sample data puts something there.
        model.showSampleClipboard(ClipboardNow(text: "https://example.org/tickets/4821", image: nil))

        // The file browser reads the phone, so its sample folders are put
        // in directly.
        showSamplePhoneFiles(into: model)
    }

    /// Puts the sample folders in the phone's file browser.
    ///
    /// The browser is in a folder below the top one, the way it is after
    /// the user has opened a folder on the phone. The snapshot puts the
    /// sample back before it takes the picture, because opening the page
    /// asks the phone for its files and there is no phone to answer.
    static func showSamplePhoneFiles(into model: AppModel) {
        model.showSamplePhoneFiles(
            places: [
                PhoneFilePlace(name: "Phone", path: "/storage/emulated/0"),
                PhoneFilePlace(name: "DCIM", path: "/storage/emulated/0/DCIM"),
                PhoneFilePlace(name: "Download", path: "/storage/emulated/0/Download"),
                PhoneFilePlace(name: "Documents", path: "/storage/emulated/0/Documents"),
            ],
            path: "/storage/emulated/0/DCIM/Camera",
            entries: [
                SftpEntry(
                    name: "2026-07-04-IMG_4821.jpg",
                    path: "/storage/emulated/0/DCIM/Camera/2026-07-04-IMG_4821.jpg",
                    isDirectory: false,
                    size: 2_411_724,
                    modified: Date(timeIntervalSinceNow: -7_200)
                ),
                SftpEntry(
                    name: "2026-07-04-IMG_4822.jpg",
                    path: "/storage/emulated/0/DCIM/Camera/2026-07-04-IMG_4822.jpg",
                    isDirectory: false,
                    size: 3_182_030,
                    modified: Date(timeIntervalSinceNow: -7_100)
                ),
                SftpEntry(
                    name: "Beach in July.jpg",
                    path: "/storage/emulated/0/DCIM/Camera/Beach in July.jpg",
                    isDirectory: false,
                    size: 1_048_576,
                    modified: Date(timeIntervalSinceNow: -86_400)
                ),
                SftpEntry(
                    name: "Screenshots",
                    path: "/storage/emulated/0/DCIM/Camera/Screenshots",
                    isDirectory: true,
                    size: 0,
                    modified: Date(timeIntervalSinceNow: -172_800)
                ),
            ]
        )
    }

    /// The phone, as the store keeps it.
    private static func insertDevices(into context: ModelContext) {
        let phone = Device(deviceId: sampleDeviceId, name: "Sample Phone", type: "phone")
        phone.isReachable = true
        phone.batteryPercent = 82
        phone.isCharging = false
        phone.lastSeen = Date(timeIntervalSinceNow: -45)
        context.insert(phone)

        // A computer that is paired as well, so the dashboard shows what a
        // device that is not a phone looks like. It is offline, so the card
        // shows the Reconnect action the Mac offers for a device it cannot
        // reach.
        let computer = Device(deviceId: sampleComputerId, name: "Sample Desktop", type: "desktop")
        computer.isReachable = false
        computer.lastSeen = Date(timeIntervalSinceNow: -5_400)
        context.insert(computer)
    }

    /// Two conversations with a few messages in them.
    private static func insertThreads(into context: ModelContext) {
        let alex = MessageThread(
            threadId: "thread-alex",
            address: "+1 202 555 0100",
            contactName: "Alex",
            deviceId: sampleDeviceId
        )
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
            message.thread = alex
            context.insert(message)
        }
        // A picture with a message, so the conversation shows what an image
        // from the phone looks like.
        let pictureMessage = Message(
            messageId: "m6",
            body: "Look at this",
            date: Date(timeIntervalSinceNow: -170),
            isOutgoing: false
        )
        pictureMessage.thread = alex
        context.insert(pictureMessage)
        if let picture = samplePicture() {
            let attachment = MessageAttachment(
                uniqueIdentifier: "sample-photo.jpg",
                partId: 1,
                mimeType: "image/jpeg",
                filename: "sample-photo.jpg",
                thumbnailData: picture
            )
            attachment.message = pictureMessage
            context.insert(attachment)
        }
        // A text that never reached the phone, so the state is there to see.
        let lost = Message(
            messageId: "m5",
            body: "On my way home",
            date: Date(timeIntervalSinceNow: -60),
            isOutgoing: true
        )
        lost.deliveryState = "failed"
        lost.thread = alex
        context.insert(lost)
        // A text the phone holds, so that state is there to see too.
        let held = Message(
            messageId: "m7",
            body: "The keys are on the table",
            date: Date(timeIntervalSinceNow: -90),
            isOutgoing: true
        )
        held.deliveryState = SmsDelivery.phoneHasIt.rawValue
        held.thread = alex
        context.insert(held)
        alex.unreadCount = 1
        alex.snippet = "On my way home"
        alex.lastMessageDate = Date(timeIntervalSinceNow: -60)
        context.insert(alex)

        let work = MessageThread(
            threadId: "thread-work",
            address: "+1 202 555 0101",
            contactName: "Jordan at work",
            deviceId: sampleDeviceId
        )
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
            deviceId: sampleDeviceId,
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
            deviceId: sampleDeviceId,
            appName: "Gmail",
            title: "Jordan",
            text: "The build is green again."
        )
        mail.timestamp = Date(timeIntervalSinceNow: -3600)
        context.insert(mail)

        let code = PhoneNotification(
            notificationId: "n3",
            deviceId: sampleDeviceId,
            appName: "Messages",
            title: "Sign-in code",
            text: "Your verification code is 482193."
        )
        code.timestamp = Date(timeIntervalSinceNow: -180)
        context.insert(code)

        // A password, so the page shows what a hidden secret looks like.
        let password = PhoneNotification(
            notificationId: "n4",
            deviceId: sampleDeviceId,
            appName: "Password Manager",
            title: "New sign-in",
            text: "Your password is Hunter2"
        )
        password.timestamp = Date(timeIntervalSinceNow: -240)
        context.insert(password)
    }

    /// The apps that have sent alerts, so the settings screen has something
    /// to show.
    private static func insertNotificationApps(into context: ModelContext) {
        let signal = NotificationApp(appName: "Signal", deviceId: sampleDeviceId)
        signal.lastSeen = Date(timeIntervalSinceNow: -120)
        context.insert(signal)

        let mail = NotificationApp(appName: "Gmail", deviceId: sampleDeviceId)
        mail.lastSeen = Date(timeIntervalSinceNow: -3600)
        context.insert(mail)

        let game = NotificationApp(appName: "Steam", isBlocked: true, deviceId: sampleDeviceId)
        game.lastSeen = Date(timeIntervalSinceNow: -7200)
        context.insert(game)
    }

    /// The last thing that was on a clipboard.
    private static func insertClipboard(into context: ModelContext) {
        let fromPhone = ClipboardEntry(
            kind: "text",
            content: "https://example.org/tickets/4821",
            source: "phone",
            deviceId: sampleDeviceId
        )
        fromPhone.timestamp = Date(timeIntervalSinceNow: -300)
        context.insert(fromPhone)

        let fromMac = ClipboardEntry(
            kind: "text",
            content: "See you at seven",
            source: "mac",
            deviceId: sampleDeviceId
        )
        fromMac.timestamp = Date(timeIntervalSinceNow: -900)
        context.insert(fromMac)

        if let picture = samplePicture() {
            let image = ClipboardEntry(
                kind: "image",
                content: "clipboard-1763000000000.png",
                source: "mac",
                imageData: picture,
                deviceId: sampleDeviceId
            )
            image.timestamp = Date(timeIntervalSinceNow: -600)
            context.insert(image)
        }
    }

    /// A small picture for the sample data.
    ///
    /// The clipboard page shows the picture with the entry, so the sample
    /// data has one to show.
    private static func samplePicture() -> Data? {
        let size = NSSize(width: 160, height: 100)
        let image = NSImage(size: size)
        image.lockFocus()
        let sky = NSGradient(colors: [
            NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.78, alpha: 1),
            NSColor(calibratedRed: 0.36, green: 0.78, blue: 0.76, alpha: 1),
        ])
        sky?.draw(in: NSRect(origin: .zero, size: size), angle: -60)
        NSColor(calibratedWhite: 1, alpha: 0.92).setFill()
        NSBezierPath(ovalIn: NSRect(x: 104, y: 56, width: 32, height: 32)).fill()
        NSColor(calibratedRed: 0.12, green: 0.32, blue: 0.24, alpha: 1).setFill()
        let hill = NSBezierPath()
        hill.move(to: NSPoint(x: 0, y: 0))
        hill.line(to: NSPoint(x: 74, y: 52))
        hill.line(to: NSPoint(x: 160, y: 0))
        hill.close()
        hill.fill()
        image.unlockFocus()

        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff)
        else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }

    /// A few of the contacts on the phone.
    private static func insertContacts(into context: ModelContext) {
        let alex = Contact(
            uid: "contact-alex",
            name: "Alex Sample",
            number: "+1 202 555 0100",
            deviceId: sampleDeviceId
        )
        context.insert(alex)

        let jordan = Contact(
            uid: "contact-jordan",
            name: "Jordan Sample",
            number: "+1 202 555 0101",
            deviceId: sampleDeviceId
        )
        context.insert(jordan)

        let reception = Contact(uid: "contact-reception", name: "Reception", deviceId: sampleDeviceId)
        context.insert(reception)

        let robin = Contact(
            uid: "contact-robin",
            name: "Robin Sample",
            number: "+1 202 555 0102",
            deviceId: sampleDeviceId
        )
        context.insert(robin)

        let casey = Contact(
            uid: "contact-casey",
            name: "Casey Sample",
            numbers: ["+1 202 555 0103", "+1 202 555 0104"],
            deviceId: sampleDeviceId
        )
        context.insert(casey)

        let receptionNorth = Contact(
            uid: "contact-reception-north",
            name: "Reception North",
            deviceId: sampleDeviceId
        )
        context.insert(receptionNorth)
    }

    /// The calls the phone has reported.
    private static func insertCalls(into context: ModelContext) {
        let ringing = CallRecord(
            number: "+1 202 555 0102",
            contactName: "Lucy Sample",
            kind: "ringing",
            deviceId: sampleDeviceId
        )
        ringing.isActive = true
        ringing.date = Date(timeIntervalSinceNow: -20)
        context.insert(ringing)

        let missed = CallRecord(
            number: "+1 202 555 0100",
            contactName: "Alex Sample",
            kind: "missed",
            deviceId: sampleDeviceId
        )
        missed.date = Date(timeIntervalSinceNow: -5_400)
        context.insert(missed)

        let answeredAgain = CallRecord(
            number: "+1 202 555 0100",
            contactName: "Alex Sample",
            kind: "answered",
            deviceId: sampleDeviceId
        )
        answeredAgain.date = Date(timeIntervalSinceNow: -7_200)
        context.insert(answeredAgain)

        let answered = CallRecord(
            number: "+1 202 555 0101",
            contactName: "Jordan Sample",
            kind: "answered",
            deviceId: sampleDeviceId
        )
        answered.date = Date(timeIntervalSinceNow: -86_400)
        context.insert(answered)
    }

    /// One transfer that is done and one that is running.
    private static func insertTransfers(into context: ModelContext) {
        let sent = Transfer(
            transferId: "t1",
            filename: "holiday-photo.jpg",
            direction: "toPhone",
            deviceId: sampleDeviceId
        )
        sent.bytesSent = 2_411_724
        sent.totalBytes = 2_411_724
        sent.state = "done"
        sent.timestamp = Date(timeIntervalSinceNow: -7200)
        context.insert(sent)

        let received = Transfer(
            transferId: "t2",
            filename: "invoice.pdf",
            direction: "fromPhone",
            deviceId: sampleDeviceId
        )
        received.bytesReceived = 184_320
        received.bytesSent = 524_288
        received.totalBytes = 2_097_152
        received.state = "running"
        received.timestamp = Date(timeIntervalSinceNow: -120)
        context.insert(received)
    }
}
