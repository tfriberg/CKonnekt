import AppKit
import SwiftData
import CKonnektKit

/// Self-test for agents: runs the app's real functions on a test store,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
///   APP_STORE=/tmp/CKonnekt-self.store ~/Applications/CKonnekt.app/Contents/MacOS/CKonnekt --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            let context = model.container.mainContext

            checkRelativeTime()
            checkMenuBarIcon()
            checkDeviceList(model: model)
            checkStoredDevice(context: context)
            checkPairingSheet(model: model)
            checkStoredConversations(context: context)
            checkMirroredAlerts(model: model, context: context)
            checkBlockedApps(model: model, context: context)
            checkTexts(model: model, context: context)
            checkDuplicateThreads(model: model, context: context)
            checkRingAndClipboard(model: model, context: context)
            checkCalls(model: model, context: context)
            checkQuickNotificationWins(model: model, context: context)
            checkRemoteControl()
            checkDrops()
            checkClipboardImage(context: context)
            checkPhoneFiles()
            checkDialing()
            checkSettings()
            checkTransfers(model: model, context: context)
            checkContacts(model: model, context: context)
            checkStoredItems(context: context)

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// The words the app uses for how long ago something was.
    private static func checkRelativeTime() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        check("a moment ago reads as just now",
              RelativeTime.describe(now.addingTimeInterval(-30), now: now) == "just now")
        check("one minute stays singular",
              RelativeTime.describe(now.addingTimeInterval(-60), now: now) == "1 minute ago")
        check("minutes are counted",
              RelativeTime.describe(now.addingTimeInterval(-180), now: now) == "3 minutes ago")
        check("hours are counted",
              RelativeTime.describe(now.addingTimeInterval(-7200), now: now) == "2 hours ago")
        check("a day is counted",
              RelativeTime.describe(now.addingTimeInterval(-86_400), now: now) == "1 day ago")
        check("no date reads as never",
              RelativeTime.describe(nil, now: now) == "never")
    }

    /// The menu bar icon is rendered by AppKit, so it follows the menu bar's
    /// light or dark appearance like the other status items do.
    private static func checkMenuBarIcon() {
        check("the bundled menu bar icon is a template image",
              MenuBarController.shared.statusItemUsesBundledTemplateImage)
    }

    /// The phone list the dashboard shows.
    private static func checkDeviceList(model: AppModel) {
        model.showSampleDevices([
            LiveDevice(id: "zebra", name: "Zebra", status: .connected),
            LiveDevice(id: "anna", name: "Sample Phone", status: .connected, isPaired: true),
        ])
        check("the paired phone comes first", model.primaryDevice?.name == "Sample Phone")
        check("both phones are known", model.devices.count == 2)
        check("the phones are sorted by name",
              model.devices.map(\.name) == ["Sample Phone", "Zebra"])

        // The phone tells us its battery when the level changes, and not
        // every time the link comes up. A phone that says nothing about its
        // battery has not lost it.
        model.updateDevices([
            LiveDevice(id: "battery-phone", name: "Battery Phone", status: .connected,
                       isPaired: true, batteryPercent: 69, isCharging: false),
        ])
        model.updateDevices([
            LiveDevice(id: "battery-phone", name: "Battery Phone", status: .connected,
                       isPaired: true),
        ])
        let kept = model.devices.first { $0.id == "battery-phone" }
        check("a phone that says nothing about its battery keeps the last one",
              kept?.batteryPercent == 69)

        // A phone that tells us a new level is believed.
        model.updateDevices([
            LiveDevice(id: "battery-phone", name: "Battery Phone", status: .connected,
                       isPaired: true, batteryPercent: 42, isCharging: true),
        ])
        let changed = model.devices.first { $0.id == "battery-phone" }
        check("a new battery level is taken", changed?.batteryPercent == 42)
        check("a charging phone is known", changed?.isCharging == true)
    }

    /// The phone the store keeps.
    private static func checkStoredDevice(context: ModelContext) {
        let record = Device(deviceId: "stored-device-0000000000000000", name: "Stored Phone", type: "phone")
        record.batteryPercent = 55
        record.isReachable = true
        context.insert(record)
        try? context.save()

        let stored = (try? context.fetch(FetchDescriptor<Device>())) ?? []
        let found = stored.first { $0.deviceId == record.deviceId }
        check("the phone is stored", found != nil)
        check("the battery is stored", found?.batteryPercent == 55)
        check("the phone is stored as reachable", found?.isReachable == true)

        if let found { context.delete(found) }
        try? context.save()
    }

    /// The sheet that pairs with a phone.
    private static func checkPairingSheet(model: AppModel) {
        model.pairing = PairingSheetState(deviceId: "pixel", name: "Sample Phone", phase: .waiting)
        check("the pairing sheet shows the phone", model.pairing?.name == "Sample Phone")
        check("the pairing sheet starts by waiting", model.pairing?.phase == .waiting)

        model.pairing?.phase = .rejected
        check("a rejected pairing is shown", model.pairing?.phase == .rejected)

        model.pairing?.phase = .failed("Unable to pair with this phone.")
        check("a failed pairing keeps its reason",
              model.pairing?.phase == .failed("Unable to pair with this phone."))

        model.pairing = nil
        check("the pairing sheet closes", model.pairing == nil)
    }

    /// The conversations the store keeps.
    private static func checkStoredConversations(context: ModelContext) {
        let thread = MessageThread(threadId: "thread-1", address: "+1 202 555 0100", contactName: "Alex")
        let message = Message(messageId: "message-1", body: "Hello there")
        message.thread = thread
        context.insert(message)
        context.insert(thread)
        try? context.save()

        let threads = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let found = threads.first { $0.threadId == "thread-1" }
        check("the conversation is stored", found != nil)
        check("the message belongs to the conversation", found?.messages.first?.body == "Hello there")

        if let found { context.delete(found) }
        try? context.save()
    }

    /// The conversations that are the same number in two ways.
    ///
    /// The phone can know one number by two ids, and the Mac can be left
    /// with two rows for it. One number is one row.
    private static func checkDuplicateThreads(model: AppModel, context: ModelContext) {
        // The row the Mac made when the user wrote the number without the
        // country code.
        let mine = MessageThread(threadId: "0700000001", address: "0700000001")
        let myMessage = Message(messageId: "mine-1", body: "Hello from the Mac")
        myMessage.thread = mine
        context.insert(myMessage)
        context.insert(mine)

        // The row the phone made, with the country code.
        let theirs = MessageThread(threadId: "2", address: "+46700000001")
        theirs.phoneThreadIds = ["2"]
        let theirMessage = Message(messageId: "theirs-1", body: "Hello from the phone")
        theirMessage.thread = theirs
        context.insert(theirMessage)
        context.insert(theirs)
        try? context.save()

        model.mergeDuplicateThreads()

        let threads = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let rows = threads.filter { PhoneNumber.same($0.address, "0700000001") }
        check("one number is one conversation", rows.count == 1)
        check("the conversation keeps the number with the country code",
              rows.first?.address == "+46700000001")
        check("the conversation keeps both messages", rows.first?.messages.count == 2)
        check("the conversation knows both of the phone's ids",
              rows.first?.phoneThreadIds.contains("2") == true)

        // A message from the phone in another way of writing the number
        // lands in the same conversation.
        let echo = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(3),
                    "thread_id": .number(2),
                    "addresses": .array([.object(["address": .string("+46700000001")])]),
                    "body": .string("Hello again"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(1),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(echo))
        let after = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let rowsAfter = after.filter { PhoneNumber.same($0.address, "0700000001") }
        check("a message in another way of writing the number stays in the conversation",
              rowsAfter.count == 1)
        check("the message is in the conversation",
              rowsAfter.first?.messages.contains { $0.body == "Hello again" } == true)

        // The test leaves the store as it found it.
        for row in rowsAfter { context.delete(row) }
        try? context.save()
    }

    /// The alerts that come in from the phone.
    private static func checkMirroredAlerts(model: AppModel, context: ModelContext) {
        var packet = NetworkPacket(type: .notification, body: [
            "id": .string("mirrored-1"),
            "appName": .string("Signal"),
            "title": .string("Alex"),
            "text": .string("Bring the good bread"),
            "time": .string("1795108634821"),
            "isClearable": .bool(true),
        ])
        guard let alert = PhoneAlert.parse(packet) else {
            check("the alert from the phone is read", false)
            return
        }
        check("the alert from the phone is read", true)
        model.record(alert)

        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let kept = stored.first { $0.notificationId == "mirrored-1" }
        check("the alert from the phone is kept", kept != nil)
        check("the alert keeps its title", kept?.title == "Alex")
        check("the alert keeps its body", kept?.text == "Bring the good bread")

        // The phone takes the alert away.
        packet.body["isCancel"] = .bool(true)
        guard let dismissed = PhoneAlert.parse(packet) else {
            check("a dismissed alert is read", false)
            return
        }
        check("a dismissed alert is read", dismissed.isCancelled)
        model.record(dismissed)

        let after = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        check("an alert the phone took away is gone",
              after.first { $0.notificationId == "mirrored-1" } == nil)

        // A fresh snapshot retires an alert the phone no longer has, while
        // keeping one that arrived in answer to the request.
        let requestedAt = Date.now
        let stalePacket = NetworkPacket(type: .notification, body: [
            "id": .string("stale-snapshot-1"),
            "appName": .string("Refresh Test"),
            "title": .string("Old alert"),
        ])
        let currentPacket = NetworkPacket(type: .notification, body: [
            "id": .string("current-snapshot-1"),
            "appName": .string("Refresh Test"),
            "title": .string("Current alert"),
        ])
        guard let staleAlert = PhoneAlert.parse(stalePacket),
              let currentAlert = PhoneAlert.parse(currentPacket) else {
            check("the alerts for a fresh snapshot are read", false)
            return
        }
        model.record(staleAlert, from: "phone", receivedAt: requestedAt.addingTimeInterval(-60))
        model.record(currentAlert, from: "phone", receivedAt: requestedAt.addingTimeInterval(1))
        model.beginNotificationRefresh(deviceId: "phone", requestedAt: requestedAt)

        let refreshed = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        check("an alert missing from a fresh snapshot is retired",
              refreshed.first { $0.notificationId == "stale-snapshot-1" } == nil)
        check("an alert in a fresh snapshot is kept",
              refreshed.first { $0.notificationId == "current-snapshot-1" } != nil)
        for row in refreshed where row.notificationId == "current-snapshot-1" {
            context.delete(row)
        }
        try? context.save()
    }

    /// The apps the user stops, so they do not reach the Mac.
    private static func checkBlockedApps(model: AppModel, context: ModelContext) {
        var packet = NetworkPacket(type: .notification, body: [
            "id": .string("blocked-1"),
            "appName": .string("Spotify"),
            "title": .string("A song"),
        ])
        guard let alert = PhoneAlert.parse(packet) else {
            check("the alert from the phone is read", false)
            return
        }

        // The app is remembered, so the settings screen can list it.
        model.record(alert)
        check("the app is remembered", model.notificationApps().contains { $0.appName == "Spotify" })

        // The user stops the app.
        guard let spotify = model.notificationApps().first(where: { $0.appName == "Spotify" }) else {
            check("the app can be stopped", false)
            return
        }
        model.setAllowed(false, for: spotify)
        check("turning the switch off blocks the app",
              model.allowsNotifications(for: spotify) == false
                && model.blockedApps().contains("Spotify"))

        // The list of blocked apps survives a restart of the app.
        let stored = (try? context.fetch(FetchDescriptor<NotificationApp>())) ?? []
        check("the blocked app is in the store",
              stored.first { $0.appName == "Spotify" }?.isBlocked == true)

        // A new alert from the blocked app does not reach the Mac.
        let decision = AlertPolicy.decision(for: alert, blockedApps: model.blockedApps())
        check("an alert from a blocked app is dropped", decision == .drop)

        // A dismissal still goes through, so the phone and the Mac agree.
        packet.body["isCancel"] = .bool(true)
        guard let dismissed = PhoneAlert.parse(packet) else {
            check("a dismissed alert is read", false)
            return
        }
        let dismissal = AlertPolicy.decision(for: dismissed, blockedApps: model.blockedApps())
        check("a dismissal from a blocked app still goes through", dismissal == .remove)

        // Turning the switch on lets the app through again.
        model.setAllowed(true, for: spotify)
        check("turning the switch on allows the app",
              model.allowsNotifications(for: spotify)
                && model.blockedApps().isEmpty)

        // The test leaves the store as it found it.
        let alerts = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        for alert in alerts where alert.notificationId == "blocked-1" {
            context.delete(alert)
        }
        context.delete(spotify)
        try? context.save()
    }

    /// The conversations the phone lists, and the texts the Mac sends.
    private static func checkTexts(model: AppModel, context: ModelContext) {
        // The phone answers a request for the conversations with the newest
        // message of each conversation, as `kdeconnect.sms.messages`.
        let conversation = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(1),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("Bring the good bread"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(1),
                    "read": .number(0),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(conversation))

        let threads = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let anna = threads.first { $0.phoneThreadIds.contains("42") }
        check("the conversation from the phone is kept", anna != nil)
        check("the conversation keeps the phone's id", anna?.threadId == "42")
        check("the conversation keeps the number", anna?.address == "+1 202 555 0100")
        check("the message from the phone is kept",
              anna?.messages.contains { $0.body == "Bring the good bread" } == true)
        check("a message that came in is not sent", anna?.messages.first?.isOutgoing == false)
        check("the conversation keeps its unread count", anna?.unreadCount == 1)
        check("the sidebar counts the unread messages", model.unreadTotal == 1)

        guard let anna else { return }

        // An empty text is not sent.
        check("an empty text is not sent", model.sendText("   \n", to: anna) == false)

        // A text the Mac sends shows at once. There is no phone in the
        // self-test, so the text never reaches one and is called failed.
        check("a text can be sent", model.sendText("See you at seven", to: anna))
        let pending = anna.messages.first { $0.body == "See you at seven" }
        check("the sent text is in the store", pending != nil)
        check("a text with no phone is called failed", pending?.deliveryState == "failed")
        check("the conversation shows the sent text", anna.snippet == "See you at seven")
        if let pending {
            check("a failed text can be sent again", model.retry(pending))
        } else {
            check("a failed text can be sent again", false)
        }

        // A text that went out waits for the phone's echo.
        let onItsWay = Message(messageId: UUID().uuidString, body: "On my way", isOutgoing: true)
        onItsWay.deliveryState = "sending"
        onItsWay.thread = anna
        context.insert(onItsWay)
        try? context.save()
        check("a text on its way is waiting", onItsWay.deliveryState == "sending")

        // The phone echoes it back, so the bubble is confirmed, not doubled.
        let echo = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(2),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("On my way"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(2),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(echo))
        let sent = anna.messages.filter { $0.body == "On my way" }
        check("the echo confirms the sent text", sent.first?.deliveryState == "sent")
        check("the echo does not double the bubble", sent.count == 1)

        // A text the phone could not send is called failed, not sent.
        let lost = Message(messageId: UUID().uuidString, body: "No signal", isOutgoing: true)
        lost.deliveryState = "sending"
        lost.thread = anna
        context.insert(lost)
        try? context.save()
        let failure = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(3),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("No signal"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(5),
                    "read": .number(1),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(failure))
        check("a text the phone could not send is called failed", lost.deliveryState == "failed")

        // A text that was on its way when the app was closed is called
        // failed, so no bubble waits forever.
        let stale = Message(messageId: UUID().uuidString, body: "Sent yesterday", isOutgoing: true)
        stale.deliveryState = "sending"
        stale.date = Date.now.addingTimeInterval(-SmsDelivery.timeout - 60)
        stale.thread = anna
        context.insert(stale)
        try? context.save()
        model.lookAfterTextsOnTheirWay()
        check("a text left on its way is called failed", stale.deliveryState == "failed")

        // Reading the conversation clears the unread count.
        model.markRead(anna)
        check("reading the conversation clears its unread count", anna.unreadCount == 0)
        check("the sidebar badge goes away", model.unreadTotal == 0)

        // The packets the app asks the phone with are the ones the phone reads.
        let ask = SmsRequests.conversation(threadId: anna.remoteThreadIds.first ?? "")
        check("the conversation is asked for by its phone id", ask["threadID"] == .number(42))
        let request = SmsRequests.send(address: anna.address, body: "See you at seven")
        check("a text goes out as a request", request.type == NetworkPacket.PacketType.smsRequest.rawValue)
        check("the text is in the request", request["messageBody"] == .string("See you at seven"))
        check("the number is in the request",
              request["addresses"] == .array([.object(["address": .string("+1 202 555 0100")])]))

        // A contact can start the same new-message flow from another page.
        model.beginCompose(recipient: anna.address)
        check("a contact opens the new-message sheet",
              model.isComposePresented && model.composePreset == anna.address)
        let composed = model.sendComposedMessage(address: anna.address, text: "From a contact")
        check("a message started from a contact is sent", composed != nil)
        check("the contact's conversation is opened",
              model.openThreadId == anna.threadId && model.sidebar == .messages)
        check("the new-message sheet closes after sending",
              model.isComposePresented == false && model.composePreset.isEmpty)

        // A picture attached to a message is kept with the message.
        let preview = Data([0x89, 0x50, 0x4E, 0x47]).base64EncodedString()
        let pictureMessage = NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([
                .object([
                    "_id": .number(4),
                    "thread_id": .number(42),
                    "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
                    "body": .string("Look at this"),
                    "date": .number(Date.now.timeIntervalSince1970 * 1000),
                    "type": .number(1),
                    "read": .number(1),
                    "attachments": .array([
                        .object([
                            "part_id": .number(77),
                            "mime_type": .string("image/png"),
                            "encoded_thumbnail": .string(preview),
                            "unique_identifier": .string("photo.png"),
                        ]),
                    ]),
                ]),
            ]),
        ])
        model.merge(SmsMessage.parse(pictureMessage))
        let attachments = (try? context.fetch(FetchDescriptor<MessageAttachment>())) ?? []
        let attachment = attachments.first { $0.uniqueIdentifier == "photo.png" }
        check("the picture is attached to the message", attachment != nil)
        check("the picture keeps its preview", attachment?.thumbnailData?.isEmpty == false)
        model.applySmsAttachment(uniqueIdentifier: "photo.png", data: Data([1, 2, 3, 4]))
        check("the full picture can be put in the message", attachment?.data?.count == 4)

        // The test leaves the store as it found it.
        context.delete(anna)
        try? context.save()
    }

    /// Ringing the phone, and the clipboard in both directions.
    private static func checkRingAndClipboard(model: AppModel, context: ModelContext) {
        // A second ring right after the first is ignored.
        check("the first ring goes out", model.ring(deviceId: SeedData.sampleDeviceId))
        check("a second ring is ignored", model.ring(deviceId: SeedData.sampleDeviceId) == false)

        // The self-test puts the Mac clipboard back the way it found it.
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)

        // Text from the phone lands on the Mac clipboard.
        model.applyClipboard(from: "https://example.org/tickets/4821")
        check("the phone's text is on the Mac clipboard",
              pasteboard.string(forType: .string) == "https://example.org/tickets/4821")
        let clips = (try? context.fetch(
            FetchDescriptor<ClipboardEntry>(
                sortBy: [SortDescriptor(\ClipboardEntry.timestamp, order: .reverse)]
            )
        )) ?? []
        check("the phone's text is in the history",
              clips.first?.content == "https://example.org/tickets/4821")
        check("the history says where it came from", clips.first?.source == "phone")

        // The app's own write is not a new copy, and not sent back.
        let before = clips.count
        model.recordClipboardChange()
        let after = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        check("the app's own write is not a new copy", after.count == before)
        check("the phone's text is not sent back to the phone", model.lastClipboardSent == nil)

        // A copy on the Mac is kept in the history, and goes nowhere else.
        pasteboard.clearContents()
        pasteboard.setString("See you at seven", forType: .string)
        model.recordClipboardChange()
        let copied = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        check("copied text is in the history", copied.contains { $0.content == "See you at seven" })
        check("the history keeps the newest twenty", copied.count <= 20)
        check("a copy on the Mac is not sent to the phone", model.lastClipboardSent == nil)
        check("the page can show what is on the clipboard",
              model.clipboardNow.text == "See you at seven")

        // The clipboard goes to the phone when the user asks for it.
        check("the clipboard goes to the phone when the user asks",
              model.sendClipboardNow())
        check("the phone gets what is on the clipboard",
              model.lastClipboardSent == "See you at seven")
        check("the user is told that it went", model.clipboardNotice != nil)

        // The phone can ask for the clipboard, and gets it.
        pasteboard.clearContents()
        pasteboard.setString("Paste this", forType: .string)
        model.answerClipboardRequest()
        check("a phone that asks for the clipboard gets it",
              model.lastClipboardSent == "Paste this")

        // Put the clipboard back, and take the test entries out of the store.
        pasteboard.clearContents()
        if let saved { pasteboard.setString(saved, forType: .string) }
        for entry in (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        where entry.content == "https://example.org/tickets/4821"
            || entry.content == "See you at seven"
            || entry.content == "Paste this" {
            context.delete(entry)
        }
        try? context.save()
    }

    /// The calls the phone reports.
    private static func checkCalls(model: AppModel, context: ModelContext) {
        check("a new app session has no call event", model.lastCallEventReceivedAt == nil)

        func packet(_ body: [String: JSONValue]) -> NetworkPacket {
            NetworkPacket(type: .telephony, body: body)
        }
        let ringing = PhoneCall.parse(packet([
            "event": .string("ringing"),
            "phoneNumber": .string("+1 202 555 0100"),
            "contactName": .string("Alex"),
        ]))
        check("a ringing call is read", ringing?.event == .ringing)
        check("a ringing call names the caller", ringing?.notice?.title == "Alex")
        check("the call alert says who is calling",
              ringing?.notice?.body == "Incoming call from Alex")

        let missed = PhoneCall.parse(packet([
            "event": .string("missedCall"),
            "phoneNumber": .string("+1 202 555 0101"),
        ]))
        check("a missed call is a different alert", missed?.notice?.isMissed == true)

        let talking = PhoneCall.parse(packet([
            "event": .string("talking"),
            "phoneNumber": .string("+1 202 555 0101"),
        ]))
        check("a call being talked on raises no alert", talking?.notice == nil)

        // The call goes in the history, so the Calls page has it.
        let number = "+1 202 555 0100"
        if let ringing { model.record(call: ringing) }
        check("a call is in the history", model.callHistory().first?.number == number)
        check("a call that is ringing says so", model.callHistory().first?.kind == "ringing")
        check("the call event is remembered for this session", model.lastCallEventReceivedAt != nil)

        // The phone says the call was answered.
        model.record(call: PhoneCall(event: .talking, phoneNumber: number, contactName: "Alex"))
        check("a call that was answered says so", model.callHistory().first?.kind == "answered")

        // The phone says the call is over.
        model.record(call: PhoneCall(event: .ringing, phoneNumber: number, isCancelled: true))
        check("a call that was answered stays answered", model.callHistory().first?.kind == "answered")

        // A later call with the same number is a new call, not an update of
        // the old one.
        model.record(call: PhoneCall(event: .ringing, phoneNumber: number, contactName: "Alex"))
        model.record(call: PhoneCall(event: .talking, phoneNumber: number, contactName: "Alex"))
        model.record(call: PhoneCall(event: .ringing, phoneNumber: number, isCancelled: true))
        let answeredCalls = model.callHistory().filter { $0.number == number }
        check("each answered call has its own row", answeredCalls.count == 2)
        check("both answered calls are in the history",
              answeredCalls.allSatisfy { $0.kind == "answered" })

        // A call that rang and was never answered was missed.
        let other = "+1 202 555 0101"
        model.record(call: PhoneCall(event: .ringing, phoneNumber: other))
        model.record(call: PhoneCall(event: .ringing, phoneNumber: other, isCancelled: true))
        check("a call that rang and ended is over",
              model.callHistory().first { $0.number == other }?.kind == "ended")
        model.record(call: PhoneCall(event: .missedCall, phoneNumber: other))
        check("a call that was missed says so",
              model.callHistory().first { $0.number == other }?.kind == "missed")
        check("a missed call has one row",
              model.callHistory().filter { $0.number == other }.count == 1)

        // The phone can write the same number in two ways. The end of the
        // call still belongs to the row that was made when it rang.
        let international = "+1 202 555 0198"
        let national = "02025550198"
        model.record(call: PhoneCall(event: .ringing, phoneNumber: international))
        model.record(call: PhoneCall(event: .ringing, phoneNumber: national, isCancelled: true))
        let reformatted = model.callHistory().filter { PhoneNumber.same($0.number, international) }
        check("the end of a call is found when its number is written another way",
              reformatted.count == 1 && reformatted.first?.kind == "ended")

        // An old ended call must not be turned into a new missed call.
        let oldEnded = CallRecord(number: "+1 202 555 0195",
                                  contactName: "Old call",
                                  kind: "ended",
                                  date: Date.now.addingTimeInterval(-2 * 24 * 60 * 60))
        context.insert(oldEnded)
        try? context.save()
        model.record(call: PhoneCall(event: .missedCall, phoneNumber: oldEnded.number))
        check("an old ended call is left alone",
              oldEnded.kind == "ended")
        check("a new missed call gets its own row",
              model.callHistory().filter { $0.number == oldEnded.number }.count == 2)

        // A call cannot still be active after the app has stopped. Starting
        // the app again closes it instead of leaving a stale ringing row.
        let interrupted = CallRecord(number: "+1 202 555 0196",
                                    contactName: "Interrupted",
                                    kind: "ringing")
        interrupted.isActive = true
        context.insert(interrupted)
        try? context.save()
        let restarted = AppModel(container: model.container)
        check("a call interrupted by a restart is closed",
              interrupted.isActive == false && interrupted.kind == "ended")
        check("a restarted app session has no call event",
              restarted.lastCallEventReceivedAt == nil)

        // The test leaves the store as it found it.
        for call in model.callHistory() { context.delete(call) }
        try? context.save()
    }

    /// The quick notification and call wins from roadmap item R-002.
    private static func checkQuickNotificationWins(model: AppModel, context: ModelContext) {
        // The stock Android telephony plugin accepts an empty mute packet.
        let mute = TelephonyRequests.muteRinger()
        check("the phone can be asked to mute its ringer",
              mute.type == "kdeconnect.telephony.request_mute" && mute.body.isEmpty)
        check("muting the ringer is an advertised Mac capability",
              NetworkPacket.outgoingCapabilities.contains(mute.type))
        check("muting does nothing when no phone is paired",
              model.muteRinger() == .noPhone)

        // The likely code follows KDE Connect's rule: a block of four to ten
        // digits, with invisible separators removed.
        let codeAlert = PhoneAlert.parse(NetworkPacket(type: .notification, body: [
            "id": .string("verification-1"),
            "appName": .string("Verification Test"),
            "title": .string("Sign-in code"),
            "text": .string("Your code is 4\u{2063}8\u{2063}2\u{2063}1\u{2063}9\u{2063}3"),
            "actions": .array([.string("Copy 482193")]),
            "payloadHash": .string("5d41402abc4b2a76b9719d911017c592"),
        ]))
        guard let codeAlert else {
            check("the verification alert is read", false)
            return
        }
        check("the verification alert is read", true)
        check("the likely verification code is found",
              VerificationCode.find(in: codeAlert) == "482193")
        check("the phone icon hash is read",
              codeAlert.payloadHash == "5d41402abc4b2a76b9719d911017c592")

        let alertCategory = NotificationPresenter.category(for: codeAlert)
        check("the notification offers a Copy Code action",
              alertCategory.actions.contains { $0.title == "Copy Code" })
        let alertContent = NotificationPresenter.content(for: codeAlert)
        check("the notification carries the code for its action",
              alertContent.userInfo["verificationCode"] as? String == "482193")

        let callCategory = NotificationPresenter.category(
            for: CallNotice(title: "Test", body: "Incoming call", isMissed: false)
        )
        check("a ringing call offers a Mute Ringer action",
              callCategory.actions.contains { $0.title == "Mute Ringer" })

        // The phone's icon is a PNG and can be attached to the notification.
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=") ?? Data()
        check("the phone icon is attached to the notification",
              NotificationPresenter.content(for: codeAlert, iconData: png).attachments.count == 1)
        check("bytes that are not a PNG are not attached",
              NotificationPresenter.content(for: codeAlert, iconData: Data([1, 2, 3])).attachments.isEmpty)

        // Automatic copying is off until the user asks for it.
        let pasteboard = NSPasteboard.general
        let savedClipboard = pasteboard.string(forType: .string)
        check("automatic verification-code copying is off by default",
              model.copiesVerificationCodesAutomatically == false)
        model.record(codeAlert)
        check("an alert is not copied while automatic copying is off",
              pasteboard.string(forType: .string) == savedClipboard)

        // Quiet mode records the alert but keeps it out of Notification Center.
        model.setNotificationSuppression(.oneHour)
        check("quiet mode can be turned on",
              model.notificationsAreSuppressed() && model.notificationSuppressionChoice == .oneHour)
        check("an alert in quiet mode is recorded only",
              model.alertDecision(for: codeAlert) == .recordOnly)
        let quietStored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        check("an alert in quiet mode is still kept",
              quietStored.first { $0.notificationId == "verification-1" } != nil)
        model.setNotificationSuppression(nil)
        check("quiet mode can be turned off",
              model.notificationsAreSuppressed() == false)
        check("an alert after quiet mode is shown",
              model.alertDecision(for: codeAlert) == .show)

        // The user turns automatic copying on. The next alert is copied.
        model.copiesVerificationCodesAutomatically = true
        pasteboard.clearContents()
        pasteboard.setString("clipboard sentinel", forType: .string)
        model.record(codeAlert)
        check("a likely code is copied automatically after opt-in",
              pasteboard.string(forType: .string) == "482193")
        check("the copied code is remembered",
              model.lastCopiedVerificationCode == "482193")

        // The same alert arriving again does not copy the same code twice.
        pasteboard.clearContents()
        pasteboard.setString("clipboard sentinel", forType: .string)
        model.record(codeAlert)
        check("the same code is not copied twice",
              pasteboard.string(forType: .string) == "clipboard sentinel")

        // The explicit Copy Code action always works, even with automatic
        // copying turned off.
        model.copiesVerificationCodesAutomatically = false
        if let stored = model.alerts().first(where: { $0.notificationId == "verification-1" }) {
            model.copyVerificationCode(from: stored)
            check("a code can be copied explicitly",
                  pasteboard.string(forType: .string) == "482193")
        } else {
            check("a code can be copied explicitly", false)
        }

        // Put the clipboard back and take the test rows out of the store.
        pasteboard.clearContents()
        if let savedClipboard { pasteboard.setString(savedClipboard, forType: .string) }
        for row in (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        where row.notificationId == "verification-1" {
            context.delete(row)
        }
        for app in (try? context.fetch(FetchDescriptor<NotificationApp>())) ?? []
        where app.appName == "Verification Test" {
            context.delete(app)
        }
        for entry in (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        where entry.content == "482193" {
            context.delete(entry)
        }
        try? context.save()
    }

    /// The phone's remote pointer, presenter, and media controls.
    private static func checkRemoteControl() {
        check("the phone can send remote input",
              NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.mousepadRequest.rawValue))
        check("the phone can send the presentation pointer",
              NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.presenter.rawValue))
        check("the phone can ask for media controls",
              NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.mprisRequest.rawValue))
        check("the phone knows the Mac has a remote keyboard",
              NetworkPacket.outgoingCapabilities.contains(NetworkPacket.PacketType.mousepadKeyboardState.rawValue))

        let identity = DeviceIdentity(
            id: String(repeating: "a", count: 32),
            name: "My Mac"
        ).secureIdentityPacket()
        check("the identity packet carries the remote input capability",
              identity.strings("incomingCapabilities")?.contains(NetworkPacket.PacketType.mousepadRequest.rawValue) == true)
        check("the identity packet carries the media capability",
              identity.strings("outgoingCapabilities")?.contains(NetworkPacket.PacketType.mpris.rawValue) == true)

        let pointer = RemoteInputRequest.parse(NetworkPacket(type: .mousepadRequest, body: [
            "dx": .number(12),
            "dy": .number(-4),
        ]))
        check("remote pointer movement is read", pointer?.deltaX == 12 && pointer?.deltaY == -4)

        let absolutePointer = RemoteInputRequest.parse(NetworkPacket(type: .mousepadRequest, body: [
            "x": .number(400),
            "y": .number(250),
        ]))
        check("an absolute pointer position is used",
              absolutePointer?.pointerDestination(from: RemotePointerPosition(x: 10, y: 20))
                == RemotePointerPosition(x: 400, y: 250))

        let shortcut = RemoteInputRequest.parse(NetworkPacket(type: .mousepadRequest, body: [
            "key": .string("c"),
            "ctrl": .bool(true),
        ]))
        check("a modified remote key uses native shortcut delivery",
              shortcut?.keyboardDelivery == .shortcut(
                "c",
                modifiers: KeyboardModifiers(control: true)
              ))
        check("the Mac keyboard layout has a native shortcut key",
              MacKeyboardLayout.virtualKey(for: "c") != nil)
        check("the Mac keyboard layout has a native plus key",
              MacKeyboardLayout.virtualKey(for: "+") != nil)

        let presenter = PresenterRequest.parse(NetworkPacket(type: .presenter, body: [
            "dx": .number(0.01),
            "dy": .number(0.02),
        ]))
        check("presentation pointer movement is read",
              presenter?.deltaX == 0.01 && presenter?.deltaY == 0.02)

        let presenterFullscreen = RemoteInputRequest(specialKey: RemoteInputSpecialKey.f5.rawValue)
        check("the presenter's fullscreen action uses the macOS presentation shortcut",
              presenterFullscreen.keyboardDelivery == .presentationFullscreen)

        let media = MultimediaControlRequest.parse(NetworkPacket(type: .mprisRequest, body: [
            "player": .string(RemoteControlPackets.currentPlayerName),
            "action": .string("Next"),
        ]))
        check("a media action is read", media?.action == .next)

        let players = RemoteControlPackets.mediaPlayerList()
        check("the media player is called Current Player",
              players.strings("playerList") == [RemoteControlPackets.currentPlayerName])
        check("the phone is told that album art is not supported",
              players.bool("supportAlbumArtPayload") == false)

        func statusPacket(in plan: MultimediaControlPlan) -> NetworkPacket? {
            guard let last = plan.steps.last,
                  case .status(let packet) = last
            else { return nil }
            return packet
        }
        func playerListPacket(in plan: MultimediaControlPlan) -> NetworkPacket? {
            guard let first = plan.steps.first,
                  case .playerList(let packet) = first
            else { return nil }
            return packet
        }

        let mediaPlan = RemoteControlPackets.mediaControlPlan(for: MultimediaControlRequest(
            player: RemoteControlPackets.currentPlayerName,
            requestNowPlaying: true,
            requestVolume: true
        ))
        check("the current media player gets a status",
              statusPacket(in: mediaPlan)?.string("player") == RemoteControlPackets.currentPlayerName)
        check("the media status says volume is unknown",
              statusPacket(in: mediaPlan)?.int("volume") == -1)

        let unknownMediaPlan = RemoteControlPackets.mediaControlPlan(for: MultimediaControlRequest(
            player: "Another Player"
        ))
        check("an unknown media player gets the player list",
              playerListPacket(in: unknownMediaPlan)?.strings("playerList") == [RemoteControlPackets.currentPlayerName])
        check("an unknown media player gets no status", statusPacket(in: unknownMediaPlan) == nil)
    }

    /// The files that are dropped on the app.
    private static func checkDrops() {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-selftest-drops", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        for index in 0..<60 {
            let file = folder.appending(path: "file-\(index).txt")
            try? Data("hello".utf8).write(to: file)
        }

        let one = folder.appending(path: "file-0.txt")
        check("a dropped file is the file itself", DroppedFiles.expand([one]) == [one])

        let files = DroppedFiles.expand([folder])
        check("a dropped folder sends the files inside it", files.count == DroppedFiles.maximumFiles + 1)
        check("a drop of too many files is refused",
              files.count > DroppedFiles.maximumFiles)
    }

    /// An image on the Mac clipboard.
    private static func checkClipboardImage(context: ModelContext) {
        // The packet the phone reads for an image on the clipboard.
        let packet = ClipboardPackets.file(filename: "clipboard-1.png", size: 2048, port: 1741)
        check("an image goes out as a clipboard file",
              packet.type == NetworkPacket.PacketType.clipboardFile.rawValue)
        check("the image packet names the file", packet["filename"] == .string("clipboard-1.png"))
        check("the image packet says how big it is", packet.payloadSize == 2048)
        check("the image packet says where to come for it",
              packet.payloadTransferInfo?["port"] == .number(1741))

        // The name an image gets on the phone.
        let name = ClipboardImage.filename(now: Date(timeIntervalSince1970: 1_700_000_000))
        check("the image gets a png name", name.hasSuffix(".png"))

        // An image entry keeps the picture with it.
        let entry = ClipboardEntry(
            kind: "image",
            content: name,
            source: "mac",
            imageData: Data([0x89, 0x50, 0x4E, 0x47])
        )
        context.insert(entry)
        try? context.save()
        let stored = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        let kept = stored.first { $0.content == name }
        check("the image is in the history", kept != nil)
        check("the history keeps the picture", kept?.imageData?.count == 4)
        if let kept { context.delete(kept) }
        try? context.save()
    }

    /// The phone's file server.
    private static func checkPhoneFiles() {
        // The ask.
        let request = SftpPackets.startBrowsing()
        check("the phone is asked for its files",
              request.type == NetworkPacket.PacketType.sftpRequest.rawValue)
        check("the ask says to start browsing", request["startBrowsing"] == .bool(true))

        // The answer.
        let answer = NetworkPacket(type: .sftp, body: [
            "ip": .string("192.0.2.216"),
            "port": .number(1739),
            "user": .string("kdeconnect"),
            "password": .string("secret"),
            "path": .string("/storage/emulated/0"),
        ])
        let server = SftpPackets.parse(answer)
        check("the phone's answer gives the address", server?.host == "192.0.2.216")
        check("the phone's answer gives the port", server?.port == 1739)
        check("the phone's answer gives the login", server?.user == "kdeconnect")
        check("the phone's answer gives the password", server?.password == "secret")

        // A listing.
        let listing = SftpListing.parse("""
        sftp> ls -l /storage/emulated/0
        -rw-r--r--    ? user   wheel         107 Nov 20 12:50 /storage/emulated/0/notes.txt
        drwxr-xr-x    ? user   wheel        4096 Nov 20 12:50 /storage/emulated/0/DCIM
        """)
        check("a folder on the phone is read", listing.entries.count == 2)
        check("a file on the phone is read", listing.entries.first?.name == "notes.txt")
        check("a folder on the phone is told apart from a file",
              listing.entries.last?.isDirectory == true)

        // The phone's own server gives only the name of the file, so the
        // path is made from the folder that was asked for.
        let bare = SftpListing.parse("""
        d---------   2 u0_a999  media_rw     3452 Jul 21 14:20 Alarms
        d---------   4 u0_a999  media_rw     3452 Jul 24 13:15 DCIM
        """, in: "/storage/emulated/0")
        check("the phone's files get their path from the folder",
              bare.entries.first?.path == "/storage/emulated/0/Alarms")
        check("the phone's folders get their path from the folder",
              bare.entries.last?.path == "/storage/emulated/0/DCIM")
    }

    /// Calling a contact from the Mac.
    private static func checkDialing() {
        let url = DialAction.url(for: "+1 202 555 0100")
        check("a contact is dialled with a tel link", url?.absoluteString == "tel:+12025550100")
        check("a contact without a number cannot be dialled", DialAction.url(for: "") == nil)
    }

    /// The appearance and accent the settings screen writes.
    private static func checkSettings() {
        let store = ThemeStore.shared
        let oldAppearance = store.appearanceID
        let oldAccent = store.themeID

        store.appearanceID = AppearanceMode.dark.rawValue
        check("the appearance setting is kept",
              UserDefaults.standard.string(forKey: "appearance.mode") == "dark")
        check("the appearance applies at once", NSApp.appearance?.name == .darkAqua)

        store.themeID = "teal"
        check("the accent setting is kept",
              UserDefaults.standard.string(forKey: "appearance.accent") == "teal")

        // The self-test leaves the settings as it found them.
        store.appearanceID = oldAppearance
        store.themeID = oldAccent
        check("the settings go back", UserDefaults.standard.string(forKey: "appearance.mode") == oldAppearance)
    }

    /// The files that move to and from the phone.
    private static func checkTransfers(model: AppModel, context: ModelContext) {
        // The packet the phone sends when it shares a file.
        let packet = NetworkPacket(
            type: .shareRequest,
            body: ["filename": .string("invoice.pdf")],
            payloadSize: 184_320,
            payloadTransferInfo: ["port": .number(1739)]
        )
        guard let request = ShareRequest.parse(packet) else {
            check("a file from the phone is read", false)
            return
        }
        check("a file from the phone is read", request.filename == "invoice.pdf")
        check("the file says where to fetch it", request.port == 1739)

        // A transfer that is on its way.
        let transfer = Transfer(transferId: "self-transfer", filename: "photo.jpg", direction: "toPhone")
        transfer.state = "running"
        transfer.totalBytes = 1_000
        context.insert(transfer)
        try? context.save()

        model.updateTransfer(transferId: "self-transfer", sent: 400, total: 1_000)
        check("the transfer keeps its progress", transfer.bytesSent == 400)
        check("the transfer keeps its size", transfer.totalBytes == 1_000)

        // A transfer that fails says why.
        model.finishTransfer(transferId: "self-transfer", ok: false, message: "The phone said no")
        check("a failed transfer is marked", transfer.state == "failed")
        check("a failed transfer keeps the reason", transfer.errorMessage == "The phone said no")

        // A transfer that is running can be stopped.
        let running = Transfer(transferId: "self-transfer-2", filename: "movie.mov", direction: "fromPhone")
        running.state = "running"
        context.insert(running)
        try? context.save()
        model.cancelTransfer(running)
        check("a transfer can be cancelled", running.state == "cancelled")

        context.delete(transfer)
        context.delete(running)
        try? context.save()
    }

    /// The contacts the phone sends.
    private static func checkContacts(model: AppModel, context: ModelContext) {
        let card = """
        BEGIN:VCARD
        VERSION:3.0
        FN:Alex Sample
        N:Sample;Alex;;;
        TEL;TYPE=CELL:+1 202 555 0100
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "vCards": .array([
                .object(["uid": .string("uid-self"), "vCard": .string(card)]),
            ]),
        ])
        let contacts = ContactPackets.parseVCards(packet)
        check("a contact from the phone is read", contacts.first?.name == "Alex Sample")
        check("the contact keeps its number", contacts.first?.number == "+1 202 555 0100")

        model.merge(contacts: contacts)
        let stored = (try? context.fetch(FetchDescriptor<Contact>())) ?? []
        let kept = stored.first { $0.uid == "uid-self" }
        check("the contact is stored", kept != nil)
        check("the stored contact keeps its name", kept?.name == "Alex Sample")

        // The phone sends its contacts one field per contact, with the id of
        // the contact as the name of the field.
        let fromPhone = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-phone")]),
            "uid-phone": .string(card),
        ])
        let phoneContacts = ContactPackets.parseVCards(fromPhone)
        check("the cards the phone sends one by one are read",
              phoneContacts.first?.name == "Alex Sample")

        // The phone writes a name with letters outside plain ASCII
        // quoted-printable, so the name is read as text and not as a row of
        // escapes.
        let escaped = """
        BEGIN:VCARD
        VERSION:2.1
        N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:;=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74;;;
        FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74
        TEL;PREF:202-555-0100
        END:VCARD
        """
        let escapedPacket = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-escaped")]),
            "uid-escaped": .string(escaped),
        ])
        let escapedContacts = ContactPackets.parseVCards(escapedPacket)
        check("a name the phone writes escaped is read as text",
              escapedContacts.first?.name == "Blåbärshuset")
        check("the number of a contact the phone writes escaped is kept",
              escapedContacts.first?.number == "202-555-0100")

        // A long name the phone writes over two lines, with a "=" at the
        // end of the first line.
        let overTwoLines = "BEGIN:VCARD\r\nVERSION:2.1\r\n"
            + "FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=C3=85=74=65=72=76=69=6E=6E=69=6E=67=73=63=65=6E=74=72=61=6C=20=53=C3=\r\n"
            + "=B6=64=72=61=20=4D=C3=A5=6C=65\r\nEND:VCARD"
        let twoLinePacket = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-two-lines")]),
            "uid-two-lines": .string(overTwoLines),
        ])
        check("a name the phone writes over two lines is read whole",
              ContactPackets.parseVCards(twoLinePacket).first?.name == "Återvinningscentral Södra Måle")

        // The list of contact ids comes as words, with a time for each.
        let ids = NetworkPacket(type: .contactsResponseUIDsTimestamps, body: [
            "uids": .array([.string("uid-phone")]),
            "uid-phone": .number(1_700_000_000_000),
        ])
        check("the ids the phone sends as words are read",
              ContactPackets.parseUIDs(ids) == ["uid-phone"])
        check("the time each contact changed is read",
              ContactPackets.parseTimestamps(ids)["uid-phone"] == 1_700_000_000_000)

        // Only the contacts that are new or changed are asked for again.
        model.merge(contacts: [PhoneContact(uid: "uid-phone", name: "Alex Sample",
                                             numbers: ["+1 202 555 0100"],
                                             timestamp: 1_700_000_000_000)])
        let wanted = model.contactsToAsk(uids: ["uid-phone", "uid-new"],
                                         timestamps: ["uid-phone": 1_700_000_000_000,
                                                      "uid-new": 1_700_000_000_001])
        check("a contact that has not changed is not asked for again",
              wanted == ["uid-new"])
        let changed = model.contactsToAsk(uids: ["uid-phone"],
                                           timestamps: ["uid-phone": 1_700_000_000_999])
        check("a contact that changed is asked for again",
              changed == ["uid-phone"])

        // The recipient field of the sheet for a new text looks up the
        // contacts of the phone, so a person can be found by name and by
        // number.
        let byName = model.contactRecipients(for: "anna")
        check("the recipient field finds a contact by name",
              byName.first?.name == "Alex Sample")
        let byNumber = model.contactRecipients(for: "02025550100")
        check("the recipient field finds a contact by number",
              byNumber.first?.number == "+1 202 555 0100")
        check("the best fit comes first",
              byName.first?.name == "Alex Sample")
        check("one letter is not a search",
              model.contactRecipients(for: "a").isEmpty)
        check("two digits are not a search",
              model.contactRecipients(for: "07").isEmpty)
        check("the list of matches is short",
              model.contactRecipients(for: "anna", limit: 1).count == 1)

        // A name that was written is looked up, so a text never goes to a
        // name instead of a number.
        check("a name is looked up in the contacts",
              model.contactNumber(named: "anna lind") == "+1 202 555 0100")
        check("a name that nobody has is not a number",
              model.contactNumber(named: "nobody at all").isEmpty)

        // A conversation with the number gets the name of the contact, even
        // when the number is written in another way.
        let thread = MessageThread(threadId: "0700000001", address: "+46700000001")
        context.insert(thread)
        try? context.save()
        model.merge(contacts: [PhoneContact(uid: "uid-self", name: "Alex Sample",
                                             numbers: ["0700000001"])])
        let named = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        check("a conversation gets the name of the contact",
              named.first { $0.threadId == "0700000001" }?.contactName == "Alex Sample")

        // The conversations the user had lately are the people a text is
        // usually for.
        check("the conversations they had lately are offered",
              model.recentRecipients().contains { $0.number == "+46700000001" })

        // The test leaves the store as it found it.
        if let kept { context.delete(kept) }
        for row in named where row.threadId == "0700000001" { context.delete(row) }
        for row in stored where row.uid == "uid-phone" { context.delete(row) }
        try? context.save()
        model.reloadContacts()
    }

    /// The alerts, the clipboard, and the transfers the store keeps.
    private static func checkStoredItems(context: ModelContext) {
        let notification = PhoneNotification(
            notificationId: "notification-1",
            appName: "Signal",
            title: "Alex",
            text: "Bring the good bread"
        )
        notification.replyId = "reply-1"
        notification.actionTitles = ["Mark as Read", "Reply"]
        context.insert(notification)

        let clipboard = ClipboardEntry(kind: "text", content: "See you at seven", source: "phone")
        context.insert(clipboard)

        let transfer = Transfer(transferId: "transfer-1", filename: "holiday-photo.jpg", direction: "toPhone")
        transfer.bytesSent = 1024
        transfer.state = "running"
        context.insert(transfer)
        try? context.save()

        let notifications = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let stored = notifications.first { $0.notificationId == "notification-1" }
        check("the alert is stored", stored?.appName == "Signal")
        check("the alert keeps its reply id", stored?.replyId == "reply-1")

        let clips = (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        check("the clipboard entry is stored",
              clips.contains { $0.content == "See you at seven" })

        let transfers = (try? context.fetch(FetchDescriptor<Transfer>())) ?? []
        check("the transfer is stored", transfers.first?.filename == "holiday-photo.jpg")
        check("the transfer keeps its progress", transfers.first?.bytesSent == 1024)

        context.delete(notification)
        context.delete(clipboard)
        context.delete(transfer)
        try? context.save()
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
