import AppKit
import Foundation
import CKonnektKit
import SwiftData

// MARK: - Stored data

/// A phone we know about.
///
/// The live state comes from the connection manager. This is the durable
/// record, so the dashboard can still show a phone that is out of reach
/// after a restart.
@Model
final class Device {
    /// The phone's device id. The phone uses the same id everywhere.
    var deviceId: String
    /// The name the phone shows.
    var name: String
    /// The kind of device, such as `phone`.
    var type: String
    /// The protocol version the phone speaks.
    var protocolVersion: Int
    /// The address the phone listened on the last time we saw it.
    ///
    /// The address changes when the phone takes another network, so it is a
    /// name when the phone gave one. It is a way back to the phone when the
    /// search has not found it yet.
    var host: String = ""
    /// The port the phone listens on.
    var port: Int = 1716
    /// Whether the phone was reachable the last time we saw it.
    var isReachable: Bool = false
    /// How much battery the phone has, as a percentage.
    var batteryPercent: Int? = nil
    /// Whether the phone is charging.
    var isCharging: Bool? = nil
    /// When the phone was last seen.
    var lastSeen: Date? = nil
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(
        deviceId: String,
        name: String,
        type: String = "unknown",
        protocolVersion: Int = NetworkPacket.protocolVersion
    ) {
        self.deviceId = deviceId
        self.name = name
        self.type = type
        self.protocolVersion = protocolVersion
    }
}

/// One conversation with one address on the phone.
///
/// Named `MessageThread` and not `Thread`, because `Thread` is a Foundation
/// type and the app module would shadow it.
@Model
final class MessageThread {
    /// The phone's id for the conversation.
    ///
    /// A conversation the Mac started has the number as its id, until the
    /// phone answers and gives it one of its own.
    var threadId: String
    /// The phone this conversation belongs to.
    ///
    /// The same person can have a conversation on more than one phone, so
    /// the phone's device id keeps the rows apart.
    var deviceId: String = ""
    /// The ids the phone knows this conversation by.
    ///
    /// The phone can have two conversations for one number, when the number
    /// is written in two ways. The Mac shows one conversation, and asks the
    /// phone for both of its threads, so no message is left out.
    var phoneThreadIds: [String] = []
    /// The address the conversation is with.
    var address: String
    /// The name the phone shows for the address.
    var contactName: String = ""
    /// How many messages have not been read.
    var unreadCount: Int = 0
    /// The newest message, as the phone previews it.
    var snippet: String = ""
    /// When the newest message was sent. The list is ordered by this.
    var lastMessageDate: Date = Date.now
    /// The messages in the conversation.
    @Relationship(deleteRule: .cascade, inverse: \Message.thread)
    var messages: [Message] = []
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(threadId: String, address: String, contactName: String = "", deviceId: String = "") {
        self.threadId = threadId
        self.address = address
        self.contactName = contactName
        self.deviceId = deviceId
    }

    /// The name the list shows: the contact name, or the number.
    var title: String {
        contactName.isEmpty ? address : contactName
    }

    /// The ids to ask the phone for.
    ///
    /// The phone names its conversations with a number, so a conversation the
    /// Mac started has no id to ask for until the phone has answered.
    var remoteThreadIds: [String] {
        if phoneThreadIds.isEmpty == false { return phoneThreadIds }
        // A conversation the phone made has the phone's id as its own id.
        // A conversation the Mac made has the number as its id, and the
        // number is the address too.
        if threadId.isEmpty == false,
           threadId.allSatisfy(\.isNumber), Int(threadId) != nil,
           PhoneNumber.same(threadId, address) == false {
            return [threadId]
        }
        return []
    }

    /// The messages in the order they were sent.
    var orderedMessages: [Message] {
        messages.sorted { $0.date < $1.date }
    }

    /// Keeps the id the phone knows this conversation by.
    func remember(phoneThreadId id: String) {
        guard id.isEmpty == false else { return }
        guard phoneThreadIds.contains(id) == false else { return }
        phoneThreadIds.append(id)
    }
}

/// One message inside a conversation.
@Model
final class Message {
    /// The phone's id for the message.
    var messageId: String
    /// The text of the message.
    var body: String = ""
    /// When the message was sent, as shown in the conversation.
    ///
    /// For a message sent from the Mac this stays on the Mac's clock. Android
    /// may report a different wall clock, so its date is kept separately in
    /// `providerDate`. A retry keeps the original place in the conversation.
    var date: Date = Date.now
    /// When the latest local attempt to send this message began.
    ///
    /// This is the Mac's ordering clock. It is not replaced by Android's
    /// message date, and a retry updates it without moving the bubble.
    var attemptedAt: Date = Date.now
    /// The date Android reported for this message, when it reported one.
    ///
    /// This is display-only metadata. It is never compared with the Mac's
    /// clock or used to order local attempts.
    var providerDate: Date? = nil
    /// Whether the message was sent from the Mac.
    var isOutgoing: Bool = false
    /// Whether the message has been read.
    var isRead: Bool = true
    /// The subscription the message came in on, for phones with two SIMs.
    var subscriptionId: String = ""
    /// Where a message the Mac sent stands: `queued`, `sending`,
    /// `androidSending`, `sent`, `failed`, `androidFailed`, `unconfirmed`, or
    /// `draft`.
    ///
    /// A received message has no outgoing delivery to report, so its state is
    /// empty. A message the Mac sent is `queued` while it waits for the
    /// transport, then `sending` while Android works on it, and `sent` only
    /// when Android reports it as sent.
    var deliveryState: String = ""
    /// Why the text did not go out, when it did not.
    var deliveryError: String = ""
    /// When CKonnekt started waiting for Android to confirm this text.
    ///
    /// This is always a Mac clock value. Android's message date is kept in
    /// `providerDate` for display, but it must not be mixed with the Mac's
    /// elapsed time: the two phones' clocks can be different.
    var deliveryStartedAt: Date? = nil
    /// The phone's id for the current attempt, once the phone echoed it.
    var phoneId: String = ""
    /// Phone ids from older attempts of this same bubble.
    ///
    /// A retry reuses the bubble, so its earlier provider record must not be
    /// allowed to change the status of the new attempt. These ids are kept
    /// only to recognize and ignore such a late echo.
    var retiredPhoneIds: [String] = []
    /// True when an older attempt left the Mac without a provider id.
    ///
    /// Android's echo carries only its provider id. If the earlier attempt
    /// timed out before CKonnekt learned that id, a later echo cannot be
    /// attributed to the old attempt or the repeated one. The bubble stays
    /// one bubble, but the app does not guess that Android reported the new
    /// attempt sent.
    var hasUnattributedProviderAttempt: Bool = false
    /// True when this attempt was put on the wire.
    ///
    /// A text that was on the wire may have reached the phone, so the Mac
    /// never sends it again on its own. It waits for the phone's own rows,
    /// which are the only proof that it arrived. A text that never left the
    /// Mac has no such doubt and goes out as soon as the phone is back.
    var wentToTheWire: Bool = false
    /// When the Mac put this text on the wire, on the Mac's own clock.
    ///
    /// This is the moment the phone's answer about the text is measured
    /// from. The phone's copy of a text comes back while the phone is still
    /// answering for that text, so a copy that arrives much later belongs to
    /// something else.
    var wentOnTheWireAt: Date? = nil
    /// The files attached to the message.
    @Relationship(deleteRule: .cascade, inverse: \MessageAttachment.message)
    var attachments: [MessageAttachment] = []
    /// The conversation the message belongs to.
    var thread: MessageThread?
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(messageId: String, body: String = "", date: Date = Date.now, isOutgoing: Bool = false) {
        self.messageId = messageId
        self.body = body
        self.date = date
        self.attemptedAt = date
        self.isOutgoing = isOutgoing
    }

    /// Retires the phone id for an older attempt of this bubble.
    func retirePhoneID(_ id: String) {
        guard id.isEmpty == false else { return }
        guard retiredPhoneIds.contains(id) == false else { return }
        retiredPhoneIds.append(id)
        // A bubble does not need an unbounded provider history. The newest
        // ids are enough to recognize late echoes from recent attempts.
        if retiredPhoneIds.count > 20 {
            retiredPhoneIds.removeFirst(retiredPhoneIds.count - 20)
        }
    }
}

/// A file attached to a message.
///
/// The phone sends a small preview with the message and keeps the full file
/// in its message database. The preview is enough to show the attachment at
/// once; the full file is fetched when it is needed.
@Model
final class MessageAttachment {
    /// The name the phone knows the file by.
    var uniqueIdentifier: String
    /// The phone's id for the file part.
    var partId: Int64 = -1
    /// The kind of file, such as `image/jpeg`.
    var mimeType: String = ""
    /// The name shown for the file.
    var filename: String = ""
    /// The small preview that came with the message.
    var thumbnailData: Data? = nil
    /// The full file, when the phone has sent it.
    var data: Data? = nil
    /// The message the file belongs to.
    var message: Message?
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(
        uniqueIdentifier: String,
        partId: Int64 = -1,
        mimeType: String = "",
        filename: String = "",
        thumbnailData: Data? = nil
    ) {
        self.uniqueIdentifier = uniqueIdentifier
        self.partId = partId
        self.mimeType = mimeType
        self.filename = filename
        self.thumbnailData = thumbnailData
    }

    /// True when the file is a picture.
    var isImage: Bool {
        if mimeType.lowercased().hasPrefix("image/") { return true }
        let suffix = URL(fileURLWithPath: filename).pathExtension.lowercased()
        return ["jpg", "jpeg", "png", "gif", "heic", "webp"].contains(suffix)
    }

    /// The picture to show: the full file when it is here, and the preview
    /// until then.
    var displayData: Data? {
        data ?? thumbnailData
    }
}

/// An alert mirrored from the phone.
///
/// Named `PhoneNotification` and not `Notification`, because `Notification` is
/// a Foundation type and the app module would shadow it.
@Model
final class PhoneNotification {
    /// The phone's id for the alert.
    var notificationId: String
    /// The id of the phone the alert came from.
    var deviceId: String = ""
    /// The app the alert came from.
    var appName: String = ""
    /// The title of the alert.
    var title: String = ""
    /// The body of the alert.
    var text: String = ""
    /// The messages of the conversation the alert belongs to.
    ///
    /// The phone sends the last few messages with the alert. They are kept
    /// so the Mac can show the conversation the way the stock desktop client
    /// shows it, and so a code that is only in the conversation can still be
    /// copied.
    var conversation: [ConversationMessage] = []
    /// The name of the group the conversation belongs to.
    var groupName: String = ""
    /// When the alert arrived.
    var timestamp: Date = Date.now
    /// The actions the phone offers, in order.
    var actionTitles: [String] = []
    /// The id the phone uses for an inline reply, when it offers one.
    var replyId: String? = nil
    /// Whether the user has opened the Notifications page since this arrived.
    ///
    /// The default keeps notifications that were already in the store from
    /// becoming unread when the app is updated. A newly recorded alert sets
    /// this to false in its initializer.
    var isRead: Bool = true
    /// Whether the user has asked to see this alert's secret in full.
    ///
    /// The secrets in an alert are hidden by default. The user can show one
    /// alert in full, the way a phone shows it when the screen is unlocked.
    var isRevealed: Bool = false
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(notificationId: String, deviceId: String = "", appName: String = "", title: String = "", text: String = "") {
        self.notificationId = notificationId
        self.deviceId = deviceId
        self.appName = appName
        self.title = title
        self.text = text
        self.isRead = false
    }
}

/// A batch of messages the phone sent in one packet.
struct PhoneMessageBatch {
    /// The messages in the packet.
    var messages: [SmsMessage]
    /// The conversation the messages belong to, when the phone named it in
    /// the packet rather than in each message.
    var threadId: String

    init(messages: [SmsMessage], threadId: String = "") {
        self.messages = messages
        self.threadId = threadId
    }
}

/// An app on the phone that has sent an alert.
///
/// The settings screen lists these, so the user can stop one app from
/// reaching the Mac.
@Model
final class NotificationApp {
    /// The name the phone sends for the app.
    var appName: String
    /// The phone whose alerts this row controls.
    var deviceId: String = ""
    /// Whether the user has stopped this app.
    var isBlocked: Bool = false
    /// When the app last sent an alert.
    var lastSeen: Date = Date.now
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(appName: String, isBlocked: Bool = false, deviceId: String = "") {
        self.appName = appName
        self.isBlocked = isBlocked
        self.deviceId = deviceId
    }
}

/// A contact on the phone.
///
/// The phone keeps the contacts; the Mac keeps a copy so the list is there
/// without asking the phone for it every time.
@Model
final class Contact {
    /// The phone's id for the contact.
    var uid: String
    /// The phone this contact came from.
    var deviceId: String = ""
    /// The name the phone shows.
    var name: String = ""
    /// The first number the contact has.
    var number: String = ""
    /// Every number the contact has.
    ///
    /// A conversation can be with any of them, so they are all kept.
    var numbers: [String] = []
    /// When the contact last changed on the phone.
    ///
    /// The phone tells the time with every contact, so the card is only
    /// asked for again when the contact has changed.
    var timestamp: Int = 0
    /// A stable id for links, sync, and the agent CLI.
    var uidKey: UUID = UUID()

    init(
        uid: String,
        name: String = "",
        number: String = "",
        numbers: [String] = [],
        timestamp: Int = 0,
        deviceId: String = ""
    ) {
        self.uid = uid
        self.name = name
        self.number = number
        self.numbers = numbers.isEmpty ? (number.isEmpty ? [] : [number]) : numbers
        self.timestamp = timestamp
        self.deviceId = deviceId
    }
}

extension Contact {
    /// The contact as the search for a recipient looks at it.
    var entry: ContactEntry {
        ContactEntry(
            id: deviceId + "|" + uid,
            name: name,
            numbers: numbers.isEmpty ? [number] : numbers
        )
    }
}

/// One call the phone has reported.
///
/// The protocol has no packet for the phone's call log. The phone reports
/// calls as they happen, and this is what the Mac has seen.
@Model
final class CallRecord {
    /// The phone that reported the call.
    var deviceId: String = ""
    /// The number the call was with.
    var number: String = ""
    /// The name the phone shows for the number.
    var contactName: String = ""
    /// How the call went: `ringing`, `answered`, `missed` or `ended`.
    var kind: String = "missed"
    /// True while this is the call the phone is reporting now.
    ///
    /// The protocol has no call id. This lets the next event for the same
    /// number update this row, while a later call gets a new one.
    var isActive: Bool = false
    /// Whether the user has opened the Calls page since this call arrived.
    ///
    /// The default keeps historical calls from becoming unread when the app
    /// is updated. A newly reported call sets this to false in its
    /// initializer.
    var isRead: Bool = true
    /// When the call started.
    var date: Date = Date.now
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(
        number: String = "",
        contactName: String = "",
        kind: String = "missed",
        date: Date = Date.now,
        deviceId: String = ""
    ) {
        self.number = number
        self.contactName = contactName
        self.kind = kind
        self.date = date
        self.deviceId = deviceId
        self.isRead = false
    }

    /// The name to show: the contact name, or the number.
    var title: String {
        contactName.isEmpty ? number : contactName
    }
}

/// One thing that was on a clipboard, on either side.
@Model
final class ClipboardEntry {
    /// What kind of thing it is: `text` or `image`.
    var kind: String = "text"
    /// The text, for a text entry.
    var content: String = ""
    /// The phone it came from, when it came from a phone.
    var deviceId: String = ""
    /// Where it came from: `mac` or `phone`.
    var source: String = "mac"
    /// The picture, for an image entry.
    var imageData: Data?
    /// When it was copied.
    var timestamp: Date = Date.now
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(
        kind: String = "text",
        content: String = "",
        source: String = "mac",
        imageData: Data? = nil,
        deviceId: String = ""
    ) {
        self.kind = kind
        self.content = content
        self.source = source
        self.imageData = imageData
        self.deviceId = deviceId
    }

    /// True when this row holds the same thing as another row.
    ///
    /// The text is compared as it is. A picture is compared by its bytes,
    /// because the name of a picture is only there to name it, and it is
    /// different every time.
    func hasSameContent(as other: ClipboardEntry) -> Bool {
        guard kind == other.kind else { return false }
        switch kind {
        case "image":
            guard let imageData, let otherImage = other.imageData else { return false }
            return imageData == otherImage
        default:
            return content == other.content
        }
    }
}

/// A file moving to or from the phone.
@Model
final class Transfer {
    /// The phone's id for the transfer.
    var transferId: String
    /// The phone the transfer belongs to.
    var deviceId: String = ""
    /// Which way it goes: `toPhone` or `fromPhone`.
    var direction: String = "toPhone"
    /// The name of the file.
    var filename: String = ""
    /// How many bytes have gone out.
    var bytesSent: Int = 0
    /// How many bytes have come in.
    var bytesReceived: Int = 0
    /// Where the transfer stands: `pending`, `running`, `done` or `failed`.
    var state: String = "pending"
    /// How many bytes the file has, when the phone said.
    var totalBytes: Int = 0
    /// Why it failed, when it did.
    var errorMessage: String = ""
    /// When the transfer started.
    var timestamp: Date = Date.now
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(
        transferId: String,
        filename: String = "",
        direction: String = "toPhone",
        deviceId: String = ""
    ) {
        self.transferId = transferId
        self.filename = filename
        self.direction = direction
        self.deviceId = deviceId
    }
}

// MARK: - The sidebar

/// The pages in the sidebar. Snapshot mode walks through every case.
enum SidebarItem: String, CaseIterable, Identifiable {
    case dashboard, messages, calls, notifications, clipboard, files, phoneFiles, contacts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .messages: "Messages"
        case .calls: "Calls"
        case .notifications: "Notifications"
        case .clipboard: "Clipboard"
        case .files: "Files"
        case .phoneFiles: "Phone Files"
        case .contacts: "Contacts"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "gauge"
        case .messages: "bubble.left.and.bubble.right"
        case .calls: "phone.down"
        case .notifications: "bell"
        case .clipboard: "doc.on.clipboard"
        case .files: "folder"
        case .phoneFiles: "internaldrive"
        case .contacts: "person.crop.circle"
        }
    }
}

/// One place in the file browser: a folder on the phone.
struct PhoneFilePlace: Sendable, Identifiable, Equatable {
    /// The name to show.
    let name: String
    /// The path on the phone.
    let path: String

    var id: String { path }
}

// MARK: - Pairing

/// What the pairing sheet is showing.
struct PairingSheetState: Equatable, Identifiable {
    /// Where the pairing stands.
    enum Phase: Equatable {
        /// The phone asked to pair with this Mac. The user has to answer.
        case approvalRequired
        /// We asked the phone and are waiting for the phone's answer.
        case waiting
        /// The phone turned the request down.
        case rejected
        /// Something went wrong.
        case failed(String)
    }

    /// The phone's device id.
    let deviceId: String
    /// The name the phone shows.
    let name: String
    /// Where the pairing stands.
    var phase: Phase
    /// The trust epoch for this pairing attempt.
    ///
    /// A late answer from an earlier attempt for the same phone must not
    /// change the sheet that is open now.
    let trustEpoch: UUID?
    /// The code the two devices show while the user approves the pairing.
    ///
    /// The phone shows the same code, so the user can see that both screens
    /// carry the same thing. It is worked out from the two certificates and
    /// from the timestamp of the pairing request.
    var verificationKey: String?
    /// The fingerprint of the certificate the phone showed.
    ///
    /// This is the long form of the same information. It is shown so the
    /// user can tell two phones apart, and so a report about a pairing can
    /// name the certificate without guessing.
    var certificateFingerprint: String?

    init(
        deviceId: String,
        name: String,
        phase: Phase,
        trustEpoch: UUID? = nil,
        verificationKey: String? = nil,
        certificateFingerprint: String? = nil
    ) {
        self.deviceId = deviceId
        self.name = name
        self.phase = phase
        self.trustEpoch = trustEpoch
        self.verificationKey = verificationKey
        self.certificateFingerprint = certificateFingerprint
    }

    var id: String { deviceId }
}

// MARK: - The app model

/// The live state of a phone, as the connection manager reports it.
typealias LiveDevice = ConnectionManager.Device

/// App-wide state that menus, toolbars, and views share.
@Observable
final class AppModel {
    let container: ModelContainer
    var sidebar: SidebarItem? = .dashboard
    var selection: PersistentIdentifier?
    /// The phone used for new messages, clipboard sharing, and file transfers.
    ///
    /// The choice survives a restart. When that phone is removed, the first
    /// other paired phone takes its place.
    private(set) var selectedDeviceId: String? {
        didSet {
            guard Store.isOverridden == false else { return }
            UserDefaults.standard.set(selectedDeviceId, forKey: Self.selectedDeviceKey)
        }
    }
    /// Whether a new copy on the Mac is sent to the selected phone.
    ///
    /// This is off unless the user turns it on. Manual sending always works,
    /// including on Android releases that do not allow background clipboard
    /// observation.
    var sharesClipboardAutomatically: Bool {
        didSet {
            guard Store.isOverridden == false else { return }
            UserDefaults.standard.set(
                sharesClipboardAutomatically,
                forKey: Self.sharesClipboardAutomaticallyKey
            )
        }
    }
    /// The name this Mac shows on the phone.
    ///
    /// The name is announced in the clear to everyone on the network, so the
    /// user can give the Mac a name that does not say who owns it. The name
    /// of the Mac itself is the starting point, and the choice is kept
    /// between launches.
    var announcedDeviceName: String {
        didSet {
            guard Store.isOverridden == false else { return }
            UserDefaults.standard.set(
                announcedDeviceName,
                forKey: Self.announcedDeviceNameKey
            )
            // The manager is only there once the app has started looking for
            // phones, so the name is not pushed into a manager that does not
            // exist yet. The manager is told the name when it is made.
            if started {
                manager.updateDeviceName(announcedDeviceName)
            }
        }
    }
    /// Whether a phone may type on this Mac.
    ///
    /// The KDE Connect apps let the user turn the keyboard off and keep the
    /// pointer, so the two are separate here as well.
    var sendsRemoteKeystrokes: Bool {
        didSet {
            guard Store.isOverridden == false else { return }
            UserDefaults.standard.set(
                sendsRemoteKeystrokes,
                forKey: Self.sendsRemoteKeystrokesKey
            )
        }
    }
    /// The phones that may move the pointer and type on this Mac.
    ///
    /// The KDE Connect apps let the user turn the remote input of one phone
    /// off while the other phones keep theirs. A phone that is not in the
    /// list is allowed, because the list only holds the phones the user has
    /// turned off.
    private var remoteInputTurnedOff: Set<String> = []
    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    /// The phones we know about. The paired one comes first.
    private(set) var devices: [LiveDevice] = []
    /// The devices the user asked not to see in the device list.
    ///
    /// A device on the network cannot be removed from the network, so the
    /// app forgets it instead: it is not listed, and it is not written to
    /// the store. The name is kept, so old rows can still say which device
    /// they came from.
    ///
    /// A removed device is kept only while it is still on the network. One
    /// that has gone is forgotten for good, so this list does not fill up
    /// with devices that were here once.
    private(set) var ignoredDevices: [String: String] = [:]
    /// When each removed device was taken out of the list.
    ///
    /// The time tells the app how old a removal is. A removal that is old
    /// and whose device has not been seen since is a device that is gone.
    private var ignoredDeviceTimes: [String: Date] = [:]
    /// When the removed devices were last seen on the network.
    ///
    /// A sighting is the proof that a removed device is still there. It is
    /// about this run and is not kept on disk.
    private var removedSightings: [String: Date] = [:]
    /// True while the network is being searched for devices.
    private(set) var isScanning = false
    /// How much of the messages page the thread list takes.
    ///
    /// The list takes half of the page, so the two columns are the same
    /// width to begin with. The divider between them can be dragged, and
    /// the choice is kept, the way the width of a list in Mail is.
    var messagesListFraction: CGFloat = 0.5 {
        didSet {
            // Test and snapshot runs use their own store. They must not
            // change the preferences in the user's real app.
            guard Store.isOverridden == false else { return }
            UserDefaults.standard.set(
                messagesListFraction,
                forKey: Self.messagesListFractionKey
            )
        }
    }
    /// How much of the phone files page the places take.
    ///
    /// The places take half of the page, so the two columns are the same
    /// width to begin with. The divider between them can be dragged, and
    /// the choice is kept, the way the width of a list in Mail is.
    var phoneFilesPlacesFraction: CGFloat = 0.5 {
        didSet {
            // Test and snapshot runs use their own store. They must not
            // change the preferences in the user's real app.
            guard Store.isOverridden == false else { return }
            UserDefaults.standard.set(
                phoneFilesPlacesFraction,
                forKey: Self.phoneFilesPlacesFractionKey
            )
        }
    }
    /// True while the Find Phone sheet is open.
    var isFindPhonePresented = false
    /// True while the sheet that says what a device can do is open.
    var isDeviceFeaturesPresented = false
    /// The device that sheet is about.
    private(set) var deviceFeaturesDeviceId: String?
    /// True while the sheet for a new text is open. Snapshot mode uses it.
    var isComposePresented = false
    /// What macOS allows CKonnekt to show in Notification Center.
    private(set) var notificationPermission: NotificationPermission = .unknown
    /// The current quiet period for phone notifications.
    ///
    /// Alerts received during it are still recorded in CKonnekt, but they do
    /// not appear in Notification Center.
    private(set) var notificationSuppression: NotificationSuppression? {
        didSet { persistNotificationSuppression() }
    }
    /// Whether a likely verification code is copied without being asked for.
    ///
    /// This is off unless the user turns it on.
    var copiesVerificationCodesAutomatically: Bool {
        didSet {
            // Test and snapshot runs use their own store. They must not
            // change the preferences in the user's real app.
            guard Store.isOverridden == false else { return }
            UserDefaults.standard.set(
                copiesVerificationCodesAutomatically,
                forKey: Self.copyVerificationCodesKey
            )
        }
    }
    /// Whether the secrets in a phone's alerts are hidden.
    ///
    /// This is off by default, because that is what the stock clients do.
    /// The phone decides what to hide: Android keeps a code out of sight
    /// while the phone is locked, and the stock desktop client shows the
    /// text as it was received. The switch turns the Mac's own hiding on for
    /// anyone who wants it. A one-time code or a password in an alert is
    /// then shown as dots, so it cannot be read over a shoulder or from a
    /// lock screen. The code can still be copied, and one alert at a time
    /// can be shown in full.
    var hidesSensitiveContent: Bool = false {
        didSet {
            // Test and snapshot runs use their own store. They must not
            // change the preferences in the user's real app.
            guard Store.isOverridden == false else { return }
            UserDefaults.standard.set(
                hidesSensitiveContent,
                forKey: Self.hideSensitiveContentKey
            )
        }
    }
    /// The last verification code copied on this Mac.
    ///
    /// The self-test uses this to check both the manual and automatic paths.
    private(set) var lastCopiedVerificationCode: String?
    /// When the phone last sent a call event in this app session.
    ///
    /// The call history is kept across restarts, so the Calls page uses this
    /// to tell a saved earlier call from an event received right now.
    private(set) var lastCallEventReceivedAt: Date? = nil
    /// What the sheet for a new text starts with.
    ///
    /// The snapshot mode puts a name in here, so the sheet can be seen with
    /// its list of matches.
    var composePreset = ""
    /// The phone captured when the new-text sheet opened.
    ///
    /// The sheet keeps this phone even if the user selects another phone
    /// while it is open. The text therefore cannot drift to a phone whose
    /// contacts were never offered in the sheet.
    var composeDeviceId: String?
    /// What the message field of the sheet starts with.
    ///
    /// The snapshot mode puts a long text in here, so the sheet can be seen
    /// with more text than the field has room for.
    var composeTextPreset = ""
    /// The phone being paired with. Nil while the sheet lists phones.
    var pairing: PairingSheetState?
    /// Why the search for phones failed, when it did.
    private(set) var discoveryError: String?
    /// When the search for phones failed.
    ///
    /// A device that is seen after this time proves that the search works,
    /// so the failure is no longer news.
    @ObservationIgnored private var discoveryErrorAt: Date?
    /// The contacts of the phone, as the search for a recipient looks at them.
    ///
    /// The phone knows a thousand contacts and the sheet searches them on
    /// every keystroke, so they are kept in memory and read again when the
    /// phone sends new ones.
    @ObservationIgnored private var contactBook: [ContactEntry] = []
    /// True once the contacts have been read into memory.
    @ObservationIgnored private var contactBookLoaded = false
    /// Calls that ended in this app session and can still become missed.
    ///
    /// The phone sends the end of a ringing call and then the missed-call
    /// event. Only the call that ended just now may be turned into a missed
    /// call; an old row in the store must not change.
    @ObservationIgnored private var recentlyEndedCallIds: Set<UUID> = []
    /// When each phone alert was last received by this app.
    ///
    /// The store keeps the time the phone posted an alert. This separate time
    /// tells a fresh phone snapshot from rows left over from an earlier link.
    @ObservationIgnored private var notificationMirroredAt: [String: Date] = [:]
    /// The phone alerts a fresh snapshot did not carry.
    ///
    /// The phone answers a request with the alerts still in its shade. An
    /// alert that is missing from one answer may still be on the phone, so it
    /// is only marked the first time. An alert that is missing from two
    /// answers in a row is gone, and only then is it taken away.
    @ObservationIgnored private var notificationRetirementCandidates: Set<String> = []
    /// The attachments whose full file has already been asked for.
    @ObservationIgnored private var requestedAttachmentIds = Set<UUID>()
    /// Phone notifications that are waiting for their app icon.
    @ObservationIgnored private var pendingNotificationIcons: [String: PhoneAlert] = [:]
    /// The code automatically copied for each phone notification.
    @ObservationIgnored private var automaticallyCopiedNotificationCodes: [String: String] = [:]
    /// The task that ends a timed quiet period.
    @ObservationIgnored private var notificationSuppressionExpiryTask: Task<Void, Never>?
    /// The PNG icons the phone has sent, kept by their protocol hashes.
    @ObservationIgnored private let notificationIconCache: NotificationIconCache

