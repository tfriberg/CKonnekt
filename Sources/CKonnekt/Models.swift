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
        type: String = "phone",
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

    init(threadId: String, address: String, contactName: String = "") {
        self.threadId = threadId
        self.address = address
        self.contactName = contactName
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
    /// When the message was sent.
    var date: Date = Date.now
    /// Whether the message was sent from the Mac.
    var isOutgoing: Bool = false
    /// Whether the message has been read.
    var isRead: Bool = true
    /// The subscription the message came in on, for phones with two SIMs.
    var subscriptionId: String = ""
    /// Where a message the Mac sent stands: `sending`, `sent` or `failed`.
    ///
    /// A message from the phone is `sent` from the start. A message the Mac
    /// sent is `sending` until the phone echoes it back.
    var deliveryState: String = "sent"
    /// The phone's id for a message the Mac sent, once the phone echoed it.
    var phoneId: String = ""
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
        self.isOutgoing = isOutgoing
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
    /// When the alert arrived.
    var timestamp: Date = Date.now
    /// The actions the phone offers, in order.
    var actionTitles: [String] = []
    /// The id the phone uses for an inline reply, when it offers one.
    var replyId: String? = nil
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(notificationId: String, deviceId: String = "", appName: String = "", title: String = "", text: String = "") {
        self.notificationId = notificationId
        self.deviceId = deviceId
        self.appName = appName
        self.title = title
        self.text = text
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
    /// Whether the user has stopped this app.
    var isBlocked: Bool = false
    /// When the app last sent an alert.
    var lastSeen: Date = Date.now
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(appName: String, isBlocked: Bool = false) {
        self.appName = appName
        self.isBlocked = isBlocked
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

    init(uid: String, name: String = "", number: String = "", numbers: [String] = [], timestamp: Int = 0) {
        self.uid = uid
        self.name = name
        self.number = number
        self.numbers = numbers.isEmpty ? (number.isEmpty ? [] : [number]) : numbers
        self.timestamp = timestamp
    }
}

extension Contact {
    /// The contact as the search for a recipient looks at it.
    var entry: ContactEntry {
        ContactEntry(id: uid, name: name, numbers: numbers.isEmpty ? [number] : numbers)
    }
}

/// One call the phone has reported.
///
/// The protocol has no packet for the phone's call log. The phone reports
/// calls as they happen, and this is what the Mac has seen.
@Model
final class CallRecord {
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
    /// When the call started.
    var date: Date = Date.now
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(number: String = "", contactName: String = "", kind: String = "missed", date: Date = Date.now) {
        self.number = number
        self.contactName = contactName
        self.kind = kind
        self.date = date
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
    /// Where it came from: `mac` or `phone`.
    var source: String = "mac"
    /// The picture, for an image entry.
    var imageData: Data?
    /// When it was copied.
    var timestamp: Date = Date.now
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(kind: String = "text", content: String = "", source: String = "mac", imageData: Data? = nil) {
        self.kind = kind
        self.content = content
        self.source = source
        self.imageData = imageData
    }
}

/// A file moving to or from the phone.
@Model
final class Transfer {
    /// The phone's id for the transfer.
    var transferId: String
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

    init(transferId: String, filename: String = "", direction: String = "toPhone") {
        self.transferId = transferId
        self.filename = filename
        self.direction = direction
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
    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    /// The phones we know about. The paired one comes first.
    private(set) var devices: [LiveDevice] = []
    /// True while the Find Phone sheet is open.
    var isFindPhonePresented = false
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
    /// What the message field of the sheet starts with.
    ///
    /// The snapshot mode puts a long text in here, so the sheet can be seen
    /// with more text than the field has room for.
    var composeTextPreset = ""
    /// The phone being paired with. Nil while the sheet lists phones.
    var pairing: PairingSheetState?
    /// Why the search for phones failed, when it did.
    private(set) var discoveryError: String?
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
    /// How often the phone may be made to ring.
    @ObservationIgnored private var ringPolicy = RingPolicy()

    init(
        container: ModelContainer,
        certificateStore: CertificateStore = .shared,
        notificationIconCache: NotificationIconCache? = nil
    ) {
        self.container = container
        self.certificateStore = certificateStore
        self.notificationIconCache = notificationIconCache ?? Self.defaultNotificationIconCache()
        self.copiesVerificationCodesAutomatically = Store.isOverridden
            ? false
            : UserDefaults.standard.bool(forKey: Self.copyVerificationCodesKey)
        self.notificationSuppression = Store.isOverridden
            ? nil
            : Self.loadNotificationSuppression()
        advertisedRemoteKeyboardState = MacAccessibility.isTrusted
        // What the user does with a notification goes back to the phone.
        presenter.onReply = { [weak self] id, text in
            guard let self, let alert = self.alerts().first(where: { $0.notificationId == id })
            else { return }
            self.reply(to: alert, text: text)
        }
        presenter.onAction = { [weak self] id, title in
            guard let self, let alert = self.alerts().first(where: { $0.notificationId == id })
            else { return }
            self.trigger(action: title, on: alert)
        }
        presenter.onDismiss = { [weak self] id in
            guard let self, let alert = self.alerts().first(where: { $0.notificationId == id })
            else { return }
            self.clear(alert)
        }
        presenter.onOpen = { [weak self] id in
            guard let self else { return }
            self.sidebar = .notifications
            self.selection = nil
        }
        presenter.onCopyCode = { [weak self] _, code in
            self?.copyVerificationCode(code)
        }
        presenter.onMuteRinger = { [weak self] in
            _ = self?.muteRinger()
        }
        // The menu bar is an AppKit status item, so it asks the model what
        // it should show and what it should do.
        MenuState.shared.snapshot = { [weak self] in self?.menuSnapshot() ?? MenuSnapshot() }
        MenuState.shared.sendClipboard = { [weak self] in self?.sendClipboardNow() }
        MenuState.shared.sendFiles = { [weak self] files in self?.sendFiles(files) }
        loadKnownDevices()
        // The store can hold two rows for one number, from before the app
        // knew they were the same. They are put together.
        mergeDuplicateThreads()
        refreshContactsIfNeeded()
        // A text that was on its way when the app was closed never got an
        // echo, so it is called failed instead of waiting forever.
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
    /// macOS does not allow an ad-hoc app to use Notification Center. The
    /// build writes this into the app's Info.plist so the settings screen
    /// can explain the block instead of sending the user to a setting that
    /// is not there.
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
        return NotificationIconCache(
            directory: folder.appending(path: "NotificationIcons", directoryHint: .isDirectory)
        )
    }

    /// Reads the quiet period saved by an earlier app session.
    private static func loadNotificationSuppression() -> NotificationSuppression? {
        guard Store.isOverridden == false,
              let data = UserDefaults.standard.data(forKey: notificationSuppressionKey),
              let suppression = try? JSONDecoder().decode(NotificationSuppression.self, from: data)
        else { return nil }
        return suppression.isActive() ? suppression : nil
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
    func menuSnapshot() -> MenuSnapshot {
        var snapshot = MenuSnapshot()
        snapshot.canSendClipboard = canSendClipboard
        guard let device = primaryDevice else { return snapshot }
        snapshot.hasPhone = true
        snapshot.phoneName = device.name
        var parts: [String] = []
        switch device.status {
        case .connected: parts.append("Connected")
        case .connecting, .discovered: parts.append("Connecting…")
        case .offline: parts.append("Offline")
        }
        if let percent = device.batteryPercent {
            parts.append(device.isCharging == true ? "Charging \(percent)%" : "\(percent)%")
        } else {
            parts.append("Battery unknown")
        }
        snapshot.phoneSummary = parts.joined(separator: " · ")
        return snapshot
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

    /// The phone the dashboard shows: the paired one, or the first we know.
    var primaryDevice: LiveDevice? {
        devices.first(where: \.isPaired) ?? devices.first
    }

    /// The phone that is paired, when there is one.
    var pairedDevice: LiveDevice? {
        devices.first(where: \.isPaired)
    }

    // MARK: - Finding and pairing

    /// Opens the sheet that looks for phones.
    func showFindPhone() {
        pairing = nil
        isFindPhonePresented = true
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
        pairing = PairingSheetState(deviceId: device.id, name: device.name, phase: .waiting)
        manager.pair(with: device.id)
    }

    /// Asks the phone again after it turned the request down.
    func retryPairing() {
        guard let pairing else { return }
        self.pairing = PairingSheetState(deviceId: pairing.deviceId, name: pairing.name, phase: .waiting)
        manager.pair(with: pairing.deviceId)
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

    /// Forgets a phone, and stops trusting it.
    func unpair(deviceId: String) {
        manager.unpair(with: deviceId)
    }

    /// Makes the phone ring, so it can be found in the room.
    ///
    /// A second ring within five seconds is ignored: the phone is already
    /// ringing, and the user is looking for it.
    @discardableResult
    func ring(deviceId: String) -> Bool {
        guard ringPolicy.canRing() else { return false }
        ringPolicy = ringPolicy.ringing()
        manager.ring(deviceId: deviceId)
        return true
    }

    // MARK: - Clipboard

    /// What is on the Mac clipboard right now.
    ///
    /// The Clipboard page shows it, so the user can see what is waiting to
    /// be pasted on the phone before sending it.
    private(set) var clipboardNow = ClipboardNow()
    /// What the user is told after the clipboard went to the phone.
    var clipboardNotice: String?
    /// The last text that went to the phone, so the self-test can tell what
    /// was sent and what was not.
    private(set) var lastClipboardSent: String?
    /// The last text the phone sent, so it is not sent straight back.
    private var lastTextFromPhone = ""

    /// Sends what is on the Mac clipboard now, when there is text or an image.
    ///
    /// The menu bar calls this, and so does the Clipboard page. It returns
    /// false when there is nothing to send, so the action can say why.
    @discardableResult
    func sendClipboardNow() -> Bool {
        if let text = pasteboard.string(forType: .string), text.isEmpty == false {
            return sendClipboardText(text)
        }
        return sendClipboardImage()
    }

    /// Sends one entry of the clipboard history to the phone.
    ///
    /// The entry does not have to be on the Mac clipboard right now: it can
    /// be something that was copied an hour ago.
    @discardableResult
    func sendClipboardEntry(_ entry: ClipboardEntry) -> Bool {
        if entry.kind == "image", let data = entry.imageData {
            return sendImageToPhone(data, filename: entry.content)
        }
        return sendClipboardText(entry.content)
    }

    /// True when the Mac clipboard has text or an image to send.
    var canSendClipboard: Bool {
        if let text = pasteboard.string(forType: .string), text.isEmpty == false { return true }
        return ClipboardImage.hasImage(pasteboard)
    }

    /// Sends text to the phone.
    ///
    /// This is the one way the Mac clipboard goes to the phone, so it is
    /// only called when the user asks for it.
    @discardableResult
    private func sendClipboardText(_ text: String) -> Bool {
        guard text.isEmpty == false else { return false }
        guard let device = pairedDevice else { return false }
        manager.send(ClipboardPackets.text(text), to: device.id)
        lastClipboardSent = text
        clipboardNotice = "Sent to \(device.name). Paste it on your phone."
        return true
    }

    /// Sends the image on the Mac clipboard to the phone.
    ///
    /// The protocol has a packet for an image on the clipboard, and a phone
    /// that takes one gets it that way. The phone's own clipboard plugin
    /// takes text only, so the image goes to it as a shared file, which it
    /// can open and pass on.
    @discardableResult
    func sendClipboardImage() -> Bool {
        guard let data = ClipboardImage.pngData(from: pasteboard) else { return false }
        return sendImageToPhone(data, filename: ClipboardImage.filename())
    }

    /// Sends a picture to the phone.
    @discardableResult
    private func sendImageToPhone(_ data: Data, filename: String) -> Bool {
        guard let device = pairedDevice else { return false }
        if manager.accepts(NetworkPacket.PacketType.clipboardFile.rawValue, from: device.id) {
            manager.sendClipboardFile(data: data, filename: filename, to: device.id)
        } else {
            shareImageFile(data: data, filename: filename)
        }
        clipboardNotice = "Sent to \(device.name). Open it on your phone."
        return true
    }

    /// Sends an image to the phone as a shared file.
    ///
    /// The file is written to the app's own temporary folder first, because
    /// the bytes go over the wire from there.
    private func shareImageFile(data: Data, filename: String) {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: filename)
        guard (try? data.write(to: file)) != nil else { return }
        sendFile(at: file)
    }

    /// Puts an image from the phone on the Mac clipboard.
    func applyClipboardImage(_ data: Data, name: String) {
        guard data.isEmpty == false else { return }
        pasteboard.clearContents()
        pasteboard.setData(data, forType: .png)
        clipboardSync.rememberWrite(changeCount: pasteboard.changeCount)
        lastChangeCount = pasteboard.changeCount
        clipboardNow = ClipboardNow(text: "", image: data)
        keepClipboard(ClipboardEntry(kind: "image", content: name, source: "phone", imageData: data))
    }

    /// Puts text from the phone on the Mac clipboard.
    ///
    /// The text is not sent back to the phone, and it is remembered so the
    /// phone is not sent its own words when it asks for the Mac clipboard.
    ///
    /// This is not private, because the self-test feeds it the phone's
    /// clipboard packet.
    func applyClipboard(from phone: String) {
        guard phone.isEmpty == false else { return }
        pasteboard.clearContents()
        pasteboard.setString(phone, forType: .string)
        clipboardSync.rememberWrite(changeCount: pasteboard.changeCount)
        lastChangeCount = pasteboard.changeCount
        lastTextFromPhone = phone
        clipboardNow = ClipboardNow(text: phone, image: nil)
        keepClipboard(ClipboardEntry(kind: "text", content: phone, source: "phone"))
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
    }

    /// Puts an entry at the top of the clipboard list, keeping the newest
    /// twenty.
    func keepClipboard(_ entry: ClipboardEntry) {
        let context = container.mainContext
        context.insert(entry)
        let stored = (try? context.fetch(
            FetchDescriptor<ClipboardEntry>(
                sortBy: [SortDescriptor(\ClipboardEntry.timestamp, order: .reverse)]
            )
        )) ?? []
        for old in stored.dropFirst(20) { context.delete(old) }
        try? context.save()
    }

    /// Notices a change on the Mac clipboard and keeps it in the history.
    ///
    /// The change is only remembered here. It does not go to the phone: the
    /// clipboard goes to the phone when the user asks for it, so nothing on
    /// this Mac leaves it by accident.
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
        clipboardNotice = nil
        if clipboardNow.hasText {
            keepClipboard(ClipboardEntry(kind: "text", content: clipboardNow.text, source: "mac"))
            return
        }
        // A picture with no text on it is an image to keep.
        guard let data = clipboardNow.image else { return }
        keepClipboard(ClipboardEntry(kind: "image", content: ClipboardImage.filename(), source: "mac", imageData: data))
    }

    /// The phone asked for the Mac clipboard.
    ///
    /// The request is the connect packet with `send` turned on, and the
    /// answer is the same text the user would send by hand. The phone's own
    /// words are not sent back: the phone knows them.
    ///
    /// This is not private, because the self-test asks for the clipboard the
    /// way the phone does.
    func answerClipboardRequest() {
        guard let text = pasteboard.string(forType: .string), text.isEmpty == false else {
            sendClipboardImage()
            return
        }
        guard text != lastTextFromPhone else { return }
        sendClipboardText(text)
    }

    // MARK: - Texts

    /// The thread the user has open, so a new message there is not unread.
    var openThreadId: String?

    /// Asks the phone for its conversations.
    func requestConversations() {
        guard let device = pairedDevice else { return }
        manager.send(SmsRequests.conversations(), to: device.id)
    }

    /// Asks the phone for the messages in one conversation.
    func openConversation(_ thread: MessageThread) {
        openThreadId = thread.threadId
        markRead(thread)
        guard let device = pairedDevice else { return }
        // A conversation the Mac started has no id on the phone yet, so there
        // is nothing to ask for yet. A conversation the phone knows by two
        // ids is asked for by both, so no message is left out.
        for id in thread.remoteThreadIds {
            manager.send(SmsRequests.conversation(threadId: id), to: device.id)
        }
    }

    /// Sends a text to the number the thread is with.
    ///
    /// The bubble is in the store before the packet goes out, so the message
    /// shows at once with a sending state. The phone's echo turns it into a
    /// sent message.
    ///
    /// A packet that never went out is called failed at once, and a text the
    /// phone never echoes is called failed after a while, so no bubble waits
    /// for an answer that will never come.
    @discardableResult
    func sendText(_ text: String, to thread: MessageThread) -> Bool {
        guard SmsCompose.canSend(text) else { return false }
        guard thread.address.isEmpty == false else { return false }
        let body = SmsCompose.body(text)
        let message = Message(messageId: UUID().uuidString, body: body, isOutgoing: true)
        message.deliveryState = SmsDelivery.sending.rawValue
        message.thread = thread
        message.isRead = true
        thread.snippet = body
        thread.lastMessageDate = Date.now

        let context = container.mainContext
        context.insert(message)
        try? context.save()

        putOnTheWire(message, to: thread)
        return true
    }

    /// Sends a text again that did not go out.
    @discardableResult
    func retry(_ message: Message) -> Bool {
        guard message.isOutgoing else { return false }
        guard let thread = message.thread else { return false }
        guard thread.address.isEmpty == false else { return false }
        message.deliveryState = SmsDelivery.sending.rawValue
        message.phoneId = ""
        message.date = Date.now
        try? container.mainContext.save()
        putOnTheWire(message, to: thread)
        return true
    }

    /// Puts a text on the wire and watches it until the phone answers.
    private func putOnTheWire(_ message: Message, to thread: MessageThread) {
        guard let device = pairedDevice else {
            callFailed(message, reason: SendOutcome.noPhone.reason)
            return
        }
        let outcome = manager.send(
            SmsRequests.send(address: thread.address, body: message.body),
            to: device.id
        )
        switch outcome {
        case .sent:
            watch(message, after: SmsDelivery.timeout)
        case .noPhone, .linkNotReady:
            callFailed(message, reason: outcome.reason)
        }
    }

    /// Calls a text failed, so the user sees that it did not go out.
    private func callFailed(_ message: Message, reason: String?) {
        message.deliveryState = SmsDelivery.failed.rawValue
        try? container.mainContext.save()
        DebugLog.write("[CKonnekt] the text did not go out: \(reason ?? "unknown reason")")
    }

    /// Waits for the phone's echo of a text.
    ///
    /// The phone does not say that a text did not go out, so a text that is
    /// not echoed in time is called failed, and the user can send it again.
    private func watch(_ message: Message, after seconds: TimeInterval) {
        let id = message.uid
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self else { return }
            self.expire(id)
        }
    }

    /// Calls a text failed when the phone has not echoed it in time.
    private func expire(_ id: UUID) {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Message>())) ?? []
        guard let message = stored.first(where: { $0.uid == id }) else { return }
        let state = SmsDelivery.state(
            now: message.deliveryState,
            waited: Date.now.timeIntervalSince(message.date),
            confirmed: message.phoneId.isEmpty == false
        )
        guard state != message.deliveryState else { return }
        message.deliveryState = state
        try? context.save()
        DebugLog.write("[CKonnekt] the phone did not echo the text: \(message.body)")
    }

    /// Looks after the texts that were on their way.
    ///
    /// A text the phone never echoes is called failed, so no bubble waits
    /// forever. Texts that were on their way when the app was closed are
    /// looked at too, with the time they have already waited.
    func lookAfterTextsOnTheirWay() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Message>())) ?? []
        var changed = false
        for message in stored where SmsDelivery.isWaiting(message.deliveryState) {
            let waited = Date.now.timeIntervalSince(message.date)
            let state = SmsDelivery.state(
                now: message.deliveryState,
                waited: waited,
                confirmed: message.phoneId.isEmpty == false
            )
            if state != message.deliveryState {
                message.deliveryState = state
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

    /// The conversation with a number, made when there is none yet.
    ///
    /// The compose sheet starts a conversation with a number the phone has
    /// never listed, so the thread has to exist before the first text.
    func conversation(with address: String) -> MessageThread {
        let number = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        if let found = stored.first(where: {
            $0.address == number || $0.threadId == number || PhoneNumber.same($0.address, number)
        }) {
            return found
        }
        let thread = MessageThread(threadId: number, address: number)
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
    func merge(_ messages: [SmsMessage], threadId fallbackThreadId: String = "") {
        guard messages.isEmpty == false else { return }
        let context = container.mainContext
        var stored = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []

        for incoming in messages {
            let remoteId = incoming.threadId.isEmpty ? fallbackThreadId : incoming.threadId
            guard remoteId.isEmpty == false else { continue }

            // The phone's echo of a message the Mac sent: the bubble is
            // already there, waiting to be confirmed. The phone may know the
            // conversation by an id the Mac does not have yet, so the bubble
            // finds its conversation first.
            if incoming.isOutgoing,
               let pending = pendingMessage(body: incoming.body, address: incoming.address, in: stored) {
                // The phone's own account of the text: sent, on its way out,
                // or failed. A text the phone could not send is called failed
                // here too, instead of waiting for an echo that never comes.
                pending.deliveryState = incoming.deliveryState ?? SmsDelivery.sent.rawValue
                pending.phoneId = incoming.id
                if let date = incoming.date { pending.date = date }
                if let thread = pending.thread {
                    thread.remember(phoneThreadId: remoteId)
                    if incoming.address.isEmpty == false {
                        thread.address = PhoneNumber.preferred(thread.address, incoming.address)
                    }
                }
                continue
            }

            let thread: MessageThread
            if let found = stored.first(where: {
                $0.phoneThreadIds.contains(remoteId) || $0.threadId == remoteId
            }) {
                thread = found
            } else if incoming.address.isEmpty == false,
                      let found = stored.first(where: {
                          PhoneNumber.same($0.address, incoming.address)
                      }) {
                // The phone knows the conversation by another number, written
                // in another way. It is the same conversation.
                thread = found
            } else {
                thread = MessageThread(threadId: remoteId, address: incoming.address)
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
                thread.contactName = contactName(for: incoming.address)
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
                existing.date = messageDate
                existing.deliveryState = incoming.deliveryState ?? SmsDelivery.sent.rawValue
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
            message.deliveryState = incoming.deliveryState ?? SmsDelivery.sent.rawValue
            message.isRead = incoming.isRead
            message.subscriptionId = incoming.subscriptionId
            message.phoneId = incoming.id
            message.thread = thread
            context.insert(message)
            mergeAttachments(incoming.attachments, into: message)

            if incoming.isOutgoing == false, incoming.isRead == false,
               openThreadId != thread.threadId {
                thread.unreadCount += 1
            }
        }
        try? context.save()
        // One number is one row in the list, even when the phone knows it
        // by two ids.
        mergeDuplicateThreads()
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
        guard let device = pairedDevice else { return }

        let packet = SmsRequests.attachment(
            partId: attachment.partId,
            uniqueIdentifier: attachment.uniqueIdentifier
        )
        let outcome = manager.send(packet, to: device.id)
        if outcome.isSent {
            requestedAttachmentIds.insert(attachment.uid)
        }
    }

    /// Puts the full picture the phone sent into its attachment.
    func applySmsAttachment(uniqueIdentifier: String, data: Data) {
        guard uniqueIdentifier.isEmpty == false, data.isEmpty == false else { return }
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageAttachment>())) ?? []
        guard let attachment = stored.first(where: {
            $0.data == nil
                && ($0.uniqueIdentifier == uniqueIdentifier || $0.filename == uniqueIdentifier)
        }) else { return }
        attachment.data = data
        try? context.save()
        requestedAttachmentIds.remove(attachment.uid)
    }

    /// The bubble the Mac drew for a message that is on its way to the phone.
    ///
    /// The conversation with the same number is the right one, because the
    /// same words can be on their way to two people at once.
    ///
    /// A bubble the phone has not confirmed yet is found, whether it is still
    /// waiting or was called failed for waiting too long. A late echo still
    /// belongs to that bubble, instead of making a second one.
    private func pendingMessage(body: String, address: String, in threads: [MessageThread]) -> Message? {
        let waiting = threads.flatMap { thread in
            thread.messages
                .filter {
                    $0.isOutgoing
                    && $0.phoneId.isEmpty
                    && $0.body == body
                    && ($0.deliveryState == SmsDelivery.sending.rawValue
                        || $0.deliveryState == SmsDelivery.failed.rawValue)
                }
                .map { (thread: thread, message: $0) }
        }
        if address.isEmpty == false,
           let found = waiting.first(where: { PhoneNumber.same($0.thread.address, address) }) {
            return found.message
        }
        return waiting.first?.message
    }

    /// The name of the contact with this number, when the phone's contacts
    /// have it.
    ///
    /// The phone writes the number one way and the conversation another, so
    /// every number of every contact is looked at.
    private func contactName(for address: String) -> String {
        guard address.isEmpty == false else { return "" }
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Contact>())) ?? []
        for contact in stored {
            let numbers = contact.numbers.isEmpty ? [contact.number] : contact.numbers
            for number in numbers where PhoneNumber.same(number, address) {
                return contact.name
            }
        }
        return ""
    }

    /// The contacts that fit what the user is typing.
    ///
    /// The recipient field of the sheet for a new text offers these, the
    /// best fits first. The whole book is never offered: the search needs
    /// enough of a name or a number to be worth looking for.
    func contactRecipients(
        for query: String,
        limit: Int = 6,
        preferredName: String = NSFullUserName()
    ) -> [SmsRecipient] {
        if contactBookLoaded == false { reloadContacts() }
        return ContactSearch.suggestions(
            query: query,
            in: contactBook,
            limit: limit,
            preferredName: preferredName
        ).map(\.recipient)
    }

    /// Reads the contacts of the phone into memory.
    ///
    /// The search for a recipient runs on every keystroke, and the phone
    /// knows a thousand contacts. Reading them from the store every time
    /// would make the field slow, so they are read once and kept until the
    /// phone sends new ones.
    func reloadContacts() {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Contact>())) ?? []
        contactBook = stored.map(\.entry)
        contactBookLoaded = true
    }

    /// Keeps the contacts in memory in step with the phone.
    ///
    /// The phone sends its contacts in batches, and the whole book is not
    /// read again for every batch. The new cards are put in the book that
    /// is already in memory.
    private func remember(_ contacts: [PhoneContact]) {
        guard contactBookLoaded else { return }
        for contact in contacts {
            let numbers = contact.numbers.filter { $0.isEmpty == false }
            let entry = ContactEntry(id: contact.uid, name: contact.name, numbers: numbers)
            if let index = contactBook.firstIndex(where: { $0.id == contact.uid }) {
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
    func recentRecipients(limit: Int = 4) -> [SmsRecipient] {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageThread>(
            sortBy: [SortDescriptor(\MessageThread.lastMessageDate, order: .reverse)]
        ))) ?? []
        return stored.prefix(limit).compactMap { thread in
            guard thread.address.isEmpty == false else { return nil }
            return SmsRecipient(id: thread.threadId, name: thread.title, number: thread.address)
        }
    }

    /// The number of the contact with this name, when the phone's contacts
    /// have it.
    ///
    /// The name is written the way a person writes it, so the case and the
    /// accents are put aside before the names are compared.
    func contactNumber(named name: String) -> String {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard wanted.isEmpty == false else { return "" }
        if contactBookLoaded == false { reloadContacts() }
        let folded = wanted.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        for contact in contactBook {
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
    func nameOfContact(with number: String) -> String {
        guard number.isEmpty == false else { return "" }
        if contactBookLoaded == false { reloadContacts() }
        for contact in contactBook {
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
            guard let twin = kept.first(where: { PhoneNumber.same($0.address, thread.address) }) else {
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

    private func handle(_ event: ConnectionManager.Event) {
        DebugLog.write("[CKonnekt] event: \(event)")
        switch event {
        case .devicesChanged(let live):
            updateDevices(live)
        case .pairRequested(let deviceId, let name):
            // The phone asked to pair with this Mac. The user has to answer.
            guard pairing == nil else { return }
            pairing = PairingSheetState(deviceId: deviceId, name: name, phase: .approvalRequired)
            isFindPhonePresented = true
        case .pairingFinished(let deviceId, let result):
            finishPairing(deviceId: deviceId, result: result)
        case .packet(let deviceId, let packet, let receivedAt):
            handle(packet, from: deviceId, receivedAt: receivedAt)
        case .notificationRefreshRequested(let deviceId, let requestedAt):
            beginNotificationRefresh(deviceId: deviceId, requestedAt: requestedAt)
        case .discoveryFailed(let error):
            discoveryError = error.errorDescription
        case .failure(let error):
            discoveryError = error.errorDescription
        case .transferProgress(_, let transferId, let sent, let total):
            updateTransfer(transferId: transferId, sent: sent, total: total)
        case .transferFinished(_, let transferId, let ok, let message):
            finishTransfer(transferId: transferId, ok: ok, message: message)
        case .clipboardImage(_, let filename, let data):
            applyClipboardImage(data, name: filename)
        case .smsAttachment(_, let uniqueIdentifier, let data):
            applySmsAttachment(uniqueIdentifier: uniqueIdentifier, data: data)
        case .notificationIcon(let deviceId, let notificationId, let hash, let data):
            receiveNotificationIcon(
                deviceId: deviceId,
                notificationId: notificationId,
                hash: hash,
                data: data
            )
        case .notificationIconUnavailable(let deviceId, let notificationId, let hash):
            notificationIconUnavailable(
                deviceId: deviceId,
                notificationId: notificationId,
                hash: hash
            )
        }
    }

    // MARK: - The phone's files

    /// The phone's file server, when it is sharing its files.
    private(set) var fileServer: SftpServer?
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
        guard let device = pairedDevice else { return }
        manager.send(SftpPackets.startBrowsing(), to: device.id)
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
        guard let server = fileServer else { return }
        isReadingPhoneFiles = true
        fileBrowserError = nil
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
                await MainActor.run { self.finishReading(entries: entries, path: path, error: nil) }
            } catch {
                DebugLog.write("[CKonnekt] the folder \(path) could not be read: \(error.localizedDescription)")
                await MainActor.run {
                    self.finishReading(entries: [], path: path, error: error.localizedDescription)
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
        guard let server = fileServer, entry.isDirectory == false else { return }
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
                await MainActor.run { self.finishPulling(name: name, error: nil) }
            } catch {
                DebugLog.write("[CKonnekt] could not take \(entry.path) from the phone: \(error.localizedDescription)")
                await MainActor.run { self.finishPulling(name: name, error: error.localizedDescription) }
            }
        }
    }

    /// The browser has read a folder.
    private func finishReading(entries: [SftpEntry], path: String, error: String?) {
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
    private func finishPulling(name: String, error: String?) {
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
    @ObservationIgnored private var contactTimestamps: [String: Int] = [:]

    /// Asks the phone for its contacts.
    func requestContacts() {
        guard let device = pairedDevice else { return }
        manager.send(ContactPackets.allUIDsAndTimestamps(), to: device.id)
    }

    /// The contacts that have to be asked for.
    ///
    /// A contact is asked for when the Mac does not have it, or has an
    /// older copy of it. A phone can have thousands of contacts, and asking
    /// for all of them every time is slow on both sides.
    func contactsToAsk(uids: [String], timestamps: [String: Int]) -> [String] {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Contact>())) ?? []
        let known = Dictionary(stored.map { ($0.uid, $0) }, uniquingKeysWith: { first, _ in first })
        return uids.filter { uid in
            guard let record = known[uid] else { return true }
            guard let stamp = timestamps[uid] else { return false }
            return record.timestamp != stamp
        }
    }

    /// Takes the contacts the phone sent and puts them in the store.
    ///
    /// Every number of a contact is kept, because a conversation can be with
    /// any of them, and the phone writes a number in more than one way.
    func merge(contacts: [PhoneContact], timestamps: [String: Int] = [:]) {
        guard contacts.isEmpty == false else { return }
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<Contact>())) ?? []
        for contact in contacts {
            let numbers = contact.numbers.filter { $0.isEmpty == false }
            // The list of contacts and the card itself carry the same time,
            // so the card knows when it was written even on its own.
            let stamp = timestamps[contact.uid] ?? contact.timestamp
            if let record = stored.first(where: { $0.uid == contact.uid }) {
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
                    timestamp: stamp
                ))
            }
        }
        try? context.save()
        // The conversations get the name of the contact, now that the phone
        // has told us who the number belongs to.
        nameConversations()
        // The search for a recipient looks at the contacts in memory.
        remember(contacts)
    }

    /// Puts the name of the contact on the conversations with that number.
    private func nameConversations() {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        var changed = false
        for thread in stored {
            let name = contactName(for: thread.address)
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
    func record(call: PhoneCall) {
        // The saved history survives a restart. This timestamp does not, so
        // the Calls page can say whether it has heard from the phone in this
        // session.
        lastCallEventReceivedAt = Date.now
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<CallRecord>())) ?? []
        let number = call.phoneNumber
        let name = call.contactName.isEmpty ? contactName(for: number) : call.contactName

        // The call that is going on with this number, if there is one. The
        // phone can write the same number with and without a country code,
        // so the rows are found by the number itself and not by its text.
        let active = stored
            .filter { $0.isActive && PhoneNumber.same($0.number, number) }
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
            record = makeCall(number: number, name: name, kind: "ringing")
        case .talking:
            record = active ?? makeCall(number: number, name: name, kind: "answered")
            record.kind = "answered"
        case .missedCall:
            // The phone sends the end of a ringing call first, and then the
            // missed-call event. Only the call that ended in this session
            // may become missed; an old row in the store must not change.
            let ended = stored
                .filter {
                    $0.kind == "ended"
                        && recentlyEndedCallIds.contains($0.uid)
                        && PhoneNumber.same($0.number, number)
                }
                .sorted { $0.date > $1.date }
                .first
            record = active ?? ended ?? makeCall(number: number, name: name, kind: "missed")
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
    private func makeCall(number: String, name: String, kind: String) -> CallRecord {
        let record = CallRecord(number: number, contactName: name, kind: kind)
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
        guard pairedDevice != nil else { return }
        for url in urls {
            sendFile(at: url)
        }
    }

    /// Sends a file to the phone.
    ///
    /// The row is in the store before the bytes move, so the Files page shows
    /// the transfer at once.
    @discardableResult
    func sendFile(at url: URL) -> Bool {
        guard let device = pairedDevice else { return false }
        let transferId = UUID().uuidString
        let transfer = Transfer(transferId: transferId, filename: url.lastPathComponent, direction: "toPhone")
        transfer.state = "running"
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        transfer.totalBytes = size
        container.mainContext.insert(transfer)
        try? container.mainContext.save()
        manager.sendFile(at: url, transferId: transferId, to: device.id)
        return true
    }

    /// Takes a file the phone is sending.
    func receiveFile(_ request: ShareRequest, from deviceId: String) {
        let transferId = UUID().uuidString
        let transfer = Transfer(transferId: transferId, filename: request.filename, direction: "fromPhone")
        transfer.state = "running"
        transfer.totalBytes = request.size ?? 0
        container.mainContext.insert(transfer)
        try? container.mainContext.save()
        manager.receiveFile(
            request: request,
            transferId: transferId,
            from: deviceId,
            to: downloadsFolder
        )
    }

    /// Where a file from the phone lands.
    var downloadsFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
    }

    /// Moves a transfer along.
    func updateTransfer(transferId: String, sent: Int, total: Int) {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Transfer>())) ?? []
        guard let transfer = stored.first(where: { $0.transferId == transferId }) else { return }
        if transfer.direction == "toPhone" {
            transfer.bytesSent = sent
        } else {
            transfer.bytesReceived = sent
        }
        if total > 0 { transfer.totalBytes = total }
        try? container.mainContext.save()
    }

    /// Ends a transfer, one way or the other.
    func finishTransfer(transferId: String, ok: Bool, message: String) {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Transfer>())) ?? []
        guard let transfer = stored.first(where: { $0.transferId == transferId }) else { return }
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

    /// Stops a transfer, as far as the app can.
    ///
    /// The socket closes when the phone stops asking for it. The row says
    /// the transfer was cancelled, so it is not left running for ever.
    func cancelTransfer(_ transfer: Transfer) {
        guard transfer.state == "running" || transfer.state == "pending" else { return }
        transfer.state = "cancelled"
        try? container.mainContext.save()
    }

    /// A packet arrived from a phone.
    private func handle(_ packet: NetworkPacket, from deviceId: String, receivedAt: Date) {
        switch packet.type {
        case NetworkPacket.PacketType.notification.rawValue:
            guard let alert = PhoneAlert.parse(packet) else { return }
            let decision = alertDecision(for: alert)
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
                Task { await presenter.remove(alert.id) }
            case .show:
                record(alert, from: deviceId, receivedAt: receivedAt)
                presentNotification(alert, packet: packet, from: deviceId)
            }
        case NetworkPacket.PacketType.contactsResponseUIDsTimestamps.rawValue:
            let uids = ContactPackets.parseUIDs(packet)
            let timestamps = ContactPackets.parseTimestamps(packet)
            contactTimestamps = timestamps
            // Only the contacts the Mac does not have, or has an older copy
            // of, are asked for. A phone can have thousands of contacts.
            let wanted = contactsToAsk(uids: uids, timestamps: timestamps)
            if wanted.isEmpty == false, let device = pairedDevice {
                // The cards come in one packet for every batch, so the
                // packets stay small enough for the phone to answer.
                for batch in ContactPackets.batches(of: wanted) {
                    manager.send(ContactPackets.vCards(uids: batch), to: device.id)
                }
            }
        case NetworkPacket.PacketType.contactsResponseVCards.rawValue:
            merge(contacts: ContactPackets.parseVCards(packet), timestamps: contactTimestamps)
        case NetworkPacket.PacketType.sftp.rawValue:
            if let server = SftpPackets.parse(packet) {
                DebugLog.write("[CKonnekt] the phone shares its files at \(server.host):\(server.port)")
                fileServer = server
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
                receiveFile(request, from: deviceId)
            }
        case NetworkPacket.PacketType.shareRequestUpdate.rawValue:
            if let progress = ShareProgress.parse(packet) {
                updateTransfer(transferId: progress.transferId, sent: progress.bytes, total: progress.total ?? 0)
            }
        case NetworkPacket.PacketType.telephony.rawValue:
            if let call = PhoneCall.parse(packet) {
                // The call goes in the history, so the Calls page has it.
                record(call: call)
                if let notice = call.notice {
                    Task { await presenter.present(call: notice, identifier: call.identifier) }
                } else if call.isCancelled {
                    Task { await presenter.remove(call.identifier) }
                }
            }
        case NetworkPacket.PacketType.clipboard.rawValue:
            // The phone sent its clipboard: it lands on the Mac pasteboard.
            if let text = ClipboardPackets.text(in: packet) {
                applyClipboard(from: text)
            }
        case NetworkPacket.PacketType.clipboardConnect.rawValue:
            // The connect packet carries the phone's clipboard, if it has one.
            if let text = ClipboardPackets.text(in: packet) {
                applyClipboard(from: text)
            }
            // The phone asked for the Mac clipboard. That is the one request
            // that is answered with the Mac clipboard: the user asked for it
            // on the phone.
            if ClipboardPackets.asksForClipboard(in: packet) {
                answerClipboardRequest()
            }
        case NetworkPacket.PacketType.clipboardFile.rawValue:
            manager.receiveClipboardFile(packet: packet, from: deviceId)
        case NetworkPacket.PacketType.mousepadRequest.rawValue:
            guard acceptsRemoteControl(from: deviceId) else { return }
            // Permission may have been granted since the link came up. Tell
            // the phone before the next remote keyboard request is made.
            refreshRemoteControlsPermission()
            guard let request = RemoteInputRequest.parse(packet) else { return }
            switch remoteInput.handle(request) {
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
            merge(
                SmsMessage.parse(packet),
                threadId: packet.string("thread_id") ?? packet.string("threadId") ?? ""
            )
        case NetworkPacket.PacketType.smsAttachmentFile.rawValue:
            manager.receiveSmsAttachment(packet: packet, from: deviceId)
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
    private func acceptsRemoteControl(from deviceId: String) -> Bool {
        let paired = manager.device(id: deviceId)?.isPaired == true
        if paired == false {
            DebugLog.write("[CKonnekt] ignored remote control from an unpaired device")
        }
        return paired
    }

    /// Decides whether a phone alert is shown, recorded quietly, or dropped.
    func alertDecision(for alert: PhoneAlert) -> AlertPolicy.Decision {
        AlertPolicy.decision(
            for: alert,
            blockedApps: blockedApps(),
            isSuppressed: notificationsAreSuppressed()
        )
    }

    /// Shows a phone notification, with its app icon when the icon arrives.
    private func presentNotification(
        _ alert: PhoneAlert,
        packet: NetworkPacket,
        from deviceId: String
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
            manager.receiveNotificationIcon(packet: packet, from: deviceId)
            return
        }

        if let pending = pendingNotificationIcons[key] {
            pendingNotificationIcons[key] = alert
            if let requestedHash,
               pending.payloadHash.flatMap(NotificationIconPayload.normalizedHash) == requestedHash {
                if let iconData = notificationIconCache.data(for: requestedHash) {
                    pendingNotificationIcons.removeValue(forKey: key)
                    Task { await presenter.present(alert, iconData: iconData) }
                }
                return
            }
            // The phone named a different icon but did not send its bytes.
            // The notification is still shown, without an icon.
            pendingNotificationIcons.removeValue(forKey: key)
            Task { await presenter.present(alert) }
            return
        }

        let iconData = requestedHash.flatMap { notificationIconCache.data(for: $0) }
        Task { await presenter.present(alert, iconData: iconData) }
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
        Task { await presenter.present(alert, iconData: iconData) }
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
        Task { await presenter.present(alert, iconData: iconData) }
    }

    /// The key used while one notification is waiting for its app icon.
    private func notificationIconKey(deviceId: String, notificationId: String) -> String {
        deviceId + "|" + notificationId
    }

    /// The likely verification code in a stored phone notification.
    func verificationCode(for alert: PhoneNotification) -> String? {
        VerificationCode.find(
            actionTitles: alert.actionTitles,
            title: alert.title,
            text: alert.text
        )
    }

    /// Copies the likely verification code from a stored phone notification.
    func copyVerificationCode(from alert: PhoneNotification) {
        guard let code = verificationCode(for: alert) else { return }
        copyVerificationCode(code)
    }

    /// Copies a verification code to the Mac clipboard.
    func copyVerificationCode(_ code: String) {
        guard code.isEmpty == false else { return }
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        clipboardSync.rememberWrite(changeCount: pasteboard.changeCount)
        lastChangeCount = pasteboard.changeCount
        clipboardNow = ClipboardNow(text: code, image: nil)
        keepClipboard(ClipboardEntry(kind: "text", content: code, source: "phone"))
        lastCopiedVerificationCode = code
    }

    /// Asks the paired phone to mute its ringer.
    @discardableResult
    func muteRinger() -> SendOutcome {
        guard let device = pairedDevice else { return .noPhone }
        let outcome = manager.muteRinger(deviceId: device.id)
        if outcome.isSent {
            DebugLog.write("[CKonnekt] asked \(device.name) to mute its ringer")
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
    func record(
        _ alert: PhoneAlert,
        from deviceId: String = "",
        receivedAt: Date = Date.now
    ) {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let existing = stored.first { $0.notificationId == alert.id }

        if alert.isCancelled {
            notificationMirroredAt.removeValue(forKey: alert.id)
            automaticallyCopiedNotificationCodes.removeValue(forKey: alert.id)
            guard let existing else { return }
            context.delete(existing)
            try? context.save()
            return
        }

        notificationMirroredAt[alert.id] = receivedAt

        // The app is remembered, so the settings screen can list the apps
        // that have sent alerts.
        remember(appNamed: alert.appName)

        let record = existing ?? PhoneNotification(notificationId: alert.id)
        if existing == nil {
            context.insert(record)
        }
        if deviceId.isEmpty == false {
            record.deviceId = deviceId
        }
        record.appName = alert.appName
        record.title = alert.title
        record.text = alert.text
        record.timestamp = alert.timestamp ?? Date.now
        record.actionTitles = alert.actionTitles
        record.replyId = alert.replyId
        try? context.save()

        if copiesVerificationCodesAutomatically,
           let code = VerificationCode.find(in: alert),
           automaticallyCopiedNotificationCodes[alert.id] != code {
            automaticallyCopiedNotificationCodes[alert.id] = code
            copyVerificationCode(code)
        }
    }

    /// Starts a fresh snapshot of the phone's current alerts.
    ///
    /// The phone answers a request with the alerts still in its shade. Rows
    /// kept from an earlier link are retired unless the new answer contains
    /// them again. A response can arrive before this event is handled, so the
    /// receive time is used instead of the order of the two events.
    func beginNotificationRefresh(deviceId: String, requestedAt: Date) {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let phoneIsPaired = manager.device(id: deviceId)?.isPaired == true

        let stale = stored.filter { row in
            let belongsToPhone = row.deviceId == deviceId
                || (row.deviceId.isEmpty && phoneIsPaired)
            guard belongsToPhone else { return false }
            let mirroredAt = notificationMirroredAt[row.notificationId] ?? .distantPast
            return mirroredAt < requestedAt
        }
        DebugLog.write("[CKonnekt] notification refresh sees \(stored.count) alerts and retires \(stale.count)")

        for row in stale {
            let notificationId = row.notificationId
            context.delete(row)
            notificationMirroredAt.removeValue(forKey: notificationId)
            automaticallyCopiedNotificationCodes.removeValue(forKey: notificationId)
            Task { await presenter.remove(notificationId) }
        }
        if stale.isEmpty == false {
            DebugLog.write("[CKonnekt] notification refresh retires \(stale.count) stale alerts")
            do {
                try context.save()
            } catch {
                DebugLog.write("[CKonnekt] notification refresh could not save: \(error.localizedDescription)")
            }
        }
    }

    /// Asks the phone for the alerts it is showing right now.
    func refreshNotifications() {
        guard let device = pairedDevice, device.status == .connected else { return }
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
    func blockedApps() -> Set<String> {
        Set(notificationApps().filter(\.isBlocked).map(\.appName))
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
    /// An app that is already known is only marked as seen again, so the
    /// list keeps one row per app.
    private func remember(appNamed appName: String) {
        let name = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false else { return }

        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<NotificationApp>())) ?? []
        if let known = stored.first(where: { $0.appName == name }) {
            known.lastSeen = Date.now
            try? context.save()
            return
        }
        let app = NotificationApp(appName: name)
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
        notificationMirroredAt.removeValue(forKey: alert.notificationId)
        automaticallyCopiedNotificationCodes.removeValue(forKey: alert.notificationId)
        try? context.save()
        Task { await presenter.remove(alert.notificationId) }
    }

    /// The phone an alert came from.
    private func deviceId(for alert: PhoneNotification) -> String? {
        if alert.deviceId.isEmpty == false { return alert.deviceId }
        return pairedDevice?.id
    }

    /// A pairing attempt ended.
    private func finishPairing(deviceId: String, result: ConnectionManager.PairingResult) {
        guard pairing?.deviceId == deviceId else { return }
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
        var merged: [LiveDevice] = []
        for device in live {
            let wasConnected = known[device.id]?.status == .connected
            let device = keepBattery(of: device)
            known[device.id] = device
            merged.append(device)
            // The link came up: ask for what the phone has, so the screens
            // are not empty after a restart.
            if device.isPaired, device.status == .connected, wasConnected == false {
                manager.send(SmsRequests.conversations(), to: device.id)
                manager.send(ClipboardPackets.connect(send: true), to: device.id)
                manager.send(ContactPackets.allUIDsAndTimestamps(), to: device.id)
                // The phone's file server is asked for, so the Files page can
                // show the phone's folders.
                manager.send(SftpPackets.startBrowsing(), to: device.id)
            }
        }
        sortKnownDevices()
        persist(merged)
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

    /// Puts the known phones in order: the paired one first, then by name.
    private func sortKnownDevices() {
        devices = known.values.sorted { lhs, rhs in
            if lhs.isPaired != rhs.isPaired { return lhs.isPaired }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        // The menus are built outside the observation of the model, so they
        // get their own copy of what they need.
        MenuState.shared.update(paired: pairedDevice)
    }

    /// Reads the phones we knew about the last time the app ran.
    private func loadKnownDevices() {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Device>())) ?? []
        for device in stored {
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

    /// Tells the connection manager where the phones were last seen.
    ///
    /// The phone's mDNS record goes stale now and then, so the address from
    /// last time is a way back to it.
    private func rememberKnownAddresses() {
        let stored = (try? container.mainContext.fetch(FetchDescriptor<Device>())) ?? []
        for device in stored where device.host.isEmpty == false {
            manager.remember(
                host: device.host,
                port: UInt16(clamping: device.port),
                name: device.name,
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