    @ObservationIgnored private let certificateStore: CertificateStore
    /// A packet sender used by the in-app tests.
    ///
    /// The real app always uses the connection manager. The self-test can
    /// supply a deterministic sender, so it can prove both the successful
    /// and the failed delivery paths without a phone on the network.
    @ObservationIgnored private let packetSender: (@MainActor @Sendable (NetworkPacket, String) -> SendOutcome)?
    /// Shows the phone's alerts in Notification Center.
    @ObservationIgnored private let presenter = NotificationPresenter()
    /// Turns the phone's remote pointer and keyboard packets into macOS events.
    @ObservationIgnored private let remoteInput = MacRemoteInput()
    /// Sends the system media keys when the phone asks for them.
    @ObservationIgnored private let multimediaController = MacMultimediaController()
    /// Shows the pointer that the phone moves during a presentation.
    @ObservationIgnored private let presenterOverlay = PresenterOverlayController()
    /// The last keyboard-availability state told to the phones.
    ///
    /// Accessibility permission can change while the app is running, so the
    /// state is checked again when a remote request arrives.
    @ObservationIgnored private var advertisedRemoteKeyboardState = false
    /// The connection to the phones on the network.
    ///
    /// It is made on first use, so the closure that takes its events can
    /// reach back into the model.
    @ObservationIgnored private lazy var manager: ConnectionManager = {
        ConnectionManager(
            deviceName: announcedDeviceName,
            certificateStore: certificateStore,
            remoteKeyboardAvailable: { MacAccessibility.isTrusted }
        ) { [weak self] event in
            // The manager reports from its own threads. The app state belongs
            // to the main actor.
            Task { @MainActor in
                self?.handle(event)
            }
        }
    }()
    /// Every phone we know about, by device id. The live state wins.
    @ObservationIgnored private var known: [String: LiveDevice] = [:]
    @ObservationIgnored private var started = false
    /// The Mac clipboard, watched so a copy here reaches the phone.
    @ObservationIgnored private let pasteboard = NSPasteboard.general
    @ObservationIgnored private var clipboardSync = ClipboardSync()
    @ObservationIgnored private var clipboardTimer: Timer?
    @ObservationIgnored private var lastChangeCount = NSPasteboard.general.changeCount
    /// How often each phone may be located.
    @ObservationIgnored private var locatePolicies = LocatePolicyBook()

    init(
        container: ModelContainer,
        certificateStore: CertificateStore = .shared,
        notificationIconCache: NotificationIconCache? = nil,
        packetSender: (@MainActor @Sendable (NetworkPacket, String) -> SendOutcome)? = nil
    ) {
        self.container = container
        self.certificateStore = certificateStore
        self.notificationIconCache = notificationIconCache ?? Self.defaultNotificationIconCache()
        self.packetSender = packetSender
        self.copiesVerificationCodesAutomatically = Store.isOverridden
            ? false
            : UserDefaults.standard.bool(forKey: Self.copyVerificationCodesKey)
        // The secrets in an alert are shown as the phone sent them, unless
        // the user asks for them to be hidden.
        self.hidesSensitiveContent = Store.isOverridden
            ? false
            : (UserDefaults.standard.object(forKey: Self.hideSensitiveContentKey) == nil
                ? false
                : UserDefaults.standard.bool(forKey: Self.hideSensitiveContentKey))
        self.sharesClipboardAutomatically = Store.isOverridden
            ? false
            : UserDefaults.standard.bool(forKey: Self.sharesClipboardAutomaticallyKey)
        // The name this Mac shows on the phone. The name of the Mac is the
        // starting point; the user can give it another one in Settings.
        self.announcedDeviceName = Store.isOverridden
            ? AnnouncedName.defaultName()
            : (UserDefaults.standard.string(forKey: Self.announcedDeviceNameKey)
                .flatMap { AnnouncedName.sanitize($0).isEmpty ? nil : AnnouncedName.sanitize($0) }
                ?? AnnouncedName.defaultName())
        // A phone may type unless the user says otherwise, which is what the
        // KDE Connect apps do.
        self.sendsRemoteKeystrokes = Store.isOverridden
            ? true
            : (UserDefaults.standard.object(forKey: Self.sendsRemoteKeystrokesKey) == nil
                ? true
                : UserDefaults.standard.bool(forKey: Self.sendsRemoteKeystrokesKey))
        self.remoteInputTurnedOff = Store.isOverridden
            ? []
            : Set(UserDefaults.standard.stringArray(forKey: Self.remoteInputTurnedOffKey) ?? [])
        self.selectedDeviceId = Store.isOverridden
            ? nil
            : UserDefaults.standard.string(forKey: Self.selectedDeviceKey)
        self.ignoredDevices = Store.isOverridden
            ? [:]
            : Self.loadIgnoredDevices()
        self.ignoredDeviceTimes = Store.isOverridden
            ? [:]
            : Self.loadIgnoredDeviceTimes()
        // The thread list takes half of the messages page, unless the user
        // has dragged the divider and chosen otherwise.
        if Store.isOverridden {
            self.messagesListFraction = 0.5
        } else if let stored = UserDefaults.standard.object(
            forKey: Self.messagesListFractionKey
        ) as? Double {
            self.messagesListFraction = stored
        }
        // The places take half of the phone files page, unless the user has
        // dragged the divider and chosen otherwise.
        if Store.isOverridden {
            self.phoneFilesPlacesFraction = 0.5
        } else if let stored = UserDefaults.standard.object(
            forKey: Self.phoneFilesPlacesFractionKey
        ) as? Double {
            self.phoneFilesPlacesFraction = stored
        }
        self.notificationSuppression = Store.isOverridden
            ? nil
            : Self.loadNotificationSuppression()
        clipboardFreshness = Self.loadClipboardFreshness()
        advertisedRemoteKeyboardState = MacAccessibility.isTrusted
        // What the user does with a notification goes back to the phone that
        // raised it. A local notification id is not enough: two phones can
        // use the same id.
        presenter.onReply = { [weak self] deviceId, notificationId, text in
            guard let self,
                  let alert = self.alert(deviceId: deviceId, notificationId: notificationId)
            else { return }
            self.reply(to: alert, text: text)
        }
        presenter.onAction = { [weak self] deviceId, notificationId, title in
            guard let self,
                  let alert = self.alert(deviceId: deviceId, notificationId: notificationId)
            else { return }
            self.trigger(action: title, on: alert)
        }
        presenter.onDismiss = { [weak self] deviceId, notificationId in
            guard let self,
                  let alert = self.alert(deviceId: deviceId, notificationId: notificationId)
            else { return }
            self.clear(alert)
        }
        presenter.onOpen = { [weak self] _, _ in
            guard let self else { return }
            self.sidebar = .notifications
            self.selection = nil
        }
        presenter.onCopyCode = { [weak self] deviceId, _, code in
            self?.copyVerificationCode(code, from: deviceId)
        }
        presenter.onMuteRinger = { [weak self] deviceId in
            _ = self?.muteRinger(deviceId: deviceId)
        }
        // The menu bar is an AppKit status item, so it asks the model what
        // it should show and what it should do.
        MenuState.shared.snapshot = { [weak self] in self?.menuSnapshot() ?? MenuSnapshot() }
        MenuState.shared.sendFiles = { [weak self] files in self?.sendFiles(files) }
        MenuState.shared.sendClipboardTo = { [weak self] deviceId in
            self?.sendClipboardNow(to: deviceId)
        }
        MenuState.shared.sendFilesTo = { [weak self] deviceId, files in
            self?.sendFiles(files, to: deviceId)
        }
        MenuState.shared.locateDevice = { [weak self] deviceId in
            self?.locate(deviceId: deviceId)
        }
        MenuState.shared.pingDevice = { [weak self] deviceId in
            self?.ping(deviceId: deviceId)
        }
        MenuState.shared.reconnectDevice = { [weak self] deviceId in
            self?.reconnect(deviceId: deviceId)
        }
        MenuState.shared.openMessages = { [weak self] deviceId in
            self?.startMessage(from: deviceId)
        }
        MenuState.shared.useDevice = { [weak self] deviceId in
            self?.selectDevice(deviceId)
        }
        MenuState.shared.pairDevice = { [weak self] in
            self?.showFindPhone()
        }
        loadKnownDevices()
        adoptLegacyOwnershipIfUnambiguous()
        // The store can hold two rows for one number, from before the app
        // knew they were the same. They are put together.
        mergeDuplicateThreads()
        // The clipboard list can hold the same thing twice, from before the
        // app knew it. The older copies are taken away.
        tidyClipboardHistory()
        refreshContactsIfNeeded()
        // A text that was on its way when the app was closed may still have
        // reached Android. It becomes unconfirmed rather than failed when
        // the Mac clock says its confirmation window has passed.
        lookAfterTextsOnTheirWay()
        // A call cannot still be ringing after the app has restarted. The
        // phone will report the next call as a new one.
        retireInterruptedCalls()
        persistNotificationSuppression()
        scheduleNotificationSuppressionExpiry()
    }

    /// Whether macOS lets CKonnekt control the pointer and keyboard.
    var remoteControlsAccessibilityAllowed: Bool {
        MacAccessibility.isTrusted
    }

    /// Whether one phone may move the pointer and type on this Mac.
    ///
    /// Remote input is on unless the user has turned it off for that phone,
    /// which is the same rule the KDE Connect apps use: the plugin is on by
    /// default and the user can turn it off per device.
    func allowsRemoteInput(from deviceId: String) -> Bool {
        remoteInputTurnedOff.contains(deviceId) == false
    }

    /// Turns the remote input of one phone on or off.
    ///
    /// - Parameters:
    ///   - allowed: Whether the phone may move the pointer and type.
    ///   - deviceId: The phone the choice is about.
    func setRemoteInput(_ allowed: Bool, for deviceId: String) {
        if allowed {
            remoteInputTurnedOff.remove(deviceId)
        } else {
            remoteInputTurnedOff.insert(deviceId)
        }
        guard Store.isOverridden == false else { return }
        UserDefaults.standard.set(
            Array(remoteInputTurnedOff),
            forKey: Self.remoteInputTurnedOffKey
        )
    }

    /// The phones whose remote input is on, and the ones whose it is off.
    ///
    /// The settings list shows one row per paired phone.
    func remoteInputChoices() -> [(device: LiveDevice, allowed: Bool)] {
        devices
            .filter { $0.isPaired }
            .map { (device: $0, allowed: allowsRemoteInput(from: $0.id)) }
    }

    /// Shows the macOS Accessibility prompt for the phone's remote controls.
    func requestRemoteControlsAccess() {
        MacAccessibility.request()
        refreshRemoteControlsPermission()
    }

    /// Tells the phones when macOS Accessibility permission has changed.
    ///
    /// Android uses the keyboard-state packet to decide whether its remote
    /// keyboard is usable. The packet is sent again after the user returns
    /// from System Settings, so the phone does not stay stale.
    func refreshRemoteControlsPermission() {
        let isAvailable = MacAccessibility.isTrusted
        guard isAvailable != advertisedRemoteKeyboardState else { return }
        advertisedRemoteKeyboardState = isAvailable

        for device in devices where device.isPaired && device.status == .connected {
            manager.send(
                RemoteControlPackets.keyboardState(isAvailable: isAvailable),
                to: device.id
            )
        }
    }

    /// True when this build is signed only with an ad-hoc signature.
    ///
    /// macOS does not deliver the alerts of an ad-hoc app to Notification
    /// Center. Any certificate does: an Apple Development one for this Mac,
    /// a Developer ID one for an app that is shared, and the self-signed
    /// one made by `tools/make-self-signed-cert.sh`, which is trusted on
    /// this Mac only. The build writes the kind of signature into the app's
    /// Info.plist so the settings screen can explain the block instead of
    /// sending the user to a setting that is not there.
    var usesAdHocCodeSignature: Bool {
        Bundle.main.object(forInfoDictionaryKey: "CKonnektSigning") as? String == "adhoc"
    }

    /// Reads the current Notification Center permission.
    func refreshNotificationPermission() async {
        notificationPermission = await presenter.currentPermission()
    }

    /// Asks macOS for permission to show notifications.
    func requestNotificationPermission() async {
        notificationPermission = await presenter.requestPermission()
    }

    /// Opens the macOS Notifications settings.
    func openNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// The setting that asks for automatic verification-code copying.
    private static let copyVerificationCodesKey = "notifications.copyVerificationCodesAutomatically"
    /// The setting that asks for the secrets in an alert to be hidden.
    private static let hideSensitiveContentKey = "notifications.hideSensitiveContent"
    /// The setting that asks for automatic clipboard sharing.
    private static let sharesClipboardAutomaticallyKey = "clipboard.sharesAutomatically"
    /// The name this Mac shows on the phone.
    private static let announcedDeviceNameKey = "device.announcedName"
    /// Whether a phone may type on this Mac.
    private static let sendsRemoteKeystrokesKey = "remoteInput.sendsKeystrokes"
    /// The phones whose remote input the user has turned off.
    private static let remoteInputTurnedOffKey = "remoteInput.turnedOff"
    /// The phone used for new work when more than one phone is paired.
    private static let selectedDeviceKey = "devices.selectedDeviceId"
    /// How much of the messages page the thread list takes.
    private static let messagesListFractionKey = "messages.listFraction"
    /// How much of the phone files page the places take.
    private static let phoneFilesPlacesFractionKey = "phoneFiles.placesFraction"
    /// The devices the user asked not to see in the device list.
    private static let ignoredDevicesKey = "devices.ignored"
    /// When the devices the user asked not to see were taken out.
    private static let ignoredDeviceTimesKey = "devices.ignoredAt"
    /// The saved quiet period for phone notifications.
    private static let notificationSuppressionKey = "notifications.suppression"

    /// The quiet period currently chosen in Settings.
    var notificationSuppressionChoice: NotificationSuppression.Duration? {
        guard let notificationSuppression, notificationSuppression.isActive() else { return nil }
        return notificationSuppression.duration
    }

    /// True while phone notifications are being kept out of Notification Center.
    func notificationsAreSuppressed(at now: Date = Date()) -> Bool {
        notificationSuppression?.isActive(at: now) == true
    }

    /// Starts, changes, or ends a quiet period for phone notifications.
    func setNotificationSuppression(_ duration: NotificationSuppression.Duration?) {
        guard let duration else {
            notificationSuppressionExpiryTask?.cancel()
            notificationSuppressionExpiryTask = nil
            notificationSuppression = nil
            return
        }
        notificationSuppression = NotificationSuppression(duration: duration, startedAt: Date())
        scheduleNotificationSuppressionExpiry()
    }

    /// The icon cache folder used by this app session.
    private static func defaultNotificationIconCache() -> NotificationIconCache {
        let folder: URL
        if Store.isOverridden {
            folder = Store.url.deletingLastPathComponent()
                .appending(path: "CKonnekt-test-notification-icons", directoryHint: .isDirectory)
        } else {
            folder = Store.url.deletingLastPathComponent()
        }
        let cache = NotificationIconCache(
            directory: folder.appending(path: "NotificationIcons", directoryHint: .isDirectory)
        )
        // The icons are pictures of the phone's notifications, so the folder
        // is closed to the other accounts on this Mac even before the first
        // icon arrives.
        FilePrivacy.makePrivateDirectory(at: cache.directory)
        return cache
    }

    /// Reads the quiet period saved by an earlier app session.
    private static func loadNotificationSuppression() -> NotificationSuppression? {
        guard Store.isOverridden == false,
              let data = UserDefaults.standard.data(forKey: notificationSuppressionKey),
              let suppression = try? JSONDecoder().decode(NotificationSuppression.self, from: data)
        else { return nil }
        return suppression.isActive() ? suppression : nil
    }

    /// The file that keeps each phone's newest clipboard timestamp.
    ///
    /// It lives beside the app's store, so a test store keeps its own
    /// history and a real store keeps the history across app restarts.
    private static var clipboardFreshnessURL: URL {
        Store.url.deletingLastPathComponent()
            .appending(path: Store.url.lastPathComponent + ".clipboard-freshness.json")
    }

    /// Reads the phone clipboard timestamps saved by an earlier app session.
    private static func loadClipboardFreshness() -> ClipboardFreshness {
        guard let data = try? Data(contentsOf: clipboardFreshnessURL),
              let timestamps = try? JSONDecoder().decode([String: Date].self, from: data)
        else { return ClipboardFreshness() }
        return ClipboardFreshness(phoneTimestamps: timestamps)
    }

    /// Saves the phone clipboard timestamps.
    private func persistClipboardFreshness() {
        let timestamps = clipboardFreshness.phoneTimestamps
        guard let data = try? JSONEncoder().encode(timestamps) else { return }
        let url = Self.clipboardFreshnessURL
        // The file sits beside the store, in a folder that only the user can
        // enter, and it is closed to everyone else as well.
        try? FilePrivacy.writePrivate(data, to: url)
    }

    /// Saves the quiet period so it survives an app restart.
    private func persistNotificationSuppression() {
        guard Store.isOverridden == false else { return }
        guard let notificationSuppression,
              let data = try? JSONEncoder().encode(notificationSuppression)
        else {
            UserDefaults.standard.removeObject(forKey: Self.notificationSuppressionKey)
            return
        }
        UserDefaults.standard.set(data, forKey: Self.notificationSuppressionKey)
    }

    /// Ends a timed quiet period when its time is up.
    private func scheduleNotificationSuppressionExpiry() {
        notificationSuppressionExpiryTask?.cancel()
        notificationSuppressionExpiryTask = nil
        guard let suppression = notificationSuppression,
              let endsAt = suppression.endsAt
        else { return }
        let remaining = endsAt.timeIntervalSinceNow
        guard remaining > 0 else {
            notificationSuppression = nil
            return
        }
        let startedAt = suppression.startedAt
        notificationSuppressionExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard Task.isCancelled == false else { return }
            guard let self, self.notificationSuppression?.startedAt == startedAt else { return }
            self.notificationSuppression = nil
        }
    }

    /// The version of the card reader.
    ///
    /// The phone writes a name with letters outside plain ASCII
    /// quoted-printable. An older copy of the app kept those escapes as
    /// they came, so the names read as `=53=C3=B6`. When the reader changes,
    /// the contacts are asked for again and read the new way.
    private static let contactsReaderVersion = 4

    /// Throws away the contacts that were read the old way.
    ///
    /// The phone is asked for them again the next time the link comes up.
    private func refreshContactsIfNeeded() {
        let key = "contacts.readerVersion.\(Store.url.path)"
        guard UserDefaults.standard.integer(forKey: key) != Self.contactsReaderVersion else { return }
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Contact>())) ?? []
        for contact in stored { context.delete(contact) }
        try? context.save()
        UserDefaults.standard.set(Self.contactsReaderVersion, forKey: key)
        reloadContacts()
        DebugLog.write("[CKonnekt] the contacts are asked for again, to read their names the new way")
    }

    /// What the menu bar shows.
    ///
    /// The menu groups its commands by device, the way KDE Connect does, so
    /// every device gets a menu of the commands that act on it.
    func menuSnapshot() -> MenuSnapshot {
        var snapshot = MenuSnapshot()
        snapshot.clipboardHasContent = canSendClipboard
        // The count is what the device list would show: the devices the user
        // took out of the list are not counted, and neither are the ones
        // that have left the network.
        snapshot.discoveredDeviceCount = devices.filter {
            $0.isPaired == false && ignoredDevices[$0.id] == nil
        }.count
        snapshot.devices = pairedDevices.map { device in
            let kind = DeviceKind(rawType: device.type)
            return MenuDevice(
                id: device.id,
                name: deviceDisplayName(for: device.id),
                status: statusWord(for: device.status),
                batteryPercent: device.batteryPercent,
                isCharging: device.isCharging == true,
                // The device the commands act on is the chosen one, and the
                // first paired device when the user has not chosen yet. The
                // menu marks that one, and the keyboard shortcuts are
                // printed on it.
                isSelected: device.id == selectedDevice?.id,
                isConnected: device.status == .connected,
                // A computer has no ringer, so the menu does not offer to
                // locate it. A phone that is not connected is still
                // locate-able, so the command stays and is greyed out.
                hasRinger: kind.canBeLocated,
                canLocate: device.status == .connected && kind.canBeLocated,
                canSendClipboard: snapshot.clipboardHasContent && device.status == .connected,
                canReconnect: kind.action(for: device.status) == .reconnect
            )
        }
        return snapshot
    }

    /// The state of a device in one word, as the menu shows it.
    private func statusWord(for status: LiveDevice.Status) -> String {
        switch status {
        case .connected: "Connected"
        case .connecting, .discovered: "Connecting…"
        case .offline: "Offline"
        }
    }

    // MARK: - Lifecycle

    /// Starts the connection to the phones on the network.
    func start() {
        guard started == false else { return }
        // The self-test and the snapshots work on a store in /tmp and never
        // touch the network.
        guard SelfTest.requested == false, Snapshot.isRunning == false else { return }
        started = true
        Task { [weak self] in
            guard let self else { return }
            await manager.start()
            // The phones we know are reached at their last address, without
            // waiting for the search to find them again.
            self.rememberKnownAddresses()
        }
        startClipboardWatch()
        // The phone's alerts show up in Notification Center, so the app
        // needs permission for that. macOS asks once.
        Task { [weak self] in
            guard let self else { return }
            self.notificationPermission = await self.presenter.requestPermission()
        }
    }

    /// Stops the connection.
    func stop() {
        manager.stop()
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        started = false
    }

    /// Watches the Mac clipboard twice a second, so the page can show what is
    /// on it.
    ///
    /// The watch only watches. Nothing goes to the phone from here: the
    /// clipboard is sent when the user asks for it, so a password or a
    /// picture that is copied by accident never leaves the Mac.
    private func startClipboardWatch() {
        guard clipboardTimer == nil else { return }
        lastChangeCount = pasteboard.changeCount
        clipboardNow = ClipboardNow.read(pasteboard)
        // The pasteboard already had a value when the app started. Record it
        // with the Mac clock. This local timestamp is kept separate from the
        // timestamps used to judge phone clipboard updates.
        clipboardFreshness.recordLocalUpdate()
        clipboardTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.recordClipboardChange() }
        }
    }

    // MARK: - The phone on the dashboard

    /// Puts phones on the dashboard without a network.
    ///
    /// The sample data and the self-test use this, so the screens can be
    /// looked at without a phone on the network.
    func showSampleDevices(_ samples: [LiveDevice]) {
        for device in samples { known[device.id] = device }
        sortKnownDevices()
    }

    /// Puts files on the phone in the browser, without a phone.
    ///
    /// The sample data uses this, so the browser can be looked at without a
    /// phone to read.
    func showSamplePhoneFiles(places: [PhoneFilePlace], path: String, entries: [SftpEntry]) {
        filePlaces = places
        fileBrowserPath = path
        fileBrowserEntries = entries
    }

    /// Puts something on the Mac clipboard, without a copy on the pasteboard.
    ///
    /// The sample data uses this, so the Clipboard page can be looked at
    /// without changing what the user has copied.
    func showSampleClipboard(_ now: ClipboardNow) {
        clipboardNow = now
    }

    /// The paired phones, in the order the dashboard shows them.
    var pairedDevices: [LiveDevice] {
        devices.filter(\.isPaired)
    }

    /// The phone used for new work when more than one phone is paired.
    ///
    /// The choice survives a restart. An offline phone can stay selected, so
    /// the user can see which phone is unavailable and retry when it comes
    /// back.
    var selectedDevice: LiveDevice? {
        guard let selectedDeviceId else { return pairedDevices.first }
        return pairedDevices.first { $0.id == selectedDeviceId }
    }

    /// The phone the dashboard shows. New work always uses the explicitly
    /// selected paired phone; there is no hidden fallback to another phone.
    var primaryDevice: LiveDevice? {
        selectedDevice
    }

    /// Chooses the phone used for new clipboard sends, messages, and files.
    func selectDevice(_ deviceId: String) {
        guard pairedDevices.contains(where: { $0.id == deviceId }) else { return }
        selectedDeviceId = deviceId
        contactBookLoaded = false
        invalidatePhoneFileBrowser()
        // The Phone menu lives outside the model's observation. Keep its
        // target in step with the phone chosen here.
        MenuState.shared.update(paired: selectedDevice)
        requestConversations()
        requestContacts()
        requestPhoneFiles()
    }

    /// The name of a phone, when CKonnekt still knows it.
    ///
    /// Two phones may have the same name. In that case the label carries a
    /// short stable id suffix, so every owner shown in the interface is
    /// exact rather than merely plausible. Removed phones still count as
    /// peers because their old rows can remain visible. A phone the user
    /// took out of the list is known by the name it had then.
    func deviceName(for deviceId: String) -> String {
        guard deviceId.isEmpty == false else { return "" }
        let name = devices.first(where: { $0.id == deviceId })?.name
            ?? ignoredDevices[deviceId]
            ?? "Device"
        return DeviceRouting.ownerLabel(
            name: name,
            deviceId: deviceId,
            peers: devices.filter { $0.id != deviceId }.map {
                DeviceRouting.PhoneIdentity(name: $0.name, deviceId: $0.id)
            }
        )
    }

    /// The same owner label, for places that need a named target.
    func deviceDisplayName(for deviceId: String) -> String {
        deviceName(for: deviceId)
    }

    /// The name of a command that acts on one device.
    ///
    /// The command says which device it acts on, so a shortcut in the menu
    /// cannot be mistaken for one that acts on another device.
    func deviceCommand(_ verb: String) -> String {
        guard let device = selectedDevice else { return verb }
        return "\(verb) \(deviceDisplayName(for: device.id))"
    }

    // MARK: - Finding and pairing

    /// Opens the sheet that looks for phones.
    func showFindPhone() {
        pairing = nil
        isFindPhonePresented = true
        // The devices that were taken out and have left the network are
        // forgotten, so the panel shows the truth and not a list of ghosts.
        pruneRemovedDevices()
        // The sheet is opened to find a device, so the network is asked
        // right away.
        scanForDevices()
    }

    /// Opens the sheet that says what a device can do.
    ///
    /// It is the answer to KDE Connect's plugin page: what the phone has
    /// said that it has, and what to do when it does not.
    func showDeviceFeatures(for deviceId: String) {
        deviceFeaturesDeviceId = deviceId
        isDeviceFeaturesPresented = true
    }

    /// Closes the sheet that says what a device can do.
    func closeDeviceFeatures() {
        isDeviceFeaturesPresented = false
        deviceFeaturesDeviceId = nil
    }

    /// Looks for the devices on the network again.
    ///
    /// The browse is started afresh and the identity packet goes out at
    /// once, so the search asks the network a new question instead of
    /// waiting for the next announcement. The scan is over after a few
    /// seconds, and the devices that answered are in the list.
    func scanForDevices() {
        // The snapshot shows the panel at rest.
        guard Snapshot.isRunning == false else { return }
        isScanning = true
        // The scan asks the network again, so the failure of the last
        // search no longer stands while the new one runs.
        clearDiscoveryError()
        manager.scan()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self else { return }
            self.isScanning = false
            // The search has had its time. A device that was taken out and
            // did not answer is gone.
            self.pruneRemovedDevices()
        }
    }

    /// Forgets that the search for devices failed.
    ///
    /// The failure belongs to one search. The next search asks the network
    /// again, and a device that is seen again proves that the search works.
    private func clearDiscoveryError() {
        discoveryError = nil
        discoveryErrorAt = nil
    }

    /// Closes the sheet. A pairing that is still open is given up.
    func closeFindPhone() {
        if let pairing {
            manager.cancelPairing(with: pairing.deviceId)
        }
        pairing = nil
        isFindPhonePresented = false
    }

    /// Asks a phone to pair with this Mac.
    func pair(with device: LiveDevice) {
        // A phone that is already paired stays paired. Pairing another phone
        // must never disturb it.
        guard device.isPaired == false else { return }
        if let pairing, pairing.deviceId != device.id {
            manager.cancelPairing(with: pairing.deviceId)
        }
        manager.pair(with: device.id)
        pairing = PairingSheetState(
            deviceId: device.id,
            name: device.name,
            phase: .waiting,
            trustEpoch: manager.trustEpoch(for: device.id),
            verificationKey: manager.pairingVerificationKey(for: device.id),
            certificateFingerprint: manager.peerCertificateFingerprint(for: device.id)
        )
    }

    /// Asks the phone again after it turned the request down.
    func retryPairing() {
        guard let pairing else { return }
        manager.pair(with: pairing.deviceId)
        self.pairing = PairingSheetState(
            deviceId: pairing.deviceId,
            name: pairing.name,
            phase: .waiting,
            trustEpoch: manager.trustEpoch(for: pairing.deviceId),
            verificationKey: manager.pairingVerificationKey(for: pairing.deviceId),
            certificateFingerprint: manager.peerCertificateFingerprint(for: pairing.deviceId)
        )
    }

    /// Says yes to a phone that asked to pair with this Mac.
    func approvePairing() {
        guard let pairing else { return }
        manager.acceptPairing(with: pairing.deviceId)
    }

    /// Says no to a phone that asked to pair with this Mac.
    func declinePairing() {
        guard let pairing else { return }
        manager.cancelPairing(with: pairing.deviceId)
        self.pairing = nil
    }

    /// Forgets one phone, and stops trusting it.
    ///
    /// The other paired phones, their pinned certificates, and their stored
    /// conversations are left alone. The removed phone's history is kept so
    /// old rows can still say which phone they came from, but it leaves the
    /// paired-phone list.
    func unpair(deviceId: String) {
        manager.unpair(with: deviceId)
        revokeLocalTrust(for: deviceId, reason: "The phone was removed.")
    }

    /// Ends the app-side state for one phone's trust relationship.
    ///
    /// A local Remove Phone action and a phone that takes back its trust use
    /// this same scoped cleanup. Other phones and their rows are untouched.
    func revokeLocalTrust(for deviceId: String, reason: String) {
        // The removed phone's trust and clipboard history end together. Other
        // phones keep their own timestamps.
        clipboardFreshness.removePhone(deviceId)
        persistClipboardFreshness()
        lastTextFromPhoneByDevice.removeValue(forKey: deviceId)

        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Device>())) ?? []
        for record in stored where record.deviceId == deviceId {
            record.isReachable = false
        }
        // The network layer cancels the removed phone's payload sockets. The
        // rows end here as well, so no file is left looking as if it were
        // still running.
        let transfers = (try? context.fetch(FetchDescriptor<Transfer>())) ?? []
        for transfer in transfers where transfer.deviceId == deviceId {
            guard transfer.state == "running" || transfer.state == "pending" else { continue }
            transfer.state = "cancelled"
            transfer.errorMessage = reason
        }
        try? context.save()

        if var removed = known[deviceId] {
            removed.isPaired = false
            removed.status = .offline
            known[deviceId] = removed
        }
        if fileServerDeviceId == deviceId {
            invalidatePhoneFileBrowser()
        }
        let removedClipboardAttempts = pendingClipboardSends
            .filter { $0.value.deviceId == deviceId }
            .map(\.key)
        for id in removedClipboardAttempts {
            if activeClipboardSendId == id,
               let pending = pendingClipboardSends[id] {
                clipboardTargetDeviceId = pending.deviceId
                clipboardDeliveryKind = pending.deliveryKind
                clipboardDelivery = .failed(reason)
            }
            // The trust lifecycle has ended. A late completion from the old
            // payload socket must not revive this attempt if the same phone
            // is paired again later.
            pendingClipboardSends.removeValue(forKey: id)
        }
        pendingNotificationIcons = pendingNotificationIcons.filter { entry in
            !entry.key.hasPrefix(deviceId + "|")
        }
        if pairing?.deviceId == deviceId {
            pairing = nil
            isFindPhonePresented = false
        }
        if selectedDeviceId == deviceId {
            selectedDeviceId = nil
            invalidatePhoneFileBrowser()
        }
        sortKnownDevices()
    }

    /// Locates the phone, so it can be found in the room.
    ///
    /// The phone rings and shows its own Found it banner, and that banner is
    /// what silences it again.
    ///
    /// A second locate of the same phone within five seconds is ignored: the
    /// phone is already ringing, and the user is looking for it. Another
    /// phone has its own cooldown and can still be located.
    ///
    /// A device without a ringer is not located at all. A computer has
    /// nothing to ring, so the request would only be noise on the network.
    @discardableResult
    func locate(deviceId: String) -> Bool {
        if let device = devices.first(where: { $0.id == deviceId }) {
            let kind = DeviceKind(rawType: device.type)
            guard kind.canBeLocated else {
                DebugLog.write(
                    "[CKonnekt] \(deviceDisplayName(for: deviceId)) was not located: it is a \(kind.title.lowercased())"
                )
                return false
            }
        }
        guard locatePolicies.canLocate(deviceId: deviceId) else { return false }
        let outcome = sendPacket(NetworkPacket(type: .findMyPhone), to: deviceId)
        guard outcome.isSent else { return false }
        locatePolicies.recordLocate(deviceId: deviceId)
        return true
    }

    /// Pings a device, so the person holding it knows the Mac is there.
    ///
    /// The stock desktop client can do this, and the phone answers with a
    /// notification of its own.
    @discardableResult
    func ping(deviceId: String) -> Bool {
        let outcome = sendPacket(NetworkPacket(type: .ping), to: deviceId)
        guard outcome.isSent else { return false }
        DebugLog.write("[CKonnekt] the Mac pinged \(deviceDisplayName(for: deviceId))")
        return true
    }

    /// Tries a device again, now.
    ///
    /// The Mac does not keep trying a device it cannot reach, so this is the
    /// way back to one that is offline. It answers false when there is no
    /// address to try: the device is then heard again when it comes back on
    /// the network.
    @discardableResult
    func reconnect(deviceId: String) -> Bool {
        let started = manager.reconnect(deviceId: deviceId)
        if started == false {
            DebugLog.write(
                "[CKonnekt] \(deviceDisplayName(for: deviceId)) was not tried: it has no address yet"
            )
        }
        return started
    }

    // MARK: - Clipboard

    /// Sends one protocol packet and reports what really happened.
    ///
    /// The connection manager is the real sender. The self-test can replace
    /// it with a deterministic sender without changing the application path.
    private func sendPacket(_ packet: NetworkPacket, to deviceId: String) -> SendOutcome {
        if let packetSender {
            return packetSender(packet, deviceId)
        }
        return manager.send(packet, to: deviceId)
    }

    /// Sends one protocol packet and says nothing about what happened.
    ///
    /// Some packets are asked for again and again, and the answer to one of
    /// them is not worth a line in the log or a branch in the caller.
    private func sendPacketQuietly(_ packet: NetworkPacket, to deviceId: String) {
        _ = sendPacket(packet, to: deviceId)
    }

    /// What is on the Mac clipboard right now.
    ///
    /// The Clipboard page shows it, so the user can see what is waiting to
    /// be pasted on the phone before sending it.
    private(set) var clipboardNow = ClipboardNow()
    /// What happened to the last clipboard send.
    private(set) var clipboardDelivery: ClipboardDeliveryState = .idle
    /// The phone the last clipboard send was aimed at.
    private(set) var clipboardTargetDeviceId: String?
    /// How the last clipboard value is delivered to the phone.
    private(set) var clipboardDeliveryKind: ClipboardDeliveryKind = .text
    /// True when the last clipboard send did not leave the Mac.
    var clipboardDeliveryIsFailed: Bool {
        if case .failed = clipboardDelivery { return true }
        return false
    }
    /// The device named by the last clipboard attempt.
    var clipboardTargetName: String {
        guard let deviceId = clipboardTargetDeviceId, deviceId.isEmpty == false else {
            return "the selected device"
        }
        return deviceName(for: deviceId)
    }
    /// The truthful result of the last clipboard attempt.
    ///
    /// The Clipboard page and the Dashboard use the same words, so they can
    /// never disagree about what happened or which phone was targeted.
    var clipboardDeliveryDescription: String {
        let target = clipboardTargetName
        switch clipboardDelivery {
        case .idle:
            return "No clipboard has been sent from this app session."
        case .sending:
            switch clipboardDeliveryKind {
            case .text:
                return "Sending the clipboard text to \(target)..."
            case .imageClipboard:
                return "Sending the image clipboard to \(target)..."
            case .imageFile:
                return "Sending the image as a shared file to \(target)..."
            }
        case .sent:
            switch clipboardDeliveryKind {
            case .text:
                return "The clipboard text packet left this Mac for \(target). Android does not acknowledge clipboard packets."
            case .imageClipboard:
                return "The image clipboard payload left this Mac for \(target). Android does not acknowledge clipboard image packets."
            case .imageFile:
                return "The image file transfer left this Mac for \(target). Android receives clipboard images as a shared file, not as clipboard content."
            }
        case .failed(let reason):
            if clipboardTargetDeviceId?.isEmpty == false {
                return "Not sent to \(target): \(reason)"
            }
            return "Not sent: \(reason)"
        }
    }
    /// Clipboard attempts that can still finish or be retried.
    ///
    /// The attempt id keeps overlapping image transfers apart. The phone is
    /// part of every attempt, so changing the selected phone cannot redirect
    /// a retry.
    @ObservationIgnored private var pendingClipboardSends: [UUID: PendingClipboardSend] = [:]
    /// The attempt whose result the Clipboard page is showing.
    private(set) var activeClipboardSendId: UUID?

    /// The active clipboard attempt.
    private var pendingClipboardSend: PendingClipboardSend? {
        guard let activeClipboardSendId else { return nil }
        return pendingClipboardSends[activeClipboardSendId]
    }
    /// The last text that went to the phone, so the self-test can tell what
    /// was sent and what was not.
    private(set) var lastClipboardSent: String?
    /// The last text each phone sent, so a value from one phone is not
    /// mistaken for the same value from another phone.
    @ObservationIgnored private var lastTextFromPhoneByDevice: [String: String] = [:]
    /// The local and per-phone clipboard freshness clocks.
    ///
    /// The two clocks are kept apart. A phone timestamp is only compared
    /// with timestamps from the same phone; it is never compared with the
    /// Mac clock.
    @ObservationIgnored private var clipboardFreshness = ClipboardFreshness()
    /// The phone whose clipboard was last received.
    @ObservationIgnored private var lastClipboardDeviceId: String?

    /// Sends what is on the Mac clipboard now, when there is text or an image.
    ///
    /// The menu bar calls this, and so does the Clipboard page. It returns
    /// false when there is nothing to send or when the packet did not leave
    /// the Mac, so the action can say why. A device id aims the send at that
    /// device, the way the menu bar groups its commands by device.
    @discardableResult
    func sendClipboardNow(to deviceId: String? = nil) -> Bool {
        let target = deviceId ?? selectedDeviceId
        if let text = pasteboard.string(forType: .string), text.isEmpty == false {
            return sendClipboardText(text, to: target)
        }
        return sendClipboardImage(to: target)
    }

    /// Sends one entry of the clipboard history to the selected phone.
    ///
    /// The entry does not have to be on the Mac clipboard right now: it can
    /// be something that was copied an hour ago.
    @discardableResult
    func sendClipboardEntry(_ entry: ClipboardEntry) -> Bool {
        if entry.kind == "image", let data = entry.imageData {
            return sendImageToPhone(data, filename: entry.content, to: selectedDeviceId)
        }
        return sendClipboardText(entry.content, to: selectedDeviceId)
    }

    /// Sends the value that did not leave the Mac.
    ///
    /// The retry keeps the phone named by the first attempt. It never follows
    /// a later change of the selected phone.
    @discardableResult
    func retryClipboard() -> Bool {
        guard let pending = pendingClipboardSend else { return false }
        pendingClipboardSends.removeValue(forKey: pending.id)
        switch pending.payload {
        case .text(let text):
            return sendClipboardText(text, to: pending.deviceId)
        case .image(let data, let filename):
            return sendImageToPhone(data, filename: filename, to: pending.deviceId)
        }
    }

    /// True when the Mac clipboard has text or an image to send.
    var canSendClipboard: Bool {
        if let text = pasteboard.string(forType: .string), text.isEmpty == false { return true }
        return ClipboardImage.hasImage(pasteboard)
    }

    /// True when a failed clipboard send can be tried again.
    var clipboardCanRetry: Bool {
        guard clipboardDeliveryIsFailed else { return false }
        return pendingClipboardSend != nil
    }

    /// The device a clipboard retry is aimed at.
    var clipboardRetryTargetName: String {
        guard let deviceId = pendingClipboardSend?.deviceId else {
            return selectedDevice.map { deviceDisplayName(for: $0.id) } ?? "device"
        }
        return deviceName(for: deviceId)
    }

    /// Sends text to one phone.
    ///
    /// The explicit `kdeconnect.clipboard` packet works on vanilla Android
    /// and GrapheneOS without asking the phone to observe its clipboard.
    @discardableResult
    private func sendClipboardText(_ text: String, to deviceId: String?) -> Bool {
        guard text.isEmpty == false else { return false }
        let device = pairedDevices.first { $0.id == deviceId } ?? (deviceId == nil ? selectedDevice : nil)
        guard let device else {
            let reason = deviceId == nil
                ? (SendOutcome.noPhone.reason ?? "There is no device to send it to.")
                : "The device this clipboard was aimed at is no longer paired."
            return failClipboardSend(
                payload: .text(text),
                reason: reason,
                deviceId: deviceId,
                deliveryKind: .text
            )
        }

        let attempt = PendingClipboardSend(
            payload: .text(text),
            deviceId: device.id,
            deliveryKind: .text
        )
        pendingClipboardSends[attempt.id] = attempt
        activeClipboardSendId = attempt.id
        clipboardTargetDeviceId = device.id
        clipboardDeliveryKind = .text
        clipboardDelivery = .sending
        let outcome = sendPacket(ClipboardPackets.text(text), to: device.id)
        guard outcome.isSent else {
            return failClipboardSend(
                id: attempt.id,
                payload: .text(text),
                reason: outcome.reason ?? "The clipboard did not go out.",
                deviceId: device.id,
                deliveryKind: .text
            )
        }

        pendingClipboardSends.removeValue(forKey: attempt.id)
        lastClipboardSent = text
        clipboardDelivery = .sent
        return true
    }

    /// Sends the image on the Mac clipboard to the phone.
    ///
    /// The protocol has a packet for an image on the clipboard, and a phone
    /// that takes one gets it that way. The phone's own clipboard plugin
    /// takes text only, so the image goes to it as a shared file, which it
    /// can open and pass on.
    @discardableResult
    func sendClipboardImage(to deviceId: String? = nil) -> Bool {
        guard let data = ClipboardImage.pngData(from: pasteboard) else { return false }
        return sendImageToPhone(
            data,
            filename: ClipboardImage.filename(),
            to: deviceId ?? selectedDeviceId
        )
    }

    /// Sends a picture to one phone.
    ///
    /// An image is not called sent when its transfer is merely scheduled. The
    /// state becomes sent only when the payload transfer has finished.
    @discardableResult
    private func sendImageToPhone(
        _ data: Data,
        filename: String,
        to deviceId: String?
    ) -> Bool {
        let payload = ClipboardPayload.image(data: data, filename: filename)
        let device = pairedDevices.first { $0.id == deviceId } ?? (deviceId == nil ? selectedDevice : nil)
        guard let device else {
            let reason = deviceId == nil
                ? (SendOutcome.noPhone.reason ?? "There is no device to send it to.")
                : "The device this clipboard was aimed at is no longer paired."
            return failClipboardSend(
                payload: payload,
                reason: reason,
                deviceId: deviceId,
                deliveryKind: .imageFile
            )
        }

        let transferId = UUID().uuidString
        let deliveryKind: ClipboardDeliveryKind = manager.accepts(
            NetworkPacket.PacketType.clipboardFile.rawValue,
            from: device.id
        ) ? .imageClipboard : .imageFile
        let attemptID = registerClipboardImageAttempt(
            payload: payload,
            deviceId: device.id,
            transferId: transferId,
            deliveryKind: deliveryKind
        )

        // The picture moves in a payload transfer. Keeping its row on the
        // Files page gives the transfer the same phone ownership and progress
        // as every other file.
        let transfer = Transfer(
            transferId: transferId,
            filename: filename,
            direction: "toPhone",
            deviceId: device.id
        )
        transfer.state = "running"
        transfer.totalBytes = data.count
        container.mainContext.insert(transfer)
        try? container.mainContext.save()

        let outcome: SendOutcome
        if deliveryKind == .imageClipboard {
            outcome = manager.sendClipboardFile(
                data: data,
                filename: filename,
                transferId: transferId,
                to: device.id
            )
        } else {
            outcome = shareImageFile(
                data: data,
                filename: filename,
                transferId: transferId,
                to: device.id
            )
        }
        guard outcome.isSent else {
            let reason = outcome.reason ?? "The image did not go out."
            transfer.state = "failed"
            transfer.errorMessage = reason
            try? container.mainContext.save()
            return failClipboardSend(
                id: attemptID,
                payload: payload,
                reason: reason,
                deviceId: device.id,
                deliveryKind: deliveryKind
            )
        }

        return true
    }

    /// Records one image clipboard attempt and its exact transfer.
    ///
    /// The attempt id keeps overlapping image transfers apart. The phone is
    /// part of every attempt, so changing the selected phone cannot redirect
    /// a retry.
    @discardableResult
    func registerClipboardImageAttempt(
        payload: ClipboardPayload,
        deviceId: String,
        transferId: String,
        deliveryKind: ClipboardDeliveryKind
    ) -> UUID {
        let attempt = PendingClipboardSend(
            payload: payload,
            deviceId: deviceId,
            transferId: transferId,
            deliveryKind: deliveryKind
        )
        pendingClipboardSends[attempt.id] = attempt
        activeClipboardSendId = attempt.id
        clipboardTargetDeviceId = deviceId
        clipboardDeliveryKind = deliveryKind
        clipboardDelivery = .sending
        return attempt.id
    }

    /// Sends an image to the phone as a shared file.
    ///
    /// The file is written to the app's own temporary folder first, because
    /// the bytes go over the wire from there.
    private func shareImageFile(
        data: Data,
        filename: String,
        transferId: String,
        to deviceId: String
    ) -> SendOutcome {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: filename)
        guard (try? data.write(to: file)) != nil else {
            return .linkNotReady
        }
        return manager.sendFile(at: file, transferId: transferId, to: deviceId)
    }

    /// Records a clipboard send that did not happen and keeps it for retry.
    @discardableResult
    private func failClipboardSend(
        id: UUID? = nil,
        payload: ClipboardPayload,
        reason: String,
        deviceId: String?,
        deliveryKind: ClipboardDeliveryKind
    ) -> Bool {
        let attempt = PendingClipboardSend(
            id: id ?? UUID(),
            payload: payload,
            deviceId: deviceId,
            deliveryKind: deliveryKind
        )
        pendingClipboardSends[attempt.id] = attempt
        activeClipboardSendId = attempt.id
        clipboardTargetDeviceId = deviceId
        clipboardDeliveryKind = deliveryKind
        clipboardDelivery = .failed(reason)
        DebugLog.write("[CKonnekt] the clipboard did not go out: \(reason)")
        return false
    }

    /// Puts an image from the phone on the Mac clipboard.
    func applyClipboardImage(_ data: Data, name: String, from deviceId: String = "") {
        guard data.isEmpty == false else { return }
        pasteboard.clearContents()
        pasteboard.setData(data, forType: .png)
        clipboardSync.rememberWrite(changeCount: pasteboard.changeCount)
        lastChangeCount = pasteboard.changeCount
        clipboardFreshness.recordLocalUpdate()
        lastClipboardDeviceId = deviceId
        clipboardNow = ClipboardNow(text: "", image: data)
        keepClipboard(ClipboardEntry(
            kind: "image",
            content: name,
            source: "phone",
            imageData: data,
            deviceId: deviceId
        ))
    }

    /// Puts text from the phone on the Mac clipboard.
    ///
    /// A connect packet can carry the time the phone copied the value. That
    /// timestamp is compared only with earlier timestamps from the same
    /// phone. The explicit stock Android "Send clipboard" packet has no
    /// timestamp, so it is always applied.
    ///
    /// The text is not sent back to the phone. The app's own write is
    /// remembered, so automatic sharing cannot echo it straight back.
    func applyClipboard(
        from phone: String,
        from deviceId: String = "",
        updatedAt: Date? = nil
    ) {
        guard phone.isEmpty == false else { return }
        if let updatedAt,
           clipboardFreshness.accepts(phoneUpdatedAt: updatedAt, from: deviceId) == false {
            DebugLog.write("[CKonnekt] ignored a stale clipboard from the phone")
            return
        }
        pasteboard.clearContents()
        pasteboard.setString(phone, forType: .string)
        clipboardSync.rememberWrite(changeCount: pasteboard.changeCount)
        lastChangeCount = pasteboard.changeCount
        lastTextFromPhoneByDevice[deviceId] = phone
        if let updatedAt {
            clipboardFreshness.recordPhoneUpdate(updatedAt, from: deviceId)
            persistClipboardFreshness()
        }
        // The value kept for this Mac always has a Mac clock timestamp. A
        // phone's clock never becomes the Mac's local clipboard time.
        clipboardFreshness.recordLocalUpdate()
        lastClipboardDeviceId = deviceId
        clipboardNow = ClipboardNow(text: phone, image: nil)
        keepClipboard(ClipboardEntry(kind: "text", content: phone, source: "phone", deviceId: deviceId))
    }

    /// Puts a phone number on the Mac clipboard.
    func copyNumber(_ number: String) {
        guard number.isEmpty == false else { return }
        copyLocally(ClipboardEntry(kind: "text", content: number, source: "phone"))
    }

    /// Dials a number on the Mac.
    ///
    /// The protocol cannot make the phone place a call, so the call is
    /// placed by the Mac, with the system's own phone app. A Mac with no
    /// phone app copies the number instead, so the number is never lost.
    func call(_ number: String) {
        guard let url = DialAction.url(for: number) else { return }
        guard NSWorkspace.shared.urlForApplication(toOpen: url) != nil else {
            copyNumber(number)
            DebugLog.write("[CKonnekt] there is no phone app, so the number was copied")
            return
        }
        NSWorkspace.shared.open(url)
        DebugLog.write("[CKonnekt] calling \(DialAction.cleaned(number))")
    }

    /// Puts an entry back on the Mac clipboard.
    ///
    /// The write is remembered, so the watcher does not take it for a new
    /// copy.
    func copyLocally(_ entry: ClipboardEntry) {
        pasteboard.clearContents()
        if entry.kind == "image", let data = entry.imageData {
            pasteboard.setData(data, forType: .png)
            clipboardNow = ClipboardNow(text: "", image: data)
        } else {
            pasteboard.setString(entry.content, forType: .string)
            clipboardNow = ClipboardNow(text: entry.content, image: nil)
        }
        clipboardSync.rememberWrite(changeCount: pasteboard.changeCount)
        lastChangeCount = pasteboard.changeCount
        // A local write gets its own Mac-clock freshness time. It is never
        // compared with a phone's clipboard timestamp.
        clipboardFreshness.recordLocalUpdate()
    }

    /// Puts an entry at the top of the clipboard list, keeping the newest
    /// twenty.
    ///
    /// The same clip is one row. A screenshot that is copied twice, or a
    /// text that is written again and again, would otherwise fill the list
    /// with copies of itself. The newest row of a thing stays, and the
    /// older ones are taken away.
    func keepClipboard(_ entry: ClipboardEntry) {
        let context = container.mainContext
        context.insert(entry)
        tidyClipboardHistory()
    }

    /// Takes away the rows of the clipboard list that are not needed.
    ///
    /// A thing that is already in the list stays in it once: the newest row
    /// of it stays, and the older copies are taken away. The list keeps the
    /// newest twenty.
    func tidyClipboardHistory() {
        let context = container.mainContext
        let stored = (try? context.fetch(
            FetchDescriptor<ClipboardEntry>(
                sortBy: [SortDescriptor(\ClipboardEntry.timestamp, order: .reverse)]
            )
        )) ?? []
        var kept: [ClipboardEntry] = []
        for old in stored {
            if kept.contains(where: { $0.hasSameContent(as: old) }) {
                context.delete(old)
            } else {
                kept.append(old)
            }
        }
        for old in kept.dropFirst(20) { context.delete(old) }
        try? context.save()
    }

    /// Notices a change on the Mac clipboard and keeps it in the history.
    ///
    /// Automatic sharing is off by default. When the user turns it on, newly
    /// copied text goes to the selected phone. Manual Send stays available
    /// either way. Pictures are kept in the history but are never sent
    /// automatically, because the stock Android clipboard plugin accepts
    /// text rather than pictures.
    ///
    /// A change the app made itself, because the phone sent it, is not a new
    /// copy here: the phone's text is already in the history.
    func recordClipboardChange() {
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        clipboardSync.forgetIfStale(changeCount: count)
        guard clipboardSync.shouldSend(changeCount: count) else { return }
        clipboardNow = ClipboardNow.read(pasteboard)
        clipboardFreshness.recordLocalUpdate()
        if clipboardNow.hasText {
            keepClipboard(ClipboardEntry(kind: "text", content: clipboardNow.text, source: "mac"))
            if sharesClipboardAutomatically,
               let device = selectedDevice,
               device.status == .connected {
                sendClipboardText(clipboardNow.text, to: device.id)
            }
            return
        }
        // A picture with no text on it is an image to keep.
        guard let data = clipboardNow.image else { return }
        keepClipboard(ClipboardEntry(kind: "image", content: ClipboardImage.filename(), source: "mac", imageData: data))
    }

    /// Answers a desktop-style request for the Mac clipboard.
    ///
    /// Stock Android does not use this request path. Its explicit "Send
    /// clipboard" action sends the phone's value to the Mac, which is handled
    /// by `applyClipboard`. This method remains for KDE Connect desktop peers
    /// that ask for the Mac value.
    func answerClipboardRequest(from deviceId: String? = nil) {
        let target = deviceId ?? selectedDeviceId
        guard let text = pasteboard.string(forType: .string), text.isEmpty == false else {
            sendClipboardImage()
            return
        }
        guard text != lastTextFromPhoneByDevice[target ?? ""] else { return }
        sendClipboardText(text, to: target)
    }

    // MARK: - Texts

    /// The thread the user has open, so a new message there is not unread.
    var openThreadUid: UUID?

    /// The task that keeps asking the phone for the open conversation.
    ///
    /// It runs only while a text in that conversation is waiting for the
    /// phone's own copy of it.
    @ObservationIgnored private var conversationWatchTask: Task<Void, Never>?

    /// Asks the phone for its conversations.
    func requestConversations() {
        guard let device = selectedDevice else { return }
        manager.send(SmsRequests.conversations(), to: device.id)
    }

    /// Asks the phone for the messages in one conversation.
    func openConversation(_ thread: MessageThread) {
        openThreadUid = thread.uid
        markRead(thread)
        guard let device = device(for: thread) else { return }
        // A conversation the Mac started has no id on the phone yet, so there
        // is nothing to ask for yet. A conversation the phone knows by two
        // ids is asked for by both, so no message is left out.
        for id in thread.remoteThreadIds {
            sendPacketQuietly(SmsRequests.conversation(threadId: id), to: device.id)
        }
        keepAskingForTheConversation(thread, device: device)
    }

    /// Asks for the open conversation again while a text is waiting.
    ///
    /// The phone answers a request for a conversation with one packet, so
    /// asking a few times costs little. The text is confirmed by the first
    /// answer that carries it.
    ///
    /// The stock desktop client does the same with a timer that re-fetches
    /// the pending items, and it matters when the phone reconnects or an
    /// answer was lost. It is also the only way an older text finds its
    /// confirmation: the phone answers a request for all the conversations
    /// with the newest text of each one, so an older text only comes back
    /// when its own conversation is asked for.
    private func keepAskingForTheConversation(_ thread: MessageThread, device: LiveDevice) {
        conversationWatchTask?.cancel()
        let uid = thread.uid
        conversationWatchTask = Task { [weak self] in
            for _ in 0..<30 {
                try? await Task.sleep(for: .seconds(10))
                guard let self, Task.isCancelled == false else { return }
                guard self.openThreadUid == uid else { return }
                guard let open = self.conversations().first(where: { $0.uid == uid }) else { return }
                guard self.shouldAskForTheConversationAgain(open) else { return }
                for id in thread.remoteThreadIds {
                    self.sendPacketQuietly(SmsRequests.conversation(threadId: id), to: device.id)
                }
            }
        }
    }

    /// Whether the open conversation should be asked for again.
    ///
    /// The phone's own copy of a text can confirm a Mac attempt that is still
    /// on its way, so the conversation is asked for again while a text is
    /// on its way. A text the phone never answered is not asked for again
    /// and again: the phone has said everything it will say about it, and the
    /// stock desktop client does the same. Such a text is asked for once more
    /// when the phone comes back.
    func shouldAskForTheConversationAgain(_ thread: MessageThread) -> Bool {
        thread.messages.contains { SmsDelivery.isOnItsWay($0.deliveryState) }
    }

    /// The phone a conversation belongs to.
    ///
    /// A reply always goes back to the phone that supplied the conversation,
    /// even when another phone is selected for new work.
    private func device(for thread: MessageThread) -> LiveDevice? {
        guard thread.deviceId.isEmpty == false else { return nil }
        return devices.first(where: { $0.id == thread.deviceId })
    }

    /// Sends a text to the number the thread is with.
    ///
    /// The bubble is in the store before the packet goes out, so the message
    /// shows at once with a sending state. The phone's echo turns it into a
    /// sent message.
    ///
    /// A packet that never went out is called failed at once. A text the
    /// phone never echoes becomes unconfirmed after a short wait, because
    /// the missing confirmation does not prove that Android failed to send it.
    @discardableResult
    func sendText(_ text: String, to thread: MessageThread) -> Bool {
        guard SmsCompose.canSend(text) else { return false }
        guard thread.address.isEmpty == false else { return false }
        let body = SmsCompose.body(text)
        let message = Message(messageId: UUID().uuidString, body: body, isOutgoing: true)
        message.attemptedAt = Date.now
        message.deliveryState = SmsDelivery.queued.rawValue
        message.thread = thread
        message.isRead = true
        thread.snippet = body
        thread.lastMessageDate = Date.now

        let context = container.mainContext
        context.insert(message)
        try? context.save()

        putOnTheWire(message, to: thread, reason: .written)
        return true
    }

    /// Sends a text again from its existing bubble.
    ///
    /// The same `Message` row is reused. Its uid, place in the conversation,
    /// and attachments stay the same, so a retry never makes a duplicate
    /// bubble.
    ///
    /// Only the user asks for this. The app never sends a text that was on
    /// the wire again on its own, because such a text may have reached the
    /// phone.
    @discardableResult
    func retry(_ message: Message) -> Bool {
        guard message.isOutgoing else { return false }
        guard SmsDelivery.isRetryable(message.deliveryState) else { return false }
        guard let thread = message.thread else { return false }
        guard thread.address.isEmpty == false else { return false }
        let previousState = message.deliveryState
        let previousProviderID = message.phoneId
        message.deliveryState = SmsDelivery.queued.rawValue
        message.deliveryError = ""
        // The old provider record belongs to the old attempt. Keep its id so
        // a late echo can be recognized, but never let it change the new
        // attempt's status.
        message.retirePhoneID(previousProviderID)
        message.phoneId = ""
        if previousProviderID.isEmpty,
           previousState == SmsDelivery.unconfirmed.rawValue
            || previousState == SmsDelivery.androidSending.rawValue {
            // Android's echo has no request id. When the earlier attempt had
            // no provider id either, a matching record cannot be attributed
            // to one of the two attempts. Keep that uncertainty explicit so
            // a late echo cannot confirm the retry by accident.
            message.hasUnattributedProviderAttempt = true
        }
        message.providerDate = nil
        message.deliveryStartedAt = Date.now
        message.attemptedAt = Date.now
        // The new attempt has not been on the wire yet. The older attempt
        // may have reached the phone, but this one has not, so the text may
        // wait for the phone like any text that never left the Mac.
        message.wentToTheWire = false
        message.wentOnTheWireAt = nil
        // `date` stays where it was. The bubble keeps its uid, row, and
        // place in the conversation when it is sent again.
        try? container.mainContext.save()
        putOnTheWire(message, to: thread, reason: .sentAgain)
        return true
    }

    /// Puts a text on the wire and watches it until the phone answers.
    ///
    /// A text the phone is not ready for waits in the app instead of being
    /// lost. It goes out as soon as the link comes back.
    private func putOnTheWire(
        _ message: Message,
        to thread: MessageThread,
        reason: SessionLedger.Reason
    ) {
        guard let device = device(for: thread) else {
            let reason = thread.deviceId.isEmpty
                ? "This conversation does not belong to a paired phone yet."
                : SendOutcome.noPhone.reason
            callFailed(message, reason: reason)
            return
        }
        let outcome = sendPacket(
            SmsRequests.send(address: thread.address, body: message.body),
            to: device.id
        )
        switch outcome {
        case .sent:
            message.deliveryState = SmsDelivery.sending.rawValue
            message.deliveryError = ""
            message.deliveryStartedAt = Date.now
            // The packet left the Mac. The phone may or may not have it, and
            // its own rows are what say so.
            message.wentToTheWire = true
            message.wentOnTheWireAt = Date.now
            try? container.mainContext.save()
            // The ledger keeps the fact that this text went on the wire, and
            // why. It is what tells a send from the Mac apart from a send
            // from the phone.
            SessionLedger.shared.recordSend(
                messageUid: message.uid,
                threadUid: thread.uid,
                reason: reason
            )
            watch(message, after: SmsDelivery.timeout)
            // The phone says nothing about a text it was asked to send. The
            // only proof that it went out is the text in the phone's own
            // message database, and the phone sends that only when it is
            // asked. So the Mac asks for the conversation the text went to.
            askForTheEcho(of: message, thread: thread, device: device)
        case .linkNotReady:
            // The phone is away. The text waits for it.
            //
            // Only a text that never left the Mac waits here. A text that
            // was on the wire keeps its own state, because the phone may
            // have it, and the Mac never sends such a text again on its own.
            message.deliveryState = SmsDelivery.queued.rawValue
            message.deliveryError = SmsDelivery.queuedReason
            message.deliveryStartedAt = nil
            try? container.mainContext.save()
            DebugLog.write("[CKonnekt] the phone was away, so the text waits for it")
        case .noPhone, .notPaired, .notSupported:
            callFailed(message, reason: outcome.reason)
        }
    }

    /// Asks the phone for the conversation a text went to.
    ///
    /// The phone answers with the messages of that conversation, and the text
    /// the Mac sent is among them. That answer is what says the text went
    /// out. The stock desktop client gets the same answer from its timer,
    /// which asks for the conversation again and again.
    private func askForTheEcho(of message: Message, thread: MessageThread, device: LiveDevice) {
        let threadIds = thread.remoteThreadIds
        guard threadIds.isEmpty == false else {
            // The phone does not know the conversation yet, so the Mac asks
            // for all of them. The new conversation is among the answer.
            sendPacketQuietly(SmsRequests.conversations(), to: device.id)
            return
        }
        for id in threadIds {
            sendPacketQuietly(SmsRequests.conversation(threadId: id), to: device.id)
        }
        keepAskingForTheEcho(of: message, thread: thread, device: device)
    }

    /// Asks for the conversation again while the text is on its way.
    ///
    /// The phone answers a request for a conversation with one packet, so
    /// asking a few times costs little. The text is confirmed by the first
    /// answer that carries it.
    private func keepAskingForTheEcho(
        of message: Message,
        thread: MessageThread,
        device: LiveDevice
    ) {
        let id = message.uid
        Task { [weak self] in
            for _ in 0..<6 {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                guard self.hasNotBeenAnswered(id) else { return }
                let threadIds = thread.remoteThreadIds
                if threadIds.isEmpty {
                    self.sendPacketQuietly(SmsRequests.conversations(), to: device.id)
                } else {
                    for threadId in threadIds {
                        self.sendPacketQuietly(SmsRequests.conversation(threadId: threadId), to: device.id)
                    }
                }
            }
        }
    }

    /// True while the text has not been answered by the phone.
    private func hasNotBeenAnswered(_ id: UUID) -> Bool {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Message>())) ?? []
        guard let message = stored.first(where: { $0.uid == id }) else { return false }
        return SmsDelivery.isWaiting(message.deliveryState)
    }

    /// Sends the texts that waited for a phone that was away.
    ///
    /// The texts go out when the link comes back, so nothing the user wrote
    /// while the phone was away is lost.
    ///
    /// A text that was on the wire when the phone went away is not in this
    /// list. It may have reached the phone, so the Mac never sends it again
    /// on its own. It waits for the phone's own rows, which are the only
    /// proof that it arrived.
    func sendTextsThatWaited(deviceId: String) {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Message>())) ?? []
        let waiting = stored.filter {
            SmsDelivery.isQueued($0.deliveryState)
                && $0.wentToTheWire == false
                && $0.thread?.deviceId == deviceId
        }
        guard waiting.isEmpty == false else { return }
        for message in waiting {
            guard let thread = message.thread else { continue }
            DebugLog.write("[CKonnekt] sending a text that waited for the phone")
            putOnTheWire(message, to: thread, reason: .waitedForPhone)
        }
    }

    /// Asks the phone for the conversations that hold texts still waiting.
    ///
    /// The phone answers a request for all the conversations with the newest
    /// text of each one, so an older text only comes back when its own
    /// conversation is asked for. Without this, a text the phone did send
    /// stays "Android status unavailable" for good.
    ///
    /// This is the whole of the proof. The phone's own rows are what say that
    /// a text reached the phone, and the stock desktop client does the same
    /// when a device comes back: it re-fetches the pending items and waits
    /// for the rows. It never sends the text again.
    func askForTheTextsThatWaited(deviceId: String) {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let threads = stored.filter { thread in
            guard thread.deviceId == deviceId else { return false }
            return thread.messages.contains { message in
                guard message.isOutgoing else { return false }
                return SmsDelivery.isWaitingForThePhone(message.deliveryState)
            }
        }
        guard threads.isEmpty == false else { return }
        for thread in threads {
            let ids = thread.remoteThreadIds
            if ids.isEmpty {
                // The phone does not know the conversation yet, so the Mac
                // asks for all of them. The new conversation is among them.
                sendPacketQuietly(SmsRequests.conversations(), to: deviceId)
            } else {
                for id in ids {
                    sendPacketQuietly(SmsRequests.conversation(threadId: id), to: deviceId)
                }
            }
            DebugLog.write("[CKonnekt] asked the phone for a conversation with a text that is still waiting")
        }
    }

    /// Takes a text that is waiting for the phone out of the queue.
    ///
    /// The text is not sent. The bubble goes away, the way a message that
    /// was never sent goes away.
    func cancelWaitingText(_ message: Message) {
        guard SmsDelivery.isQueued(message.deliveryState) else { return }
        let context = container.mainContext
        context.delete(message)
        try? context.save()
        DebugLog.write("[CKonnekt] a text that waited for the phone was cancelled")
    }

    /// Calls a text failed, so the user sees that it did not go out.
    private func callFailed(_ message: Message, reason: String?) {
        message.deliveryState = SmsDelivery.failed.rawValue
        message.deliveryError = reason ?? "The text did not go out."
        message.deliveryStartedAt = nil
        try? container.mainContext.save()
        DebugLog.write("[CKonnekt] the text did not go out: \(reason ?? "unknown reason")")
    }

    /// Waits for the phone's echo of a text.
    ///
    /// The phone does not say that a text did not go out. A text that is not
    /// echoed in time is therefore called unconfirmed, and the user can send
    /// it again with the warning that it may still deliver.
    private func watch(_ message: Message, after seconds: TimeInterval) {
        let id = message.uid
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self else { return }
            self.expire(id)
        }
    }

    /// Stops waiting when Android has not reported a matching status in time.
    ///
    /// A missing Android status does not prove that the text failed. The
    /// state becomes `unconfirmed`, and the wording tells the user that
    /// sending it again can deliver it twice.
    private func expire(_ id: UUID) {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Message>())) ?? []
        guard let message = stored.first(where: { $0.uid == id }) else { return }
        guard let startedAt = message.deliveryStartedAt else {
            // Older rows have no local start time. Give them a full timeout
            // from now instead of mixing in Android's clock.
            message.deliveryStartedAt = Date.now
            try? context.save()
            watch(message, after: SmsDelivery.timeout)
            return
        }
        let state = SmsDelivery.state(
            now: message.deliveryState,
            waited: Date.now.timeIntervalSince(startedAt)
        )
        guard state != message.deliveryState else { return }
        message.deliveryState = state
        if state == SmsDelivery.unconfirmed.rawValue {
            message.deliveryError = SmsDelivery.unconfirmedReason
        }
        try? context.save()
        DebugLog.write("[CKonnekt] Android did not confirm the text in time")
    }

    /// Looks after the texts that were on their way.
    ///
    /// A text that is waiting for the phone stays waiting, even after a
    /// restart, and goes out when the phone is back. A text that was on the
    /// wire is called unconfirmed, not failed, when Android has not reported
    /// a matching provider status in time.
    func lookAfterTextsOnTheirWay() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Message>())) ?? []
        var changed = false
        for message in stored {
            if SmsDelivery.isQueued(message.deliveryState) {
                if message.wentToTheWire {
                    // An older version put a text that was on the wire back
                    // in the queue when the phone went away. The text was on
                    // the wire, so the phone may have it, and the Mac never
                    // sends such a text again on its own. The honest state is
                    // the one a text that got no answer has.
                    message.deliveryState = SmsDelivery.unconfirmed.rawValue
                    message.deliveryError = SmsDelivery.unconfirmedReason
                    changed = true
                    continue
                }
                // The text never left the Mac. It waits for the phone, and it
                // goes out when the phone is back.
                let reason = SmsDelivery.queuedReason
                if message.deliveryError != reason {
                    message.deliveryError = reason
                    changed = true
                }
                continue
            }
            guard SmsDelivery.isWaiting(message.deliveryState) else { continue }
            if message.deliveryStartedAt == nil {
                // A row from an older app version has no local timer. Start
                // one now rather than using Android's wall clock.
                message.deliveryStartedAt = Date.now
                changed = true
            }
            let waited = Date.now.timeIntervalSince(message.deliveryStartedAt ?? Date.now)
            let state = SmsDelivery.state(now: message.deliveryState, waited: waited)
            if state != message.deliveryState {
                message.deliveryState = state
                if state == SmsDelivery.unconfirmed.rawValue {
                    message.deliveryError = SmsDelivery.unconfirmedReason
                }
                changed = true
            }
            guard SmsDelivery.isWaiting(message.deliveryState) else { continue }
            watch(message, after: max(1, SmsDelivery.timeout - waited))
        }
        if changed { try? context.save() }
    }

    /// Marks everything in a conversation as read.
    func markRead(_ thread: MessageThread) {
        guard thread.unreadCount != 0 || thread.messages.contains(where: { $0.isRead == false })
        else { return }
        thread.unreadCount = 0
        for message in thread.messages where message.isRead == false {
            message.isRead = true
        }
        try? container.mainContext.save()
    }

    /// The conversation with a number on one phone, made when there is none
    /// yet.
    ///
    /// The compose sheet starts a conversation with a number the phone has
    /// never listed, so the thread has to exist before the first text. The
    /// phone id is part of the lookup, because two phones may know the same
    /// conversation under the same local id.
    func conversation(with address: String, deviceId: String) -> MessageThread {
        let number = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        if let found = stored.first(where: { thread in
            thread.deviceId == deviceId
                && (thread.address == number
                    || thread.threadId == number
                    || PhoneNumber.same(thread.address, number))
        }) {
            return found
        }
        let thread = MessageThread(threadId: number, address: number, deviceId: deviceId)
        context.insert(thread)
        try? context.save()
        return thread
    }

    /// The conversations, newest first.
    func conversations() -> [MessageThread] {
        (try? container.mainContext.fetch(
            FetchDescriptor<MessageThread>(
                sortBy: [SortDescriptor(\MessageThread.lastMessageDate, order: .reverse)]
            )
        )) ?? []
    }

    /// How many messages are unread, for the sidebar.
    var unreadTotal: Int {
        conversations().reduce(0) { $0 + $1.unreadCount }
    }

    /// Marks every conversation as read.
    ///
    /// Opening the Messages page is the user's acknowledgement of the
    /// message list. Individual conversations are still marked when they are
    /// opened directly.
    func markAllMessagesRead() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        var changed = false
        for thread in stored {
            let unreadMessages = thread.messages.filter { $0.isRead == false }
            guard thread.unreadCount != 0 || unreadMessages.isEmpty == false else { continue }
            thread.unreadCount = 0
            for message in unreadMessages { message.isRead = true }
            changed = true
        }
        if changed { try? context.save() }
    }

    /// Marks every reported call as read.
    func markCallsRead() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<CallRecord>())) ?? []
        let unread = stored.filter { $0.isRead == false }
        guard unread.isEmpty == false else { return }
        for call in unread { call.isRead = true }
        try? context.save()
    }

    /// Marks every mirrored notification as read.
    func markNotificationsRead() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let unread = stored.filter { $0.isRead == false }
        guard unread.isEmpty == false else { return }
        for alert in unread { alert.isRead = true }
        try? context.save()
    }

    /// The messages the phone sent that are not in the store yet.
    ///
    /// The phone answers a request for the conversations with one packet per
    /// conversation, so a refresh arrives as a burst of dozens of packets.
    /// The burst waits here for a moment and is then put in the store in one
    /// go, with one write, instead of one write per packet.
    @ObservationIgnored private var bufferedPhoneMessages: [PhoneMessageBatch] = []
    /// The task that puts the buffered messages in the store.
    @ObservationIgnored private var phoneMessageFlushTask: Task<Void, Never>?

    /// Puts a batch of messages the phone sent into the buffer.
    ///
    /// The wait is short, so a message the user is waiting for still shows
    /// up at once, while a burst of packets costs one write instead of
    /// dozens.
    private func bufferPhoneMessages(
        _ messages: [SmsMessage],
        threadId: String,
        deviceId: String
    ) {
        guard messages.isEmpty == false else { return }
        // The log says how many texts came in and how many of them are the
        // phone's own copies of a text it sent. It also names the
        // conversation they belong to, so a text that went missing can be
        // found. The texts themselves are never written to the log.
        let copies = messages.filter {
            $0.isOutgoing && $0.deliveryState == SmsDelivery.sent.rawValue
        }.count
        let different = Set(messages.map(\.id).filter { $0.isEmpty == false }).count
        let conversation = messages.first(where: { $0.threadId.isEmpty == false })?.threadId ?? threadId
        var line = "[CKonnekt] the phone sent \(messages.count) texts for the conversation \(conversation), \(copies) of them its own sent copies"
        if different != messages.count {
            line += ", \(different) of them different ones"
        }
        DebugLog.write(line)
        // The ledger keeps what the phone said it holds, so the report can
        // say whether the Mac holds every one of those rows.
        SessionLedger.shared.recordPhoneCount(
            conversation: conversation,
            deviceId: deviceId,
            texts: messages.count,
            sentCopies: copies
        )
        bufferedPhoneMessages.append(
            PhoneMessageBatch(messages: messages, threadId: threadId)
        )
        phoneMessageFlushTask?.cancel()
        phoneMessageFlushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard Task.isCancelled == false else { return }
            self?.flushPhoneMessages(deviceId: deviceId)
        }
    }

    /// Puts the buffered messages in the store.
    private func flushPhoneMessages(deviceId: String) {
        let batches = bufferedPhoneMessages
        bufferedPhoneMessages = []
        phoneMessageFlushTask = nil
        guard batches.isEmpty == false else { return }
        merge(batches, deviceId: deviceId)
    }

    /// Takes the messages the phone sent and puts them in the store.
    ///
    /// The phone sends the newest message of every conversation when the app
    /// asks for the conversations, so the list is built from the messages.
    /// A message the phone echoed back confirms the bubble the Mac drew when
    /// it sent, instead of adding a second one.
    ///
    /// The phone names a conversation by an id of its own, and the same
    /// conversation can have two ids, when the number is written in two
    /// ways. The conversation is found by the number as well, so one number
    /// is one row in the list.
    func merge(
        _ messages: [SmsMessage],
        threadId fallbackThreadId: String = "",
        deviceId: String = ""
    ) {
        merge(
            [PhoneMessageBatch(messages: messages, threadId: fallbackThreadId)],
            deviceId: deviceId
        )
    }

    /// Takes several batches of messages from the phone in one go.
    ///
    /// The phone answers a request for the conversations with one packet per
    /// conversation, so a refresh arrives as a burst of dozens of packets.
    /// The burst is put in the store in one go, with one write, instead of
    /// one write per packet.
    func merge(
        _ batches: [PhoneMessageBatch],
        deviceId: String = ""
    ) {
        let messages = batches.flatMap { batch in
            batch.messages.map { incoming in
                (incoming: incoming, remoteId: incoming.threadId.isEmpty ? batch.threadId : incoming.threadId)
            }
        }
        guard messages.isEmpty == false else { return }
        let context = container.mainContext
        var stored = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        // The rows the Mac already has from this phone. A row the phone sends
        // again is not new, even when it is the phone's own copy of a text
        // the Mac sent.
        var knownRows = Set<String>()
        for thread in stored where threadBelongsTo(thread, deviceId: deviceId) {
            for message in thread.messages where message.phoneId.isEmpty == false {
                knownRows.insert(message.phoneId)
            }
        }
        // The phone's own copies of texts it sent that the Mac has not seen
        // before, counted by what happened to them here. The texts are never
        // written to the log.
        var copiesMatched = 0
        var copiesAmbiguous = 0
        var copiesRetired = 0
        var copiesUnattributed = 0
        var copiesWithoutABubble = 0
        var copiesWithTheSameText = 0
        // The phone's own copies of texts the Mac sent, which joined the
        // bubble the Mac drew for them.
        var copiesJoined = 0
        // The rows the phone has that the Mac has never seen.
        var rowsNewToTheMac = 0
        var sentCopiesNewToTheMac = 0

        for (incoming, remoteId) in messages {
            guard remoteId.isEmpty == false else { continue }
            let isNew = incoming.id.isEmpty == false && knownRows.contains(incoming.id) == false
            if isNew {
                rowsNewToTheMac += 1
                if incoming.isOutgoing, incoming.deliveryState == SmsDelivery.sent.rawValue {
                    sentCopiesNewToTheMac += 1
                }
            }

            // The phone's own copy of a text the Mac sent.
            //
            // Android's provider writes such a row as an incoming message
            // when the network delivers the text back to the phone, which is
            // what happens in a conversation with the phone's own number. The
            // copy belongs to the bubble the Mac drew for that text, so the
            // conversation shows the text once, the way the stock desktop
            // client shows it.
            if incoming.isOutgoing == false {
                // A row the Mac already has was received when it was stored.
                // A row it has never seen was received now.
                let storedRow = stored
                    .flatMap(\.messages)
                    .first { $0.phoneId == incoming.id || $0.messageId == incoming.id }
                switch phoneCopy(
                    body: incoming.body,
                    address: incoming.address,
                    providerId: incoming.id,
                    arrivedAt: storedRow?.attemptedAt ?? Date.now,
                    deviceId: deviceId,
                    in: stored
                ) {
                case .none:
                    break
                case .ambiguous:
                    // Two identical texts from this phone are in their way at
                    // once, and nothing says which one the copy belongs to.
                    copiesAmbiguous += 1
                    DebugLog.write(
                        "[CKonnekt] ignored an ambiguous copy of a text from \(deviceId)"
                    )
                    continue
                case .current(let bubble):
                    copiesJoined += 1
                    joinPhoneCopy(
                        incoming,
                        remoteId: remoteId,
                        into: bubble,
                        context: context
                    )
                    continue
                }
            }

            // The phone's echo of a message the Mac sent: the bubble is
            // already there, waiting to be confirmed. The phone may know the
            // conversation by an id the Mac does not have yet, so the bubble
            // finds its conversation first.
            if incoming.isOutgoing {
                switch pendingMessage(
                    body: incoming.body,
                    address: incoming.address,
                    deviceId: deviceId,
                    incomingId: incoming.id,
                    in: stored
                ) {
                case .none:
                    // This provider record does not belong to a local
                    // attempt. It can still be a message the phone sent on
                    // its own, so it is stored on its own below.
                    // The log says when a text the phone sent has the same
                    // text as a bubble that is still waiting, because that
                    // is a match that went wrong. The text itself is never
                    // written to the log.
                    let sameTextWaits = stored.contains { thread in
                        thread.messages.contains { message in
                            message.isOutgoing
                                && message.body == incoming.body
                                && SmsDelivery.mayStillBeConfirmed(message.deliveryState)
                        }
                    }
                    if sameTextWaits {
                        copiesWithTheSameText += 1
                        DebugLog.write(
                            "[CKonnekt] a sent text from the phone does not match the bubble with the same text"
                        )
                    } else if isNew {
                        copiesWithoutABubble += 1
                    }
                    break
                case .ambiguous:
                    // Two identical texts from this phone are in their way at
                    // once, and Android did not give us an id that names one
                    // of them. Guessing would put one phone's provider status
                    // on the other text.
                    copiesAmbiguous += 1
                    DebugLog.write(
                        "[CKonnekt] ignored an ambiguous SMS provider echo from \(deviceId)"
                    )
                    continue
                case .retired:
                    // This id belongs to an older attempt of a bubble that was
                    // sent again. It must not overwrite the new attempt.
                    copiesRetired += 1
                    continue
                case .unattributed(let pending):
                    // The earlier attempt never had a provider id, and
                    // Android's echo does not carry a request id. The record
                    // therefore cannot be assigned to the old attempt or the
                    // repeated one. Keep one bubble, but do not turn an
                    // uncertain record into a sent confirmation.
                    copiesUnattributed += 1
                    pending.deliveryState = SmsDelivery.unconfirmed.rawValue
                    pending.deliveryError = SmsDelivery.unattributedProviderReason
                    pending.deliveryStartedAt = nil
                    pending.retirePhoneID(incoming.id)
                    if let thread = pending.thread {
                        thread.remember(phoneThreadId: remoteId)
                        if incoming.address.isEmpty == false {
                            thread.address = PhoneNumber.preferred(thread.address, incoming.address)
                        }
                    }
                    continue
                case .current(let pending):
                    // The phone's own account of the text: sent, still going,
                    // queued, or failed. Only Android type 2 is a sent
                    // confirmation.
                    copiesMatched += 1
                    let echoedState = incoming.deliveryState
                    pending.deliveryState = echoedState ?? SmsDelivery.sending.rawValue
                    pending.retirePhoneID(pending.phoneId)
                    pending.phoneId = incoming.id
                    pending.providerDate = incoming.date ?? pending.providerDate
                    // Android's date is provider metadata. The local attempt
                    // clock and the bubble's place never move.
                    pending.deliveryStartedAt = pending.deliveryState == SmsDelivery.sending.rawValue
                        ? Date.now
                        : nil
                    if echoedState == SmsDelivery.androidFailed.rawValue {
                        pending.deliveryError = "Android reported that this text failed."
                    } else if echoedState != SmsDelivery.sending.rawValue {
                        pending.deliveryError = ""
                    }
                    if let thread = pending.thread {
                        thread.remember(phoneThreadId: remoteId)
                        if incoming.address.isEmpty == false {
                            thread.address = PhoneNumber.preferred(thread.address, incoming.address)
                        }
                    }
                    if pending.deliveryState == SmsDelivery.sending.rawValue {
                        watch(pending, after: SmsDelivery.timeout)
                    }
                    continue
                }
            }

            let thread: MessageThread
            if let found = stored.first(where: { thread in
                guard threadBelongsTo(thread, deviceId: deviceId) else { return false }
                guard thread.phoneThreadIds.contains(remoteId) || thread.threadId == remoteId else {
                    return false
                }
                // A provider record names a number too. When both numbers
                // are known and disagree, the record is not about this
                // conversation, even if the phone reused its thread id.
                return incoming.address.isEmpty
                    || thread.address.isEmpty
                    || PhoneNumber.same(thread.address, incoming.address)
            }) {
                thread = found
            } else if incoming.address.isEmpty == false,
                      let found = stored.first(where: { thread in
                          threadBelongsTo(thread, deviceId: deviceId)
                              && PhoneNumber.same(thread.address, incoming.address)
                      }) {
                // The phone knows the conversation by another number, written
                // in another way. It is the same conversation.
                thread = found
            } else {
                thread = MessageThread(
                    threadId: remoteId,
                    address: incoming.address,
                    deviceId: deviceId
                )
                // The conversation is as old as its newest message, not as
                // old as the moment the app made the row.
                thread.lastMessageDate = incoming.date ?? Date.now
                context.insert(thread)
                stored.append(thread)
            }
            thread.remember(phoneThreadId: remoteId)
            if incoming.address.isEmpty == false {
                thread.address = PhoneNumber.preferred(thread.address, incoming.address)
            }
            if thread.contactName.isEmpty, incoming.address.isEmpty == false {
                thread.contactName = contactName(for: incoming.address, deviceId: thread.deviceId)
            }

            let messageDate = incoming.date ?? Date.now

            // The list previews the newest message of the conversation. This
            // runs for a message the store already has too, so a row that was
            // made before the phone said anything gets its preview too.
            if thread.snippet.isEmpty || thread.lastMessageDate <= messageDate {
                thread.lastMessageDate = messageDate
                thread.snippet = SmsPreview.preview(messagePreview(incoming), lines: 1)
            }

            let existing = thread.messages.first {
                $0.messageId == incoming.id || ($0.phoneId.isEmpty == false && $0.phoneId == incoming.id)
            }
            if let existing {
                existing.body = incoming.body
                if existing.isOutgoing {
                    // Android's wall clock is provider metadata. It never
                    // moves the Mac's bubble or its local attempt order.
                    existing.providerDate = incoming.date ?? existing.providerDate
                } else {
                    existing.date = messageDate
                }
                existing.deliveryState = storedDeliveryState(for: incoming)
                existing.phoneId = incoming.id
                if incoming.isRead { existing.isRead = true }
                mergeAttachments(incoming.attachments, into: existing)
                continue
            }

            let message = Message(
                messageId: incoming.id,
                body: incoming.body,
                date: messageDate,
                isOutgoing: incoming.isOutgoing
            )
            // Android's wall clock is kept for display, but it is never used
            // to order local attempts. A message received now is ordered by
            // the Mac's own receipt clock.
            message.attemptedAt = Date.now
            message.deliveryState = storedDeliveryState(for: incoming)
            message.isRead = incoming.isRead
            message.subscriptionId = incoming.subscriptionId
            message.phoneId = incoming.id
            message.thread = thread
            context.insert(message)
            mergeAttachments(incoming.attachments, into: message)

            if incoming.isOutgoing == false, incoming.isRead == false,
               openThreadUid != thread.uid {
                thread.unreadCount += 1
            }
        }
        try? context.save()
        if rowsNewToTheMac > 0 {
            // The rows the phone has that the Mac has never seen. The counts
            // say how many; the texts are never written to the log.
            DebugLog.write(
                "[CKonnekt] \(rowsNewToTheMac) of the phone's texts are new to the Mac, \(sentCopiesNewToTheMac) of them its own sent copies"
            )
        }
        if copiesAmbiguous + copiesRetired + copiesUnattributed
            + copiesWithTheSameText + copiesWithoutABubble > 0 {
            // What became of the phone's own copies of texts it sent. The
            // texts are never written to the log.
            DebugLog.write(
                "[CKonnekt] of the phone's own copies, \(copiesMatched) matched a bubble, \(copiesAmbiguous) could not be told apart, \(copiesRetired) belonged to an older attempt, \(copiesUnattributed) to an attempt before it, \(copiesWithTheSameText) had the same text as a bubble that is still waiting, \(copiesWithoutABubble) matched no bubble"
            )
        }
        if copiesJoined > 0 {
            // The phone's own copies of the texts the Mac sent, which joined
            // the bubble the Mac drew for them. The texts are never written
            // to the log.
            DebugLog.write(
                "[CKonnekt] \(copiesJoined) of the phone's copies of the Mac's texts joined their bubbles"
            )
        }
        // One number is one row in the list, even when the phone knows it
        // by two ids.
        mergeDuplicateThreads()
    }

    /// The state stored for a message that came from Android.
    ///
    /// Android's sent type is the only proof that a text was sent. A draft
    /// stays a draft. A received message has no outgoing delivery to report,
    /// so it is stored without one.
    private func storedDeliveryState(for incoming: SmsMessage) -> String {
        guard incoming.isOutgoing else { return "" }
        return incoming.deliveryState ?? SmsDelivery.draft.rawValue
    }

    /// What the conversation list shows for a message.
    ///
    /// A picture can arrive without any words, so the row says what the
    /// message holds instead of showing an empty preview.
    private func messagePreview(_ message: SmsMessage) -> String {
        if message.body.isEmpty == false { return message.body }
        let hasImage = message.attachments.contains { attachment in
            if attachment.mimeType.lowercased().hasPrefix("image/") { return true }
            let suffix = URL(fileURLWithPath: attachment.uniqueIdentifier).pathExtension.lowercased()
            return ["jpg", "jpeg", "png", "gif", "heic", "webp"].contains(suffix)
        }
        if hasImage { return "Image" }
        if message.attachments.isEmpty == false { return "Attachment" }
        return ""
    }

    /// Puts the files attached to a phone message in the store.
    ///
    /// The preview comes with the message. The full file is asked for
    /// separately, because it is still in the phone's message database.
    private func mergeAttachments(_ incoming: [SmsAttachment], into message: Message) {
        guard incoming.isEmpty == false else { return }
        let context = container.mainContext

        for descriptor in incoming {
            let identifier = descriptor.uniqueIdentifier
            guard identifier.isEmpty == false else { continue }
            let thumbnail = descriptor.encodedThumbnail.flatMap {
                Data(base64Encoded: $0, options: .ignoreUnknownCharacters)
            }
            let attachment: MessageAttachment
            if let existing = message.attachments.first(where: {
                $0.uniqueIdentifier == identifier
            }) {
                attachment = existing
                attachment.partId = descriptor.partId
                if descriptor.mimeType.isEmpty == false { attachment.mimeType = descriptor.mimeType }
                if existing.filename.isEmpty { attachment.filename = identifier }
                if existing.thumbnailData == nil, thumbnail != nil {
                    attachment.thumbnailData = thumbnail
                }
            } else {
                attachment = MessageAttachment(
                    uniqueIdentifier: identifier,
                    partId: descriptor.partId,
                    mimeType: descriptor.mimeType,
                    filename: identifier,
                    thumbnailData: thumbnail
                )
                attachment.message = message
                context.insert(attachment)
            }
            requestFullAttachment(attachment)
        }
    }

    /// Asks the phone for the full picture attached to a message.
    private func requestFullAttachment(_ attachment: MessageAttachment) {
        guard attachment.isImage else { return }
        guard attachment.data == nil else { return }
        guard attachment.partId >= 0 else { return }
        guard requestedAttachmentIds.contains(attachment.uid) == false else { return }
        let thread = attachment.message?.thread
        // The attachment id belongs to one phone. An ownerless legacy row
        // must not borrow the currently selected phone's id.
        guard let device = thread.flatMap({ device(for: $0) }) else { return }

        let packet = SmsRequests.attachment(
            partId: attachment.partId,
            uniqueIdentifier: attachment.uniqueIdentifier
        )
        let outcome = sendPacket(packet, to: device.id)
        if outcome.isSent {
            requestedAttachmentIds.insert(attachment.uid)
        }
    }

    /// Puts the full picture the phone sent into its attachment.
    func applySmsAttachment(
        uniqueIdentifier: String,
        data: Data,
        deviceId: String = ""
    ) {
        guard uniqueIdentifier.isEmpty == false, data.isEmpty == false else { return }
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageAttachment>())) ?? []
        guard let attachment = stored.first(where: { attachment in
            guard attachment.data == nil else { return false }
            guard attachment.uniqueIdentifier == uniqueIdentifier
                || attachment.filename == uniqueIdentifier else { return false }
            guard deviceId.isEmpty == false else { return true }
            guard let thread = attachment.message?.thread else { return false }
            return threadBelongsTo(thread, deviceId: deviceId)
        }) else { return }
        attachment.data = data
        try? context.save()
        requestedAttachmentIds.remove(attachment.uid)
    }

    /// True when a conversation may belong to the phone that sent a message.
    ///
    /// A conversation from an older CKonnekt has no phone id. The first
    /// phone that names that conversation adopts it.
    private func threadBelongsTo(_ thread: MessageThread, deviceId: String) -> Bool {
        DeviceRouting.recordBelongs(
            storedDeviceID: thread.deviceId,
            incomingDeviceID: deviceId
        )
    }

    /// How a phone's provider echo matches a bubble made on the Mac.
    private enum PendingMessageMatch {
        /// No local bubble owns this echo.
        case none
        /// The echo names the current attempt of this bubble.
        case current(Message)
        /// The echo names an older attempt that was sent again.
        case retired
        /// The echo matches a retry whose earlier attempt had no provider id.
        ///
        /// Android's echo cannot say which of the two attempts it belongs to.
        case unattributed(Message)
        /// More than one identical bubble could own the echo.
        case ambiguous
    }

    /// The bubble the Mac drew for a message that is on its way to the phone.
    ///
    /// The pure matching rule lives in CKonnektKit, where it is covered by
    /// unit tests. This adapter keeps the app's message rows and maps the
    /// matched row back to the bubble the user sees.
    private func pendingMessage(
        body: String,
        address: String,
        deviceId: String,
        incomingId: String,
        in threads: [MessageThread]
    ) -> PendingMessageMatch {
        let attempts = threads.flatMap { thread -> [SmsProviderAttempt] in
            guard threadBelongsTo(thread, deviceId: deviceId) else { return [] }
            return thread.messages.compactMap { message -> SmsProviderAttempt? in
                guard message.isOutgoing else { return nil }
                return SmsProviderAttempt(
                    id: message.uid,
                    body: message.body,
                    address: thread.address,
                    deliveryState: message.deliveryState,
                    providerId: message.phoneId,
                    retiredProviderIds: message.retiredPhoneIds,
                    hasUnattributedProviderAttempt: message.hasUnattributedProviderAttempt,
                    attemptedAt: message.attemptedAt
                )
            }
        }

        let match = SmsProviderEchoMatcher.match(
            echoBody: body,
            echoAddress: address,
            providerId: incomingId,
            attempts: attempts
        )
        switch match {
        case .none:
            return .none
        case .retired:
            return .retired
        case .ambiguous:
            return .ambiguous
        case .current(let id):
            guard let message = message(with: id, in: threads) else { return .none }
            return .current(message)
        case .unattributed(let id):
            guard let message = message(with: id, in: threads) else { return .none }
            return .unattributed(message)
        }
    }

    /// The local message row with one stable id.
    private func message(with id: UUID, in threads: [MessageThread]) -> Message? {
        for thread in threads {
            if let message = thread.messages.first(where: { $0.uid == id }) {
                return message
            }
        }
        return nil
    }

    /// The bubble the Mac drew for a text the phone copied back.
    ///
    /// The pure matching rule lives in CKonnektKit, where it is covered by
    /// unit tests. This adapter keeps the app's message rows and maps the
    /// matched row back to the bubble the user sees.
    private enum PhoneCopyMatch {
        /// No local bubble owns this copy.
        case none
        /// The copy is the phone's own copy of this bubble's text.
        case current(Message)
        /// More than one identical bubble could own the copy.
        case ambiguous
    }

    /// Finds the bubble that owns the phone's own copy of a text.
    private func phoneCopy(
        body: String,
        address: String,
        providerId: String,
        arrivedAt: Date,
        deviceId: String,
        in threads: [MessageThread]
    ) -> PhoneCopyMatch {
        let candidates = threads.flatMap { thread -> [SmsPhoneCopyCandidate] in
            guard threadBelongsTo(thread, deviceId: deviceId) else { return [] }
            return thread.messages.compactMap { message -> SmsPhoneCopyCandidate? in
                guard message.isOutgoing else { return nil }
                return SmsPhoneCopyCandidate(
                    id: message.uid,
                    body: message.body,
                    address: thread.address,
                    deliveryState: message.deliveryState,
                    providerId: message.phoneId,
                    retiredProviderIds: message.retiredPhoneIds,
                    wentOnTheWireAt: wireTime(of: message)
                )
            }
        }

        let match = SmsPhoneCopyMatcher.match(
            copyBody: body,
            copyAddress: address,
            providerId: providerId,
            arrivedAt: arrivedAt,
            candidates: candidates
        )
        switch match {
        case .none:
            return .none
        case .ambiguous:
            return .ambiguous
        case .current(let id):
            guard let message = message(with: id, in: threads) else { return .none }
            return .current(message)
        }
    }

    /// When the Mac put a text on the wire.
    ///
    /// The time is the Mac's own clock. Rows from an older store do not have
    /// it, and the wait that started when the text went out is the same
    /// moment.
    private func wireTime(of message: Message) -> Date? {
        message.wentOnTheWireAt ?? message.deliveryStartedAt
    }

    /// Puts the phone's own copy of a text into the bubble the Mac drew.
    ///
    /// The bubble now stands for the phone's row, so the conversation shows
    /// the text once. A row that was stored as a message of its own is taken
    /// out of the store, because the bubble holds it now.
    private func joinPhoneCopy(
        _ incoming: SmsMessage,
        remoteId: String,
        into bubble: Message,
        context: ModelContext
    ) {
        // A row that was stored as its own message before is taken out: the
        // bubble holds the phone's row now.
        if let duplicate = bubble.thread?.messages.first(where: { row in
            row.uid != bubble.uid
                && (row.phoneId == incoming.id || row.messageId == incoming.id)
        }) {
            if duplicate.isRead == false {
                bubble.thread?.unreadCount = max(0, (bubble.thread?.unreadCount ?? 0) - 1)
            }
            context.delete(duplicate)
        }

        if bubble.phoneId.isEmpty {
            // The bubble now stands for the phone's row.
            bubble.phoneId = incoming.id
        } else if bubble.phoneId != incoming.id {
            // The bubble already stands for another row of the phone. This
            // one is known, so it never becomes a message of its own.
            bubble.retirePhoneID(incoming.id)
        }
        bubble.providerDate = incoming.date ?? bubble.providerDate
        if bubble.deliveryState != SmsDelivery.sent.rawValue {
            // Android's provider wrote this row as an incoming message, so it
            // is not a sent record. The phone holds the text, and that is
            // what the bubble says.
            bubble.deliveryState = SmsDelivery.phoneHasIt.rawValue
            bubble.deliveryError = ""
        }
        if let thread = bubble.thread {
            thread.remember(phoneThreadId: remoteId)
            if incoming.address.isEmpty == false {
                thread.address = PhoneNumber.preferred(thread.address, incoming.address)
            }
        }
    }

    /// The name of the contact with this number, when the phone's contacts
    /// have it.
    ///
    /// The phone writes the number one way and the conversation another, so
    /// every number of every contact is looked at.
    private func contactName(for address: String, deviceId: String = "") -> String {
        guard address.isEmpty == false else { return "" }
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Contact>())) ?? []
        for contact in stored {
            guard contactBelongsTo(contact, deviceId: deviceId) else { continue }
            let numbers = contact.numbers.isEmpty ? [contact.number] : contact.numbers
            for number in numbers where PhoneNumber.same(number, address) {
                return contact.name
            }
        }
        return ""
    }

    /// True when a contact may belong to the phone that supplied it.
    private func contactBelongsTo(_ contact: Contact, deviceId: String) -> Bool {
        DeviceRouting.recordBelongs(
            storedDeviceID: contact.deviceId,
            incomingDeviceID: deviceId
        )
    }

    /// The contacts that fit what the user is typing.
    ///
    /// The recipient field of the sheet for a new text offers these, the
    /// best fits first. The whole book is never offered: the search needs
    /// enough of a name or a number to be worth looking for.
    func contactRecipients(
        for query: String,
        limit: Int = 6,
        preferredName: String = NSFullUserName(),
        deviceId: String? = nil
    ) -> [SmsRecipient] {
        return ContactSearch.suggestions(
            query: query,
            in: contactEntries(for: deviceId),
            limit: limit,
            preferredName: preferredName
        ).map(\.recipient)
    }

    /// The contacts of one phone.
    ///
    /// The compose sheet may stay open after the selected phone changes. It
    /// keeps using the phone captured when it opened, so this lookup is
    /// always made for one exact owner.
    private func contactEntries(for deviceId: String?) -> [ContactEntry] {
        let owner = deviceId ?? selectedDeviceId ?? ""
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Contact>())) ?? []
        return stored
            .filter { $0.deviceId == owner }
            .map(\.entry)
    }

    /// Reads the contacts of the phone into memory.
    ///
    /// The search for a recipient runs on every keystroke, and the phone
    /// knows a thousand contacts. Reading them from the store every time
    /// would make the field slow, so they are read once and kept until the
    /// phone sends new ones.
    func reloadContacts() {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Contact>())) ?? []
        let selectedId = selectedDeviceId ?? ""

        contactBook = stored
            .filter { contact in
                selectedId.isEmpty
                    ? contact.deviceId.isEmpty
                    : contact.deviceId == selectedId
            }
            .map(\.entry)
        contactBookLoaded = true
    }

    /// Keeps the contacts in memory in step with the phone.
    ///
    /// The phone sends its contacts in batches, and the whole book is not
    /// read again for every batch. The new cards are put in the book that
    /// is already in memory. Only the selected phone changes the book used
    /// by the recipient field.
    private func remember(_ contacts: [PhoneContact], from deviceId: String) {
        guard contactBookLoaded else { return }
        guard deviceId == selectedDeviceId else { return }
        for contact in contacts {
            let numbers = contact.numbers.filter { $0.isEmpty == false }
            let entry = ContactEntry(
                id: deviceId + "|" + contact.uid,
                name: contact.name,
                numbers: numbers
            )
            if let index = contactBook.firstIndex(where: { $0.id == entry.id }) {
                contactBook[index] = entry
            } else {
                contactBook.append(entry)
            }
        }
    }

    /// The conversations the user had lately.
    ///
    /// These are the people a text is usually for, so the recipient field
    /// offers them before anything else.
    func recentRecipients(limit: Int = 4, deviceId: String? = nil) -> [SmsRecipient] {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageThread>(
            sortBy: [SortDescriptor(\MessageThread.lastMessageDate, order: .reverse)]
        ))) ?? []
        let owner = deviceId ?? selectedDeviceId ?? ""
        return stored
            .filter { $0.deviceId == owner }
            .prefix(limit)
            .compactMap { thread in
                guard thread.address.isEmpty == false else { return nil }
                return SmsRecipient(
                    id: thread.deviceId + "|" + thread.threadId,
                    name: thread.title,
                    number: thread.address
                )
            }
    }

    /// The number of the contact with this name, when the phone's contacts
    /// have it.
    ///
    /// The name is written the way a person writes it, so the case and the
    /// accents are put aside before the names are compared.
    func contactNumber(named name: String, deviceId: String? = nil) -> String {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard wanted.isEmpty == false else { return "" }
        let folded = wanted.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        for contact in contactEntries(for: deviceId) {
            let contactName = contact.name.folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: .current
            )
            guard contactName == folded else { continue }
            if let number = contact.numbers.first(where: { $0.isEmpty == false }) { return number }
        }
        return ""
    }

    /// The name of the contact with this number, when the phone's contacts
    /// have it.
    ///
    /// The sheet for a new text shows it under the recipient field, so the
    /// person can see who the text is going to.
    func nameOfContact(with number: String, deviceId: String? = nil) -> String {
        guard number.isEmpty == false else { return "" }
        for contact in contactEntries(for: deviceId) {
            for candidate in contact.numbers where PhoneNumber.same(candidate, number) {
                return contact.name
            }
        }
        return ""
    }

    /// Puts the conversations that are the same number into one.
    ///
    /// The store can hold two rows for one number, when the number was
    /// written in two ways before the app knew they were the same. The rows
    /// are put together, so the list has one row for one number.
    func mergeDuplicateThreads() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        var kept: [MessageThread] = []
        var changed = false

        for thread in stored {
            guard let twin = kept.first(where: { candidate in
                threadBelongsTo(candidate, deviceId: thread.deviceId)
                    && PhoneNumber.same(candidate.address, thread.address)
            }) else {
                kept.append(thread)
                continue
            }
            merge(thread, into: twin)
            changed = true
        }
        if changed { try? context.save() }
    }

    /// Puts one conversation into another.
    private func merge(_ thread: MessageThread, into target: MessageThread) {
        if target.deviceId.isEmpty { target.deviceId = thread.deviceId }

        // The messages move to the row that stays.
        let messages = Array(thread.messages)
        for message in messages {
            message.thread = target
        }

        // The phone's ids for the conversation are all kept, so the whole
        // conversation can be asked for.
        for id in thread.phoneThreadIds where target.phoneThreadIds.contains(id) == false {
            target.phoneThreadIds.append(id)
        }
        if target.address.isEmpty {
            target.address = thread.address
        } else if thread.address.isEmpty == false {
            target.address = PhoneNumber.preferred(target.address, thread.address)
        }
        if target.contactName.isEmpty { target.contactName = thread.contactName }
        if thread.lastMessageDate > target.lastMessageDate {
            target.lastMessageDate = thread.lastMessageDate
            target.snippet = thread.snippet
        }
        target.unreadCount += thread.unreadCount

        container.mainContext.delete(thread)
    }

    // MARK: - Events from the network

    /// Takes an event from the network.
    ///
    /// The self-test hands the model the same events the manager sends, so
    /// the failures that only a network can produce can be tried without
    /// one.
    func handle(_ event: ConnectionManager.Event) {
        DebugLog.write("[CKonnekt] event: \(event)")
        switch event {
        case .devicesChanged(let live):
            updateDevices(live)
        case .pairRequested(
            let deviceId,
            let name,
            let replacesExistingTrust,
            let trustEpoch
        ):
            guard manager.trustEpoch(for: deviceId) == trustEpoch else { return }
            if replacesExistingTrust {
                // The old relationship ended before the phone asked to pair
                // again. Its rows and pending work are finalized here too.
                revokeLocalTrust(
                    for: deviceId,
                    reason: "The phone started a new pairing."
                )
            }
            // The phone asked to pair with this Mac. The user has to answer.
            guard pairing == nil else { return }
            pairing = PairingSheetState(
                deviceId: deviceId,
                name: name,
                phase: .approvalRequired,
                trustEpoch: trustEpoch,
                verificationKey: manager.pairingVerificationKey(for: deviceId),
                certificateFingerprint: manager.peerCertificateFingerprint(for: deviceId)
            )
            isFindPhonePresented = true
        case .trustRevoked(let deviceId, let trustEpoch):
            guard manager.trustEpoch(for: deviceId) == trustEpoch else { return }
            revokeLocalTrust(
                for: deviceId,
                reason: "The phone's trust relationship ended."
            )
        case .pairingFinished(let deviceId, let result, let trustEpoch):
            guard manager.trustEpoch(for: deviceId) == trustEpoch else { return }
            finishPairing(
                deviceId: deviceId,
                result: result,
                trustEpoch: trustEpoch
            )
        case .packet(let deviceId, let packet, let receivedAt, let trustEpoch):
            guard acceptsEvents(from: deviceId, trustEpoch: trustEpoch) else { return }
            handle(
                packet,
                from: deviceId,
                receivedAt: receivedAt,
                trustEpoch: trustEpoch
            )
        case .notificationRefreshRequested(let deviceId, let requestedAt, let trustEpoch):
            guard acceptsEvents(from: deviceId, trustEpoch: trustEpoch) else { return }
            beginNotificationRefresh(deviceId: deviceId, requestedAt: requestedAt)
        case .discoveryFailed(let error):
            // The search for devices on the network failed. The sheet says
            // so, and offers to look again.
            discoveryError = error.errorDescription
            discoveryErrorAt = Date.now
        case .failure:
            // A link to a device failed. That is not a failure of the
            // search for devices: the device was found, and the card on the
            // dashboard says that it is offline. The search error must not
            // be set here, or the sheet would claim that it cannot look for
            // devices on the network while it is showing the devices it
            // found.
            break
        case .transferProgress(
            let deviceId,
            let transferId,
            let sent,
            let total,
            let trustEpoch
        ):
            guard acceptsEvents(from: deviceId, trustEpoch: trustEpoch) else { return }
            updateTransfer(
                transferId: transferId,
                deviceId: deviceId,
                sent: sent,
                total: total
            )
        case .transferFinished(
            let deviceId,
            let transferId,
            let ok,
            let message,
            let trustEpoch
        ):
            guard acceptsEvents(from: deviceId, trustEpoch: trustEpoch) else { return }
            finishTransfer(
                transferId: transferId,
                deviceId: deviceId,
                ok: ok,
                message: message
            )
        case .clipboardImage(let deviceId, let filename, let data, let trustEpoch):
            guard acceptsEvents(from: deviceId, trustEpoch: trustEpoch) else { return }
            applyClipboardImage(data, name: filename, from: deviceId)
        case .smsAttachment(
            let deviceId,
            let uniqueIdentifier,
            let data,
            let trustEpoch
        ):
            guard acceptsEvents(from: deviceId, trustEpoch: trustEpoch) else { return }
            applySmsAttachment(
                uniqueIdentifier: uniqueIdentifier,
                data: data,
                deviceId: deviceId
            )
        case .notificationIcon(
            let deviceId,
            let notificationId,
            let hash,
            let data,
            let trustEpoch
        ):
            guard acceptsEvents(from: deviceId, trustEpoch: trustEpoch) else { return }
            receiveNotificationIcon(
                deviceId: deviceId,
                notificationId: notificationId,
                hash: hash,
                data: data
            )
        case .notificationIconUnavailable(
            let deviceId,
            let notificationId,
            let hash,
            let trustEpoch
        ):
            guard acceptsEvents(from: deviceId, trustEpoch: trustEpoch) else { return }
            notificationIconUnavailable(
                deviceId: deviceId,
                notificationId: notificationId,
                hash: hash
            )
        }
    }

    /// True when work from one phone may still change the app.
    ///
    /// The connection manager checks both live trust and the exact trust
    /// epoch. An event queued before an unpair or a new pairing is therefore
    /// ignored instead of entering the new relationship.
    private func acceptsEvents(from deviceId: String, trustEpoch: UUID) -> Bool {
        manager.acceptsEvent(from: deviceId, trustEpoch: trustEpoch)
    }

    // MARK: - The phone's files

    /// The phone's file server, when it is sharing its files.
    private(set) var fileServer: SftpServer?
    /// The phone that owns the file server and the browser contents.
    private(set) var fileServerDeviceId: String?
    /// Changes whenever the selected phone changes or a phone is removed.
    ///
    /// Detached SFTP work carries the value it had when it began. A late
    /// answer from the old phone is ignored instead of replacing the files
    /// shown for the newly selected phone.
    @ObservationIgnored private var fileBrowserGeneration = 0
    /// The places the browser offers: the phone's own folders and the well
    /// known ones inside them.
    private(set) var filePlaces: [PhoneFilePlace] = []
    /// The folder the browser is showing.
    private(set) var fileBrowserPath: String = ""
    /// The files in that folder.
    private(set) var fileBrowserEntries: [SftpEntry] = []
    /// True while the browser is reading the phone.
    private(set) var isReadingPhoneFiles = false
    /// Why the browser could not read the phone.
    private(set) var fileBrowserError: String?
    /// The file that is on its way from the phone.
    private(set) var pulledFileName: String?

    /// Asks the phone to share its files.
    func requestPhoneFiles() {
        guard let device = selectedDevice else { return }
        invalidatePhoneFileBrowser()
        fileServerDeviceId = device.id
        manager.send(SftpPackets.startBrowsing(), to: device.id)
    }

    /// Clears the phone file browser and makes old detached work harmless.
    func invalidatePhoneFileBrowser() {
        fileBrowserGeneration += 1
        fileServer = nil
        fileServerDeviceId = nil
        filePlaces = []
        fileBrowserPath = ""
        fileBrowserEntries = []
        fileBrowserError = nil
        isReadingPhoneFiles = false
        pulledFileName = nil
    }

    /// The folders the browser can show.
    var phoneFilePlaces: [PhoneFilePlace] { filePlaces }

    /// True when there is a folder above the one being shown.
    var canGoUp: Bool {
        let places = filePlaces
        guard places.isEmpty == false else { return false }
        let root = places[0].path
        let parent = (fileBrowserPath as NSString).deletingLastPathComponent
        return parent.count >= root.count && parent != fileBrowserPath
    }

    /// Opens a folder on the phone.
    ///
    /// The reading happens away from the main thread, because the phone is
    /// another computer and the answer takes a moment.
    func openPhoneFolder(_ path: String) {
        guard let server = fileServer,
              let deviceId = fileServerDeviceId,
              deviceId == selectedDeviceId
        else { return }
        isReadingPhoneFiles = true
        fileBrowserError = nil
        let generation = fileBrowserGeneration
        let client = SftpClient(
            host: server.host,
            port: server.port,
            user: server.user,
            password: server.password
        )
        Task.detached(priority: .userInitiated) {
            do {
                let entries = try client.list(path)
                DebugLog.write("[CKonnekt] the phone has \(entries.count) things in \(path)")
                await MainActor.run {
                    self.finishReading(
                        entries: entries,
                        path: path,
                        error: nil,
                        deviceId: deviceId,
                        generation: generation
                    )
                }
            } catch {
                DebugLog.write("[CKonnekt] the folder \(path) could not be read: \(error.localizedDescription)")
                await MainActor.run {
                    self.finishReading(
                        entries: [],
                        path: path,
                        error: error.localizedDescription,
                        deviceId: deviceId,
                        generation: generation
                    )
                }
            }
        }
    }

    /// The folder one above the one being shown.
    ///
    /// The root of the phone's own folders is where the walk stops.
    func goUpOneFolder() {
        let places = filePlaces
        guard places.isEmpty == false else { return }
        let root = places[0].path
        let parent = (fileBrowserPath as NSString).deletingLastPathComponent
        guard parent.count >= root.count, parent != fileBrowserPath else { return }
        openPhoneFolder(parent)
    }

    /// Takes a file from the phone.
    ///
    /// The file lands in the Mac's Downloads folder, the same place a file
    /// the phone shares lands.
    func pullFileFromPhone(_ entry: SftpEntry) {
        guard let server = fileServer,
              let deviceId = fileServerDeviceId,
              deviceId == selectedDeviceId,
              entry.isDirectory == false
        else { return }
        let generation = fileBrowserGeneration
        let client = SftpClient(
            host: server.host,
            port: server.port,
            user: server.user,
            password: server.password
        )
        let folder = downloadsFolder
        let name = TransferFilename.unique(TransferFilename.safe(entry.name), in: folder)
        let destination = folder.appending(path: name)
        pulledFileName = name
        Task.detached(priority: .userInitiated) {
            do {
                try client.download(entry.path, to: destination)
                DebugLog.write("[CKonnekt] took \(entry.path) from the phone")
                await MainActor.run {
                    self.finishPulling(
                        name: name,
                        error: nil,
                        deviceId: deviceId,
                        generation: generation
                    )
                }
            } catch {
                DebugLog.write("[CKonnekt] could not take \(entry.path) from the phone: \(error.localizedDescription)")
                await MainActor.run {
                    self.finishPulling(
                        name: name,
                        error: error.localizedDescription,
                        deviceId: deviceId,
                        generation: generation
                    )
                }
            }
        }
    }

    /// The browser has read a folder.
    private func finishReading(
        entries: [SftpEntry],
        path: String,
        error: String?,
        deviceId: String,
        generation: Int
    ) {
        guard generation == fileBrowserGeneration,
              deviceId == selectedDeviceId,
              deviceId == fileServerDeviceId
        else { return }
        isReadingPhoneFiles = false
        fileBrowserPath = path
        fileBrowserEntries = entries.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        fileBrowserError = error
        updateFilePlaces(entries: entries, path: path)
    }

    /// The places the browser offers.
    ///
    /// The phone's own folders come first. The well known folders inside
    /// them, such as DCIM and Download, come after.
    private func updateFilePlaces(entries: [SftpEntry], path: String) {
        guard let server = fileServer else { return }
        var places = server.places.map { PhoneFilePlace(name: $0.name, path: $0.path) }
        let root = places.first?.path ?? "/"
        guard path == root else { return }

        let known = ["DCIM", "Download", "Downloads", "Documents", "Pictures", "Movies", "Music"]
        for folder in entries where folder.isDirectory {
            guard known.contains(folder.name) else { continue }
            places.append(PhoneFilePlace(name: folder.name, path: folder.path))
        }
        filePlaces = places
    }

    /// A file came from the phone, or it did not.
    private func finishPulling(
        name: String,
        error: String?,
        deviceId: String,
        generation: Int
    ) {
        guard generation == fileBrowserGeneration,
              deviceId == selectedDeviceId,
              deviceId == fileServerDeviceId
        else { return }
        pulledFileName = error == nil ? name : nil
        if let error {
            fileBrowserError = error
        }
    }

    // MARK: - Contacts

    /// When each contact last changed on the phone.
    ///
    /// The phone says this with the list of contacts, and the cards of the
    /// contacts come after it.
    @ObservationIgnored private var contactTimestamps: [String: [String: Int]] = [:]

    /// Asks the phone for its contacts.
    func requestContacts() {
        guard let device = selectedDevice else { return }
        manager.send(ContactPackets.allUIDsAndTimestamps(), to: device.id)
    }

    /// The contacts that have to be asked for.
    ///
    /// A contact is asked for when the Mac does not have it, or has an
    /// older copy of it. A phone can have thousands of contacts, and asking
    /// for all of them every time is slow on both sides.
    func contactsToAsk(
        uids: [String],
        timestamps: [String: Int],
        deviceId: String
    ) -> [String] {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Contact>())) ?? []
        let known = Dictionary(
            stored
                .filter { $0.deviceId == deviceId }
                .map { ($0.uid, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return uids.filter { uid in
            guard let record = known[uid] else { return true }
            guard let stamp = timestamps[uid] else { return false }
            return record.timestamp != stamp
        }
    }

    /// Takes the contacts the phone sent and puts them in the store.
    ///
    /// Every number of a contact is kept, because a conversation can be with
    /// any of them, and the phone writes a number in more than one way. The
    /// phone id is part of the row, because two phones may use the same
    /// contact id.
    func merge(
        contacts: [PhoneContact],
        timestamps: [String: Int] = [:],
        deviceId: String
    ) {
        guard contacts.isEmpty == false else { return }
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Contact>())) ?? []
        for contact in contacts {
            let numbers = contact.numbers.filter { $0.isEmpty == false }
            // The list of contacts and the card itself carry the same time,
            // so the card knows when it was written even on its own.
            let stamp = timestamps[contact.uid] ?? contact.timestamp
            if let record = stored.first(where: {
                $0.uid == contact.uid && $0.deviceId == deviceId
            }) {
                record.name = contact.name
                record.numbers = numbers
                record.number = numbers.first ?? ""
                record.timestamp = stamp
            } else {
                context.insert(Contact(
                    uid: contact.uid,
                    name: contact.name,
                    number: numbers.first ?? "",
                    numbers: numbers,
                    timestamp: stamp,
                    deviceId: deviceId
                ))
            }
        }
        try? context.save()
        // The conversations get the name of the contact, now that the phone
        // has told us who the number belongs to.
        nameConversations()
        // The search for a recipient looks at the contacts in memory.
        remember(contacts, from: deviceId)
    }

    /// Puts the name of the contact on the conversations with that number.
    private func nameConversations() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        var changed = false
        for thread in stored {
            let name = contactName(for: thread.address, deviceId: thread.deviceId)
            guard name.isEmpty == false, name != thread.contactName else { continue }
            thread.contactName = name
            changed = true
        }
        if changed { try? context.save() }
    }

    // MARK: - Calls

    /// Keeps a call the phone reported in the store.
    ///
    /// The protocol has no packet for the phone's call log. The phone reports
    /// calls as they happen, so this is what the Mac has seen.
    func record(call: PhoneCall, from deviceId: String = "") {
        // The saved history survives a restart. This timestamp does not, so
        // the Calls page can say whether it has heard from the phone in this
        // session.
        lastCallEventReceivedAt = Date.now
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<CallRecord>())) ?? []
        let number = call.phoneNumber
        let name = call.contactName.isEmpty
            ? contactName(for: number, deviceId: deviceId)
            : call.contactName

        // The call that is going on with this number, if there is one. The
        // phone can write the same number with and without a country code,
        // so the rows are found by the number itself and not by its text.
        let active = stored
            .filter {
                $0.isActive
                    && $0.deviceId == deviceId
                    && PhoneNumber.same($0.number, number)
            }
            .sorted { $0.date > $1.date }
            .first

        if call.isCancelled {
            // The call is over. A call that was ringing and was never
            // answered is over for now; the phone says it was missed a
            // moment later.
            guard let active else { return }
            active.isActive = false
            if active.kind == "ringing" {
                active.kind = "ended"
                recentlyEndedCallIds.insert(active.uid)
            }
            try? context.save()
            return
        }

        let record: CallRecord
        switch call.event {
        case .ringing:
            // A new ring is always a new call. If the end of an older call
            // was lost, the old row is retired here instead of being reused.
            if let active { active.isActive = false }
            record = makeCall(number: number, name: name, kind: "ringing", deviceId: deviceId)
        case .talking:
            record = active ?? makeCall(number: number, name: name, kind: "answered", deviceId: deviceId)
            record.kind = "answered"
        case .missedCall:
            // The phone sends the end of a ringing call first, and then the
            // missed-call event. Only the call that ended in this session
            // may become missed; an old row in the store must not change.
            let ended = stored
                .filter {
                    $0.kind == "ended"
                        && $0.deviceId == deviceId
                        && recentlyEndedCallIds.contains($0.uid)
                        && PhoneNumber.same($0.number, number)
                }
                .sorted { $0.date > $1.date }
                .first
            record = active ?? ended ?? makeCall(number: number, name: name, kind: "missed", deviceId: deviceId)
            if let ended { recentlyEndedCallIds.remove(ended.uid) }
            record.kind = "missed"
        case nil:
            return
        }
        record.isActive = call.event == .ringing || call.event == .talking
        if name.isEmpty == false { record.contactName = name }
        try? context.save()
    }

    /// Retires calls that were active when the app stopped.
    ///
    /// The protocol has no call id and no way to ask whether a call is still
    /// running. A call left active in the store would therefore look current
    /// forever after a restart, so it is closed when the app comes back.
    private func retireInterruptedCalls() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<CallRecord>())) ?? []
        var changed = false
        for call in stored where call.isActive {
            call.isActive = false
            if call.kind == "ringing" { call.kind = "ended" }
            changed = true
        }
        if changed { try? context.save() }
    }

    /// A call in the store.
    private func makeCall(
        number: String,
        name: String,
        kind: String,
        deviceId: String
    ) -> CallRecord {
        let record = CallRecord(
            number: number,
            contactName: name,
            kind: kind,
            deviceId: deviceId
        )
        container.mainContext.insert(record)
        return record
    }

    /// The calls the phone has reported, newest first.
    func callHistory() -> [CallRecord] {
        (try? container.mainContext.fetch(
            FetchDescriptor<CallRecord>(
                sortBy: [SortDescriptor(\CallRecord.date, order: .reverse)]
            )
        )) ?? []
    }

    // MARK: - Files

    /// Sends files to the phone.
    ///
    /// The menu bar calls this when a file is dropped on its icon. Every
    /// file gets a row on the Files page, so the user sees what is on its
    /// way.
    func sendFiles(_ urls: [URL]) {
        guard let deviceId = selectedDevice?.id else { return }
        sendFiles(urls, to: deviceId)
    }

    /// Sends files to one device.
    ///
    /// The menu bar groups its commands by device, so a file the user chose
    /// there goes to the device it was chosen from, and not to whichever
    /// device happens to be selected.
    func sendFiles(_ urls: [URL], to deviceId: String) {
        for url in urls {
            sendFile(at: url, to: deviceId)
        }
    }

    /// Starts a new text from one device.
    ///
    /// The Messages page opens, and the sheet for a new text comes up with
    /// that device as the one it writes from.
    func startMessage(from deviceId: String) {
        sidebar = .messages
        selection = nil
        beginCompose(deviceId: deviceId)
    }

    /// Sends a file to one phone.
    ///
    /// The row is in the store before the bytes move, so the Files page shows
    /// the transfer at once. An explicit phone id is kept by callers that
    /// start loading a dropped file before the user changes the selection.
    @discardableResult
    func sendFile(at url: URL, to deviceId: String? = nil) -> Bool {
        let device: LiveDevice?
        if let deviceId {
            device = pairedDevices.first { $0.id == deviceId }
        } else {
            device = selectedDevice
        }
        guard let device else { return false }

        let transferId = UUID().uuidString
        let transfer = Transfer(
            transferId: transferId,
            filename: url.lastPathComponent,
            direction: "toPhone",
            deviceId: device.id
        )
        transfer.state = "running"
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        transfer.totalBytes = size
        container.mainContext.insert(transfer)
        try? container.mainContext.save()

        let outcome = manager.sendFile(at: url, transferId: transferId, to: device.id)
        guard outcome.isSent else {
            transfer.state = "failed"
            transfer.errorMessage = outcome.reason ?? "The file did not leave this Mac."
            try? container.mainContext.save()
            return false
        }
        return true
    }

    /// Takes a file the phone is sending.
    func receiveFile(
        _ request: ShareRequest,
        from deviceId: String,
        trustEpoch: UUID
    ) {
        let transferId = UUID().uuidString
        let transfer = Transfer(
            transferId: transferId,
            filename: request.filename,
            direction: "fromPhone",
            deviceId: deviceId
        )
        transfer.state = "running"
        transfer.totalBytes = request.size ?? 0
        container.mainContext.insert(transfer)
        try? container.mainContext.save()
        manager.receiveFile(
            request: request,
            transferId: transferId,
            from: deviceId,
            to: downloadsFolder,
            trustEpoch: trustEpoch
        )
    }

    /// Where a file from the phone lands.
    var downloadsFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
    }

    /// Moves a transfer along.
    ///
    /// Transfer ids are local to a phone, so the phone id is part of the
    /// match. Progress from one phone cannot move another phone's row.
    func updateTransfer(
        transferId: String,
        deviceId: String = "",
        sent: Int,
        total: Int
    ) {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Transfer>())) ?? []
        guard let transfer = stored.first(where: {
            $0.transferId == transferId && $0.deviceId == deviceId
        }) else { return }
        // A cancelled row is final. A late event from an old trust lifecycle
        // must not make it look active again.
        guard transfer.state == "running" || transfer.state == "pending" else { return }
        if transfer.direction == "toPhone" {
            transfer.bytesSent = sent
        } else {
            transfer.bytesReceived = sent
        }
        if total > 0 { transfer.totalBytes = total }
        try? container.mainContext.save()
    }

    /// Ends a transfer, one way or the other.
    func finishTransfer(
        transferId: String,
        deviceId: String = "",
        ok: Bool,
        message: String
    ) {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Transfer>())) ?? []
        guard let transfer = stored.first(where: {
            $0.transferId == transferId && $0.deviceId == deviceId
        }) else { return }
        // A cancelled row is final. Check it before touching any pending
        // clipboard state, so a late completion cannot turn a cancelled
        // image into a successful send.
        guard transfer.state == "running" || transfer.state == "pending" else { return }

        if let pending = pendingClipboardSends.values.first(where: {
            $0.transferId == transferId && $0.deviceId == deviceId
        }) {
            if ok {
                pendingClipboardSends.removeValue(forKey: pending.id)
                if activeClipboardSendId == pending.id {
                    clipboardTargetDeviceId = pending.deviceId
                    clipboardDeliveryKind = pending.deliveryKind
                    clipboardDelivery = .sent
                }
            } else {
                let failed = PendingClipboardSend(
                    id: pending.id,
                    payload: pending.payload,
                    deviceId: pending.deviceId,
                    transferId: pending.transferId,
                    deliveryKind: pending.deliveryKind
                )
                pendingClipboardSends[pending.id] = failed
                // A late failure from an older transfer stays with that
                // attempt. It must not replace the state of the newer attempt
                // the user is looking at.
                if activeClipboardSendId == pending.id {
                    clipboardTargetDeviceId = pending.deviceId
                    clipboardDeliveryKind = pending.deliveryKind
                    let reason = message.isEmpty ? "The image did not get to the phone." : message
                    clipboardDelivery = .failed(reason)
                }
            }
        }

        transfer.state = ok ? "done" : "failed"
        transfer.errorMessage = ok ? "" : message
        if ok, transfer.totalBytes > 0 {
            if transfer.direction == "toPhone" {
                transfer.bytesSent = transfer.totalBytes
            } else {
                transfer.bytesReceived = transfer.totalBytes
            }
        }
        try? container.mainContext.save()
    }

    /// Stops one transfer.
    ///
    /// The row becomes final first, then the exact payload operation is
    /// canceled. A late completion therefore cannot change the row or claim
    /// that a canceled clipboard image was sent.
    func cancelTransfer(_ transfer: Transfer) {
        guard transfer.state == "running" || transfer.state == "pending" else { return }
        let transferId = transfer.transferId
        let deviceId = transfer.deviceId
        transfer.state = "cancelled"
        transfer.errorMessage = "The transfer was cancelled."
        try? container.mainContext.save()

        if let pending = pendingClipboardSends.values.first(where: {
            $0.transferId == transferId && $0.deviceId == deviceId
        }) {
            let failed = PendingClipboardSend(
                id: pending.id,
                payload: pending.payload,
                deviceId: pending.deviceId,
                transferId: pending.transferId,
                deliveryKind: pending.deliveryKind
            )
            pendingClipboardSends[pending.id] = failed
            if activeClipboardSendId == pending.id {
                clipboardTargetDeviceId = pending.deviceId
                clipboardDeliveryKind = pending.deliveryKind
                clipboardDelivery = .failed("The transfer was cancelled.")
            }
        }

        if deviceId.isEmpty == false {
            manager.cancelTransfer(transferId: transferId, deviceId: deviceId)
        }
    }

    /// A packet arrived from a phone.
    private func handle(
        _ packet: NetworkPacket,
        from deviceId: String,
        receivedAt: Date,
        trustEpoch: UUID
    ) {
        switch packet.type {
        case NetworkPacket.PacketType.notification.rawValue:
            guard let alert = PhoneAlert.parse(packet) else { return }
            let decision = alertDecision(for: alert, from: deviceId)
            let iconKey = notificationIconKey(deviceId: deviceId, notificationId: alert.id)
            switch decision {
            case .drop:
                pendingNotificationIcons.removeValue(forKey: iconKey)
                DebugLog.write("[CKonnekt] the alert from \(alert.appName) is blocked")
                return
            case .recordOnly:
                pendingNotificationIcons.removeValue(forKey: iconKey)
                record(alert, from: deviceId, receivedAt: receivedAt)
                DebugLog.write("[CKonnekt] the alert from \(alert.appName) was recorded quietly")
            case .remove:
                pendingNotificationIcons.removeValue(forKey: iconKey)
                record(alert, from: deviceId, receivedAt: receivedAt)
                Task { await presenter.remove(alert.id, from: deviceId) }
            case .show:
                // The phone repeats the alerts in its shade every time the
                // Mac asks for them. An alert that is already on screen is
                // recorded, but not shown a second time.
                let shouldShow = record(alert, from: deviceId, receivedAt: receivedAt)
                guard shouldShow else {
                    DebugLog.write("[CKonnekt] the alert from \(alert.appName) is already on screen")
                    return
                }
                presentNotification(
                    alert,
                    packet: packet,
                    from: deviceId,
                    trustEpoch: trustEpoch
                )
            }
        case NetworkPacket.PacketType.contactsResponseUIDsTimestamps.rawValue:
            let uids = ContactPackets.parseUIDs(packet)
            let timestamps = ContactPackets.parseTimestamps(packet)
            contactTimestamps[deviceId] = timestamps
            // Only the contacts the Mac does not have, or has an older copy
            // of, are asked for. A phone can have thousands of contacts.
            let wanted = contactsToAsk(
                uids: uids,
                timestamps: timestamps,
                deviceId: deviceId
            )
            if wanted.isEmpty == false {
                // The cards come in one packet for every batch, so the
                // packets stay small enough for the phone to answer.
                for batch in ContactPackets.batches(of: wanted) {
                    manager.send(ContactPackets.vCards(uids: batch), to: deviceId)
                }
            }
        case NetworkPacket.PacketType.contactsResponseVCards.rawValue:
            merge(
                contacts: ContactPackets.parseVCards(packet),
                timestamps: contactTimestamps[deviceId] ?? [:],
                deviceId: deviceId
            )
        case NetworkPacket.PacketType.sftp.rawValue:
            // The file browser belongs to the selected phone. Another paired
            // phone may share its files too, but its answer must not replace
            // the folders the user is looking at.
            guard deviceId == selectedDeviceId else { break }
            if let server = SftpPackets.parse(packet) {
                DebugLog.write("[CKonnekt] the phone shares its files at \(server.host):\(server.port)")
                fileServer = server
                fileServerDeviceId = deviceId
                filePlaces = server.places.map { PhoneFilePlace(name: $0.name, path: $0.path) }
                fileBrowserError = nil
                if let first = server.places.first {
                    openPhoneFolder(first.path)
                }
            } else if let error = SftpPackets.error(in: packet) {
                DebugLog.write("[CKonnekt] the phone will not share its files: \(error)")
                fileBrowserError = error
            }
        case NetworkPacket.PacketType.shareRequest.rawValue:
            if let request = ShareRequest.parse(packet), request.text == nil {
                receiveFile(request, from: deviceId, trustEpoch: trustEpoch)
            }
        case NetworkPacket.PacketType.shareRequestUpdate.rawValue:
            if let progress = ShareProgress.parse(packet) {
                updateTransfer(
                    transferId: progress.transferId,
                    deviceId: deviceId,
                    sent: progress.bytes,
                    total: progress.total ?? 0
                )
            }
        case NetworkPacket.PacketType.ping.rawValue:
            // The phone's Send ping action. Both reference clients show it
            // the same way: the name of the device that pinged is the title,
            // and the text under it is the message the ping carried.
            let message = packet.string("message") ?? ""
            let name = deviceDisplayName(for: deviceId)
            DebugLog.write("[CKonnekt] the phone pinged the Mac")
            Task {
                await presenter.presentPing(message: message, from: deviceId, deviceName: name)
            }
        case NetworkPacket.PacketType.telephony.rawValue:
            if let call = PhoneCall.parse(packet) {
                // The call goes in the history, so the Calls page has it.
                record(call: call, from: deviceId)
                if let notice = call.notice {
                    Task {
                        await presenter.present(
                            call: notice,
                            from: deviceId,
                            identifier: call.identifier
                        )
                    }
                } else if call.isCancelled {
                    Task { await presenter.remove(call.identifier, from: deviceId) }
                }
            }
        case NetworkPacket.PacketType.clipboard.rawValue:
            // The phone sent its clipboard: it lands on the Mac pasteboard.
            if let text = ClipboardPackets.text(in: packet) {
                applyClipboard(from: text, from: deviceId)
            }
        case NetworkPacket.PacketType.clipboardConnect.rawValue:
            // The stock Android app sends this packet with its current
            // clipboard and the time it changed. A connect packet without
            // content does not ask for the Mac clipboard. A zero timestamp
            // means that the time is unknown, so it cannot safely replace a
            // newer Mac clipboard.
            let connect = ClipboardPackets.connect(in: packet)
            guard let text = connect.content, text.isEmpty == false else { break }
            guard let milliseconds = connect.timestamp, milliseconds > 0 else { break }
            let updatedAt = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
            applyClipboard(from: text, from: deviceId, updatedAt: updatedAt)
        case NetworkPacket.PacketType.clipboardFile.rawValue:
            manager.receiveClipboardFile(
                packet: packet,
                from: deviceId,
                trustEpoch: trustEpoch
            )
        case NetworkPacket.PacketType.mousepadRequest.rawValue:
            guard acceptsRemoteControl(from: deviceId) else { return }
            // Permission may have been granted since the link came up. Tell
            // the phone before the next remote keyboard request is made.
            refreshRemoteControlsPermission()
            guard let request = RemoteInputRequest.parse(packet) else { return }
            switch remoteInput.handle(request, keystrokesAllowed: sendsRemoteKeystrokes) {
            case .handled:
                break
            case .ignored:
                DebugLog.write("[CKonnekt] the remote input packet had nothing to do")
            case .accessibilityRequired:
                DebugLog.write("[CKonnekt] remote input needs Accessibility permission")
            }
        case NetworkPacket.PacketType.presenter.rawValue:
            guard acceptsRemoteControl(from: deviceId) else { return }
            guard let request = PresenterRequest.parse(packet) else { return }
            presenterOverlay.handle(request)
        case NetworkPacket.PacketType.mprisRequest.rawValue:
            guard acceptsRemoteControl(from: deviceId) else { return }
            guard let request = MultimediaControlRequest.parse(packet) else { return }
            handleMultimediaControl(request, from: deviceId)
        case NetworkPacket.PacketType.smsMessages.rawValue:
            // The phone answers every request about texts with messages.
            bufferPhoneMessages(
                SmsMessage.parse(packet),
                threadId: packet.string("thread_id") ?? packet.string("threadId") ?? "",
                deviceId: deviceId
            )
        case NetworkPacket.PacketType.smsAttachmentFile.rawValue:
            manager.receiveSmsAttachment(
                packet: packet,
                from: deviceId,
                trustEpoch: trustEpoch
            )
        default:
            // The other plugins pick their packets up in their own story.
            break
        }
    }

    /// Answers a multimedia request from the phone.
    ///
    /// The Mac controls whichever app owns the system media keys. The player
    /// is therefore called `Current Player`, and the phone is told which
    /// transport actions are available without pretending to know the title
    /// or artist that is playing.
    private func handleMultimediaControl(_ request: MultimediaControlRequest, from deviceId: String) {
        let plan = RemoteControlPackets.mediaControlPlan(for: request)
        for step in plan.steps {
            switch step {
            case .playerList(let packet), .status(let packet):
                manager.send(packet, to: deviceId)
            case .action(let action):
                switch multimediaController.perform(action) {
                case .performed:
                    break
                case .unsupported:
                    DebugLog.write("[CKonnekt] the media action \(action.rawValue) is not supported")
                case .accessibilityRequired:
                    DebugLog.write("[CKonnekt] media keys need Accessibility permission")
                }
            }
        }
    }

    /// True when the request came from the phone the user paired with.
    ///
    /// Remote control can move the pointer and press keys, so it is never
    /// carried out for an unknown device that happens to be on the network.
    /// A phone whose remote input the user has turned off is refused as
    /// well.
    private func acceptsRemoteControl(from deviceId: String) -> Bool {
        let paired = manager.device(id: deviceId)?.isPaired == true
        if paired == false {
            DebugLog.write("[CKonnekt] ignored remote control from an unpaired device")
            return false
        }
        guard allowsRemoteInput(from: deviceId) else {
            DebugLog.write("[CKonnekt] ignored remote control from a phone whose remote input is off")
            return false
        }
        return true
    }

    /// Decides whether a phone alert is shown, recorded quietly, or dropped.
    func alertDecision(for alert: PhoneAlert, from deviceId: String = "") -> AlertPolicy.Decision {
        AlertPolicy.decision(
            for: alert,
            blockedApps: blockedApps(for: deviceId.isEmpty ? nil : deviceId),
            isSuppressed: notificationsAreSuppressed()
        )
    }

    /// Shows a phone notification, with its app icon when the icon arrives.
    private func presentNotification(
        _ alert: PhoneAlert,
        packet: NetworkPacket,
        from deviceId: String,
        trustEpoch: UUID
    ) {
        let key = notificationIconKey(deviceId: deviceId, notificationId: alert.id)
        let hasPayload = packet.payloadTransferInfo != nil && packet.payloadSize != nil
        let requestedHash = alert.payloadHash.flatMap(NotificationIconPayload.normalizedHash)

        if hasPayload, let requestedHash {
            if let pending = pendingNotificationIcons[key],
               pending.payloadHash.flatMap(NotificationIconPayload.normalizedHash) == requestedHash {
                // The first icon is still on its way. Keep the newer text and
                // wait for that one icon instead of opening a second socket.
                pendingNotificationIcons[key] = alert
                return
            }
            pendingNotificationIcons[key] = alert
            manager.receiveNotificationIcon(
                packet: packet,
                from: deviceId,
                trustEpoch: trustEpoch
            )
            return
        }

        if let pending = pendingNotificationIcons[key] {
            pendingNotificationIcons[key] = alert
            if let requestedHash,
               pending.payloadHash.flatMap(NotificationIconPayload.normalizedHash) == requestedHash {
                if let iconData = notificationIconCache.data(for: requestedHash) {
                    pendingNotificationIcons.removeValue(forKey: key)
                    Task { await presenter.present(
                        alert,
                        from: deviceId,
                        iconData: iconData,
                        hidesSecrets: hidesSensitiveContent
                    ) }
                }
                return
            }
            // The phone named a different icon but did not send its bytes.
            // The notification is still shown, without an icon.
            pendingNotificationIcons.removeValue(forKey: key)
            Task { await presenter.present(
                alert,
                from: deviceId,
                hidesSecrets: hidesSensitiveContent
            ) }
            return
        }

        let iconData = requestedHash.flatMap { notificationIconCache.data(for: $0) }
        Task { await presenter.present(
            alert,
            from: deviceId,
            iconData: iconData,
            hidesSecrets: hidesSensitiveContent
        ) }
    }

    /// Puts a phone notification's app icon in the macOS notification.
    private func receiveNotificationIcon(
        deviceId: String,
        notificationId: String,
        hash: String,
        data: Data
    ) {
        let key = notificationIconKey(deviceId: deviceId, notificationId: notificationId)
        guard let alert = pendingNotificationIcons[key],
              alert.payloadHash?.caseInsensitiveCompare(hash) == .orderedSame
        else { return }
        pendingNotificationIcons.removeValue(forKey: key)

        let iconData: Data?
        if notificationIconCache.store(data, for: hash) {
            iconData = data
        } else {
            iconData = notificationIconCache.data(for: hash)
        }
        Task { await presenter.present(
            alert,
            from: deviceId,
            iconData: iconData,
            hidesSecrets: hidesSensitiveContent
        ) }
    }

    /// Shows a notification whose app icon did not arrive.
    private func notificationIconUnavailable(
        deviceId: String,
        notificationId: String,
        hash: String
    ) {
        let key = notificationIconKey(deviceId: deviceId, notificationId: notificationId)
        guard let alert = pendingNotificationIcons[key],
              alert.payloadHash?.caseInsensitiveCompare(hash) == .orderedSame
        else { return }
        pendingNotificationIcons.removeValue(forKey: key)
        let iconData = notificationIconCache.data(for: hash)
        Task { await presenter.present(
            alert,
            from: deviceId,
            iconData: iconData,
            hidesSecrets: hidesSensitiveContent
        ) }
    }

    /// The key used while one notification is waiting for its app icon.
    private func notificationIconKey(deviceId: String, notificationId: String) -> String {
        notificationRecordKey(deviceId: deviceId, notificationId: notificationId)
    }

    /// The key for one phone's notification.
    ///
    /// Notification ids are local to a phone. Two paired phones may use the
    /// same id, so the phone id is part of every cache key.
    private func notificationRecordKey(deviceId: String, notificationId: String) -> String {
        deviceId + "|" + notificationId
    }

    /// The likely verification code in a stored phone notification.
    func verificationCode(for alert: PhoneNotification) -> String? {
        VerificationCode.find(
            actionTitles: alert.actionTitles,
            title: alert.title,
            text: alert.text,
            conversation: alert.conversation
        )
    }

    /// Shows or hides the secret in one stored phone notification.
    ///
    /// The secrets in an alert are hidden by default. The user can show one
    /// alert in full, the way a phone shows it when the screen is unlocked.
    func setRevealed(_ revealed: Bool, for alert: PhoneNotification) {
        guard alert.isRevealed != revealed else { return }
        alert.isRevealed = revealed
        try? container.mainContext.save()
    }

    /// Copies the likely verification code from a stored phone notification.
    func copyVerificationCode(from alert: PhoneNotification) {
        guard let code = verificationCode(for: alert) else { return }
        copyVerificationCode(code, from: alert.deviceId)
    }

    /// Copies a verification code to the Mac clipboard.
    func copyVerificationCode(_ code: String, from deviceId: String = "") {
        guard code.isEmpty == false else { return }
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        clipboardSync.rememberWrite(changeCount: pasteboard.changeCount)
        lastChangeCount = pasteboard.changeCount
        clipboardFreshness.recordLocalUpdate()
        clipboardNow = ClipboardNow(text: code, image: nil)
        keepClipboard(ClipboardEntry(
            kind: "text",
            content: code,
            source: "phone",
            deviceId: deviceId
        ))
        lastCopiedVerificationCode = code
    }

    /// Asks a paired phone to mute its ringer.
    ///
    /// A call row knows which phone reported the call, so its Mute action
    /// goes to that phone even when another phone is selected.
    @discardableResult
    func muteRinger(deviceId: String? = nil) -> SendOutcome {
        let targetId = deviceId ?? selectedDeviceId
        guard let targetId,
              let device = pairedDevices.first(where: { $0.id == targetId })
        else { return .noPhone }
        let outcome = manager.muteRinger(deviceId: device.id)
        if outcome.isSent {
            DebugLog.write("[CKonnekt] asked \(deviceDisplayName(for: device.id)) to mute its ringer")
        } else {
            DebugLog.write("[CKonnekt] could not mute the phone ringer: \(outcome.reason ?? "unknown error")")
        }
        return outcome
    }

    /// Keeps an alert in the store.
    ///
    /// The store is the record of what the phone has shown. An alert that
    /// the phone takes away is taken out of the store as well.
    ///
    /// This is not private, because the self-test feeds it an alert from the
    /// phone and looks at what the store kept.
    ///
    /// The answer says whether the alert has to be shown. A phone repeats the
    /// alerts in its shade every time the Mac asks for them, so an alert the
    /// Mac has already shown is not shown again. Only an alert that is new,
    /// or whose words changed, is worth a banner.
    @discardableResult
    func record(
        _ alert: PhoneAlert,
        from deviceId: String = "",
        receivedAt: Date = Date.now
    ) -> Bool {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let existing = stored.first {
            $0.notificationId == alert.id && $0.deviceId == deviceId
        }
        let cacheKey = notificationRecordKey(deviceId: deviceId, notificationId: alert.id)

        if alert.isCancelled {
            notificationMirroredAt.removeValue(forKey: cacheKey)
            notificationRetirementCandidates.remove(cacheKey)
            automaticallyCopiedNotificationCodes.removeValue(forKey: cacheKey)
            guard let existing else { return false }
            context.delete(existing)
            try? context.save()
            return false
        }

        notificationMirroredAt[cacheKey] = receivedAt
        // The phone still has this alert, so it is not gone after all.
        notificationRetirementCandidates.remove(cacheKey)

        // The app is remembered, so the settings screen can list the apps
        // that have sent alerts.
        remember(appNamed: alert.appName, from: deviceId)

        let record = existing ?? PhoneNotification(notificationId: alert.id, deviceId: deviceId)
        if existing == nil {
            context.insert(record)
        }
        if deviceId.isEmpty == false {
            record.deviceId = deviceId
        }
        // A new version of the alert has its own secret, so what the user
        // chose to see is forgotten.
        let hasNewWords = record.title != alert.title
            || record.text != alert.text
            || record.conversation != alert.conversation
        if hasNewWords {
            record.isRevealed = false
        }
        record.appName = alert.appName
        record.title = alert.title
        record.text = alert.text
        record.conversation = alert.conversation
        record.groupName = alert.groupName
        record.timestamp = alert.timestamp ?? Date.now
        record.actionTitles = alert.actionTitles
        record.replyId = alert.replyId
        try? context.save()

        if copiesVerificationCodesAutomatically,
           let code = VerificationCode.find(in: alert),
           automaticallyCopiedNotificationCodes[cacheKey] != code {
            automaticallyCopiedNotificationCodes[cacheKey] = code
            copyVerificationCode(code, from: deviceId)
        }

        return existing == nil || hasNewWords
    }

    /// Starts a fresh snapshot of the phone's current alerts.
    ///
    /// The phone answers a request with the alerts still in its shade. Rows
    /// kept from an earlier link are retired unless the new answer contains
    /// them again. A response can arrive before this event is handled, so the
    /// receive time is used instead of the order of the two events.
    ///
    /// An alert that is missing from one answer may still be on the phone:
    /// the answer may simply not have carried it yet. So the first answer
    /// without an alert only marks it, and the second one retires it. That
    /// keeps a live alert from being taken away and put back every half
    /// minute, which would make the banner sound over and over.
    func beginNotificationRefresh(deviceId: String, requestedAt: Date) {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []

        let stale = stored.filter { row in
            guard row.deviceId == deviceId else { return false }
            let cacheKey = notificationRecordKey(
                deviceId: row.deviceId,
                notificationId: row.notificationId
            )
            let mirroredAt = notificationMirroredAt[cacheKey] ?? .distantPast
            return mirroredAt < requestedAt
        }
        DebugLog.write("[CKonnekt] notification refresh sees \(stored.count) alerts and marks \(stale.count)")

        var retired = 0
        var marked = 0
        for row in stale {
            let notificationId = row.notificationId
            let cacheKey = notificationRecordKey(
                deviceId: row.deviceId,
                notificationId: notificationId
            )
            if notificationRetirementCandidates.contains(cacheKey) {
                // The phone did not carry this alert in the last answer
                // either. It is gone.
                retired += 1
                context.delete(row)
                notificationMirroredAt.removeValue(forKey: cacheKey)
                notificationRetirementCandidates.remove(cacheKey)
                automaticallyCopiedNotificationCodes.removeValue(forKey: cacheKey)
                Task { await presenter.remove(notificationId, from: row.deviceId) }
            } else {
                marked += 1
                notificationRetirementCandidates.insert(cacheKey)
            }
        }
        if retired == 0 && marked == 0 {
            return
        }
        DebugLog.write("[CKonnekt] notification refresh marks \(marked) alerts and retires \(retired)")
        do {
            try context.save()
        } catch {
            DebugLog.write("[CKonnekt] notification refresh could not save: \(error.localizedDescription)")
        }
    }

    /// Asks the phone for the alerts it is showing right now.
    func refreshNotifications() {
        guard let device = selectedDevice, device.status == .connected else { return }
        manager.requestNotifications(from: device.id)
    }

    /// The apps the phone has sent alerts from, newest first.
    ///
    /// The settings screen lists these, so the user can stop one of them.
    func notificationApps() -> [NotificationApp] {
        (try? container.mainContext.fetch(
            FetchDescriptor<NotificationApp>(
                sortBy: [SortDescriptor(\NotificationApp.lastSeen, order: .reverse)]
            )
        )) ?? []
    }

    /// The apps the user has stopped.
    ///
    /// With a phone id, only that phone's choices are returned. Without one,
    /// every blocked app name is returned for tests and global summaries.
    func blockedApps(for deviceId: String? = nil) -> Set<String> {
        let apps = notificationApps().filter { app in
            guard let deviceId else { return true }
            return app.deviceId == deviceId
        }
        return Set(apps.filter(\.isBlocked).map(\.appName))
    }

    /// True when an app's alerts are allowed through.
    func allowsNotifications(for app: NotificationApp) -> Bool {
        app.isBlocked == false
    }

    /// Allows an app's alerts, or blocks them.
    func setAllowed(_ allowed: Bool, for app: NotificationApp) {
        setBlocked(allowed == false, for: app)
    }

    /// Stops an app, or lets it through again.
    func setBlocked(_ blocked: Bool, for app: NotificationApp) {
        app.isBlocked = blocked
        try? container.mainContext.save()
    }

    /// Remembers an app that has sent an alert.
    ///
    /// An app that is already known on the same phone is only marked as seen
    /// again. The same app on another phone gets its own row and its own
    /// block choice.
    private func remember(appNamed appName: String, from deviceId: String) {
        let name = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false else { return }

        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<NotificationApp>())) ?? []
        if let known = stored.first(where: {
            $0.appName == name && $0.deviceId == deviceId
        }) {
            known.lastSeen = Date.now
            try? context.save()
            return
        }
        let app = NotificationApp(appName: name, deviceId: deviceId)
        context.insert(app)
        try? context.save()
    }

    /// The alerts the phone has shown, newest first.
    func alerts() -> [PhoneNotification] {
        let stored = (try? container.mainContext.fetch(
            FetchDescriptor<PhoneNotification>(
                sortBy: [SortDescriptor(\PhoneNotification.timestamp, order: .reverse)]
            )
        )) ?? []
        return stored
    }

    /// One alert, found by the phone that raised it and the phone's local id.
    private func alert(deviceId: String, notificationId: String) -> PhoneNotification? {
        alerts().first {
            $0.deviceId == deviceId && $0.notificationId == notificationId
        }
    }

    /// Sends a reply to an alert on the phone.
    func reply(to alert: PhoneNotification, text: String) {
        guard let replyId = alert.replyId, text.isEmpty == false else { return }
        guard let deviceId = deviceId(for: alert) else { return }
        manager.reply(to: deviceId, replyId: replyId, message: text)
    }

    /// Triggers one of the actions the phone offered on an alert.
    func trigger(action: String, on alert: PhoneNotification) {
        guard let deviceId = deviceId(for: alert) else { return }
        manager.trigger(action: action, notificationId: alert.notificationId, on: deviceId)
    }

    /// Takes an alert away on the phone, and in the app.
    func clear(_ alert: PhoneNotification) {
        if let deviceId = deviceId(for: alert) {
            manager.clearNotification(notificationId: alert.notificationId, on: deviceId)
        }
        let context = container.mainContext
        context.delete(alert)
        let cacheKey = notificationRecordKey(
            deviceId: alert.deviceId,
            notificationId: alert.notificationId
        )
        notificationMirroredAt.removeValue(forKey: cacheKey)
        notificationRetirementCandidates.remove(cacheKey)
        automaticallyCopiedNotificationCodes.removeValue(forKey: cacheKey)
        try? context.save()
        Task { await presenter.remove(alert.notificationId, from: alert.deviceId) }
    }

    /// The phone an alert came from.
    private func deviceId(for alert: PhoneNotification) -> String? {
        guard alert.deviceId.isEmpty == false else { return nil }
        return alert.deviceId
    }

    /// A pairing attempt ended.
    private func finishPairing(
        deviceId: String,
        result: ConnectionManager.PairingResult,
        trustEpoch: UUID
    ) {
        guard pairing?.deviceId == deviceId else { return }
        if let attemptEpoch = pairing?.trustEpoch, attemptEpoch != trustEpoch {
            // A late answer from an earlier attempt must not change the
            // pairing sheet that is open now.
            return
        }
        switch result {
        case .accepted:
            pairing = nil
            isFindPhonePresented = false
        case .rejected:
            pairing?.phase = .rejected
        case .timedOut:
            pairing?.phase = .failed("The phone did not answer.")
        case .failed(let message):
            pairing?.phase = .failed(message)
        }
    }

    /// The device list changed.
    func updateDevices(_ live: [LiveDevice]) {
        // Device-list events can be delivered out of order. The manager
        // rejects a snapshot from an older trust lifecycle, so it cannot put
        // a removed phone back into the paired list.
        //
        // A device the user took out of the list is not put back either.
        //
        // A device that is not paired is only on the list while it is on the
        // network. One that has stopped announcing itself is forgotten, so
        // the list does not fill up with devices that were here once.
        for device in live {
            // A device the user took out is still watched, so the app knows
            // when it leaves the network and can forget it for good.
            noteRemovedSighting(of: device)
        }
        let current = live.filter { candidate in
            guard manager.acceptsDeviceSnapshot(candidate) else { return false }
            guard ignoredDevices[candidate.id] == nil else { return false }
            guard candidate.isPaired == false else { return true }
            guard let seen = candidate.lastSeen else { return false }
            return Date().timeIntervalSince(seen) < Self.deviceLifetime
        }
        // A device that was seen after the search failed proves that the
        // search works. The failure is then old news, and the sheet shows
        // the devices instead of an error that is no longer true.
        if let failedAt = discoveryErrorAt {
            let seenAfter = current.contains { ($0.lastSeen ?? .distantPast) > failedAt }
            if seenAfter { clearDiscoveryError() }
        }
        var merged: [LiveDevice] = []
        for device in current {
            let wasConnected = known[device.id]?.status == .connected
            let device = keepBattery(of: device)
            known[device.id] = device
            merged.append(device)
            // The link came up: ask for what the phone has, so the screens
            // are not empty after a restart.
            if device.isPaired, device.status == .connected, wasConnected == false {
                manager.send(SmsRequests.conversations(), to: device.id)
                manager.send(ContactPackets.allUIDsAndTimestamps(), to: device.id)
                // The phone's file server is asked for, so the Files page can
                // show the phone's folders.
                manager.send(SftpPackets.startBrowsing(), to: device.id)
                // The texts that are still waiting for the phone's own copy
                // of them are asked for. This comes before the queued texts
                // go out, so a text that is on its way is not asked for
                // twice.
                askForTheTextsThatWaited(deviceId: device.id)
                // The texts that waited for this phone go out now. A text
                // that was on the wire is not in this list: the phone may
                // have it, so the Mac never sends it again on its own.
                sendTextsThatWaited(deviceId: device.id)
            }
        }
        // The unpaired devices that are no longer on the network are taken
        // out of the known devices.
        let onTheNetwork = Set(current.map(\.id))
        for (id, entry) in known
        where entry.isPaired == false && onTheNetwork.contains(id) == false {
            known.removeValue(forKey: id)
        }
        sortKnownDevices()
        persist(merged)
        forgetGoneUnpairedDevices()
        // A removed device that has left the network is forgotten, so the
        // list of removed devices stays short.
        pruneRemovedDevices()
    }

    /// How long a device stays in the list after it was last seen.
    ///
    /// A device that is not paired is only a device that was on the network.
    /// When it stops announcing itself, it is gone, and the list says so.
    /// The window is long enough for a peer that is quiet for a while: a
    /// device announces itself again every couple of minutes.
    ///
    /// The same window decides how long a removed device is remembered. It
    /// is kept only while it is still on the network.
    private static let deviceLifetime: TimeInterval = 300

    /// Takes the unpaired devices that are gone out of the store.
    ///
    /// A device that is not paired was only ever a device that was on the
    /// network. When it is gone, its row goes too, so the store does not
    /// keep a list of devices that were here once.
    private func forgetGoneUnpairedDevices() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Device>())) ?? []
        let onTheNetwork = Set(devices.map(\.id))
        for record in stored {
            guard onTheNetwork.contains(record.deviceId) == false else { continue }
            // A paired device is never forgotten. It is the user's.
            guard certificateStore.pinnedCertificate(for: record.deviceId) == nil else { continue }
            context.delete(record)
        }
        try? context.save()
    }

    /// Keeps the last battery the phone told us about.
    ///
    /// The phone sends its battery when the level changes, and not every time
    /// the link comes up. A phone that says nothing about its battery has
    /// not lost it, so the last one is kept. Without this the battery is
    /// unknown for hours after every restart of the app.
    private func keepBattery(of device: LiveDevice) -> LiveDevice {
        guard device.batteryPercent == nil, let last = known[device.id]?.batteryPercent else {
            return device
        }
        var kept = device
        kept.batteryPercent = last
        kept.isCharging = known[device.id]?.isCharging
        return kept
    }

    /// Puts the known phones in order: paired phones first, then by name.
    private func sortKnownDevices() {
        devices = known.values.sorted { lhs, rhs in
            if lhs.isPaired != rhs.isPaired { return lhs.isPaired }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        // Keep a usable target. A selected phone that was removed gives way
        // to another paired phone, while an offline phone stays selected.
        let paired = pairedDevices
        selectedDeviceId = DeviceRouting.selectedDeviceID(
            selected: selectedDeviceId,
            pairedDeviceIDs: paired.map(\.id)
        )

        // The menus are built outside the observation of the model, so they
        // get their own copy of what they need.
        MenuState.shared.update(paired: selectedDevice)
    }

    // MARK: - The device list

    /// The devices the list offers, without the ones the user removed.
    var listedDevices: [LiveDevice] {
        devices.filter { ignoredDevices[$0.id] == nil }
    }

    /// Reads the devices the user asked not to see.
    private static func loadIgnoredDevices() -> [String: String] {
        let stored = UserDefaults.standard.dictionary(forKey: ignoredDevicesKey) ?? [:]
        return stored.reduce(into: [String: String]()) { result, entry in
            guard let name = entry.value as? String else { return }
            result[entry.key] = name
        }
    }

    /// Reads when the devices the user asked not to see were taken out.
    ///
    /// A removal without a time is a removal from before the app kept
    /// times. It is old, and a device that is not on the network is gone.
    private static func loadIgnoredDeviceTimes() -> [String: Date] {
        let stored = UserDefaults.standard.dictionary(forKey: ignoredDeviceTimesKey) ?? [:]
        return stored.reduce(into: [String: Date]()) { result, entry in
            guard let date = entry.value as? Date else { return }
            result[entry.key] = date
        }
    }

    /// Keeps the devices the user asked not to see.
    ///
    /// The list survives a restart, so a device that is still on the network
    /// does not come back on its own.
    private func saveIgnoredDevices() {
        guard Store.isOverridden == false else { return }
        UserDefaults.standard.set(ignoredDevices, forKey: Self.ignoredDevicesKey)
        UserDefaults.standard.set(ignoredDeviceTimes, forKey: Self.ignoredDeviceTimesKey)
    }

    /// Takes a device out of the device list.
    ///
    /// The device stays on the network, so the app remembers that the user
    /// does not want to see it. It is not listed, and it is not written to
    /// the store. The name is kept, so old rows can still say which device
    /// they came from.
    func ignoreDevice(_ deviceId: String) {
        guard deviceId.isEmpty == false else { return }
        // A paired device is not taken out of the list. It is unpaired
        // first, so the trust between the two is ended on purpose.
        guard known[deviceId]?.isPaired != true else { return }
        let name = known[deviceId]?.name ?? ignoredDevices[deviceId] ?? ""
        ignoredDevices[deviceId] = name
        ignoredDeviceTimes[deviceId] = Date()
        removedSightings.removeValue(forKey: deviceId)
        known.removeValue(forKey: deviceId)
        forgetStoredDevice(deviceId)
        saveIgnoredDevices()
        sortKnownDevices()
    }

    /// Puts a removed device back in the device list.
    ///
    /// The device is not on the list until it is heard from again. The
    /// address it was last seen at is enough to reach it now.
    func restoreDevice(_ deviceId: String) {
        guard ignoredDevices.removeValue(forKey: deviceId) != nil else { return }
        ignoredDeviceTimes.removeValue(forKey: deviceId)
        removedSightings.removeValue(forKey: deviceId)
        saveIgnoredDevices()
        if let live = manager.device(id: deviceId) {
            known[deviceId] = live
        }
        sortKnownDevices()
    }

    /// Takes every unpaired device out of the device list.
    ///
    /// A network can hold a lot of devices that are not the user's own. The
    /// paired ones stay, because they are the ones the app works with.
    func removeUnpairedDevices() {
        for device in devices where device.isPaired == false {
            ignoreDevice(device.id)
        }
    }

    /// Forgets every device that was taken out of the list.
    ///
    /// The list of removed devices is kept, so a device can be shown again.
    /// A device that is gone for good does not need to be kept, and the
    /// list of them is only noise.
    func forgetAllRemovedDevices() {
        guard ignoredDevices.isEmpty == false else { return }
        ignoredDevices = [:]
        ignoredDeviceTimes = [:]
        removedSightings = [:]
        saveIgnoredDevices()
    }

    /// Forgets the removed devices that have left the network.
    ///
    /// A removed device is kept only while it is still on the network, so
    /// it does not come straight back. One that has gone is forgotten for
    /// good. The list of removed devices stays short this way, and a device
    /// that was here once does not haunt the panel.
    func pruneRemovedDevices() {
        guard ignoredDevices.isEmpty == false else { return }
        let now = Date()
        var kept: [String: String] = [:]
        var keptTimes: [String: Date] = [:]
        for (id, name) in ignoredDevices {
            let sighting = removedSightings[id]
            let removedAt = ignoredDeviceTimes[id]
            let isStillHere: Bool
            if let sighting, now.timeIntervalSince(sighting) < Self.deviceLifetime {
                // It was on the network a moment ago.
                isStillHere = true
            } else if sighting != nil {
                // It was on the network and is not any more.
                isStillHere = false
            } else if let removedAt, now.timeIntervalSince(removedAt) < Self.deviceLifetime {
                // It was removed a moment ago and has not had the chance to
                // be seen since. Give it a little time.
                isStillHere = true
            } else {
                // It has not been seen in this run, and the removal is old.
                // It is gone.
                isStillHere = false
            }
            guard isStillHere else { continue }
            kept[id] = name
            if let removedAt { keptTimes[id] = removedAt }
        }
        guard kept != ignoredDevices else { return }
        ignoredDevices = kept
        ignoredDeviceTimes = keptTimes
        for id in removedSightings.keys where kept[id] == nil {
            removedSightings.removeValue(forKey: id)
        }
        saveIgnoredDevices()
    }

    /// Notes that a removed device was seen on the network.
    ///
    /// The removal is kept as long as the device is still there. A device
    /// that has gone is forgotten.
    private func noteRemovedSighting(of device: LiveDevice) {
        guard ignoredDevices[device.id] != nil else { return }
        removedSightings[device.id] = device.lastSeen ?? Date()
    }

    /// Removes one device from the store.
    private func forgetStoredDevice(_ deviceId: String) {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Device>())) ?? []
        for record in stored where record.deviceId == deviceId {
            context.delete(record)
        }
        try? context.save()
    }

    /// Reads the phones we knew about the last time the app ran.
    private func loadKnownDevices() {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Device>())) ?? []
        for device in stored {
            // A device the user took out of the list is not put back.
            guard ignoredDevices[device.deviceId] == nil else { continue }
            known[device.deviceId] = LiveDevice(
                id: device.deviceId,
                name: device.name,
                type: device.type,
                protocolVersion: device.protocolVersion,
                status: .offline,
                isPaired: certificateStore.pinnedCertificate(for: device.deviceId) != nil,
                lastSeen: device.lastSeen,
                batteryPercent: device.batteryPercent,
                isCharging: device.isCharging
            )
        }
        sortKnownDevices()
    }

    /// Gives old unowned rows to the only paired phone.
    ///
    /// Rows made before CKonnekt knew about more than one phone have no
    /// device id. If exactly one phone is paired, the old rows can safely
    /// belong to it. With two or more paired phones the ownership is
    /// ambiguous, so the rows stay unowned and are never claimed by a
    /// packet merely because it arrived first.
    private func adoptLegacyOwnershipIfUnambiguous() {
        let pairedIds = pairedDevices.map(\.id)
        guard pairedIds.count == 1 else { return }
        let deviceId = pairedIds[0]
        let context = container.mainContext
        var changed = false

        for thread in (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        where thread.deviceId.isEmpty {
            thread.deviceId = deviceId
            changed = true
        }
        for contact in (try? context.fetch(FetchDescriptor<Contact>())) ?? []
        where contact.deviceId.isEmpty {
            contact.deviceId = deviceId
            changed = true
        }
        for call in (try? context.fetch(FetchDescriptor<CallRecord>())) ?? []
        where call.deviceId.isEmpty {
            call.deviceId = deviceId
            changed = true
        }
        for notification in (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        where notification.deviceId.isEmpty {
            notification.deviceId = deviceId
            changed = true
        }
        for app in (try? context.fetch(FetchDescriptor<NotificationApp>())) ?? []
        where app.deviceId.isEmpty {
            app.deviceId = deviceId
            changed = true
        }
        for entry in (try? context.fetch(FetchDescriptor<ClipboardEntry>())) ?? []
        where entry.deviceId.isEmpty && entry.source == "phone" {
            entry.deviceId = deviceId
            changed = true
        }
        for transfer in (try? context.fetch(FetchDescriptor<Transfer>())) ?? []
        where transfer.deviceId.isEmpty {
            transfer.deviceId = deviceId
            changed = true
        }

        if changed {
            try? context.save()
            reloadContacts()
        }
    }

    /// Tells the connection manager where the phones were last seen.
    ///
    /// The phone's mDNS record goes stale now and then, so the address from
    /// last time is a way back to it. A device the user took out of the list
    /// is left alone, so the app does not reach for it either.
    private func rememberKnownAddresses() {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Device>())) ?? []
        for device in stored where device.host.isEmpty == false {
            guard ignoredDevices[device.deviceId] == nil else { continue }
            manager.remember(
                host: device.host,
                port: UInt16(clamping: device.port),
                name: device.name,
                type: device.type,
                for: device.deviceId
            )
        }
    }

    /// Writes the phones we know about to the store, so the next launch
    /// starts with them on screen.
    private func persist(_ live: [LiveDevice]) {
        guard live.isEmpty == false else { return }
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Device>())) ?? []
        var records: [String: Device] = [:]
        for record in stored { records[record.deviceId] = record }

        for device in live {
            let record: Device
            if let existing = records[device.id] {
                record = existing
            } else {
                record = Device(
                    deviceId: device.id,
                    name: device.name,
                    type: device.type,
                    protocolVersion: device.protocolVersion
                )
                context.insert(record)
                records[device.id] = record
            }
            record.name = device.name
            record.type = device.type
            record.protocolVersion = device.protocolVersion
            if device.host.isEmpty == false {
                record.host = device.host
                record.port = Int(device.port)
            }
            record.isReachable = device.status == .connected
            record.batteryPercent = device.batteryPercent
            record.isCharging = device.isCharging
            record.lastSeen = device.lastSeen
        }
        try? context.save()
    }
}
