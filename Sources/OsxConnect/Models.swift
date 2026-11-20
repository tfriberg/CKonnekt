import Foundation
import OsxConnectKit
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
    var threadId: String
    /// The address the conversation is with.
    var address: String
    /// The name the phone shows for the address.
    var contactName: String = ""
    /// How many messages have not been read.
    var unreadCount: Int = 0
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

/// One thing that was on a clipboard, on either side.
@Model
final class ClipboardEntry {
    /// What kind of thing it is: `text` or `image`.
    var kind: String = "text"
    /// The text, for a text entry.
    var content: String = ""
    /// Where it came from: `mac` or `phone`.
    var source: String = "mac"
    /// When it was copied.
    var timestamp: Date = Date.now
    /// A stable id for links, sync, and the agent CLI.
    var uid: UUID = UUID()

    init(kind: String = "text", content: String = "", source: String = "mac") {
        self.kind = kind
        self.content = content
        self.source = source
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
    case dashboard, messages, calls, notifications, clipboard, files, contacts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .messages: "Messages"
        case .calls: "Calls"
        case .notifications: "Notifications"
        case .clipboard: "Clipboard"
        case .files: "Files"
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
        case .contacts: "person.crop.circle"
        }
    }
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
    /// The phone being paired with. Nil while the sheet lists phones.
    var pairing: PairingSheetState?
    /// Why the search for phones failed, when it did.
    private(set) var discoveryError: String?

    @ObservationIgnored private let certificateStore: CertificateStore
    /// Shows the phone's alerts in Notification Center.
    @ObservationIgnored private let presenter = NotificationPresenter()
    /// The connection to the phones on the network.
    ///
    /// It is made on first use, so the closure that takes its events can
    /// reach back into the model.
    @ObservationIgnored private lazy var manager: ConnectionManager = {
        ConnectionManager(certificateStore: certificateStore) { [weak self] event in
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

    init(container: ModelContainer, certificateStore: CertificateStore = .shared) {
        self.container = container
        self.certificateStore = certificateStore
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
        loadKnownDevices()
    }

    // MARK: - Lifecycle

    /// Starts the connection to the phones on the network.
    func start() {
        guard started == false else { return }
        // The self-test and the snapshots work on a store in /tmp and never
        // touch the network.
        guard SelfTest.requested == false, Snapshot.isRunning == false else { return }
        started = true
        Task { await manager.start() }
        // The phone's alerts show up in Notification Center, so the app
        // needs permission for that. macOS asks once.
        Task { await presenter.requestPermission() }
    }

    /// Stops the connection.
    func stop() {
        manager.stop()
        started = false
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
    func ring(deviceId: String) {
        manager.ring(deviceId: deviceId)
    }

    // MARK: - Events from the network

    private func handle(_ event: ConnectionManager.Event) {
        DebugLog.write("[OsxConnect] event: \(event)")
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
        case .packet(let deviceId, let packet):
            handle(packet, from: deviceId)
        case .discoveryFailed(let error):
            discoveryError = error.errorDescription
        case .failure(let error):
            discoveryError = error.errorDescription
        }
    }

    /// A packet arrived from a phone.
    private func handle(_ packet: NetworkPacket, from deviceId: String) {
        switch packet.type {
        case NetworkPacket.PacketType.notification.rawValue:
            guard let alert = PhoneAlert.parse(packet) else { return }
            // An app the user has stopped does not reach the Mac. A
            // dismissal always does, so the phone and the Mac stay in step.
            guard AlertPolicy.decision(for: alert, blockedApps: blockedApps()) != .drop else {
                DebugLog.write("[OsxConnect] the alert from \(alert.appName) is blocked")
                return
            }
            record(alert, from: deviceId)
            Task { await presenter.present(alert) }
        default:
            // The other plugins pick their packets up in their own story.
            break
        }
    }

    /// Keeps an alert in the store.
    ///
    /// The store is the record of what the phone has shown. An alert that
    /// the phone takes away is taken out of the store as well.
    ///
    /// This is not private, because the self-test feeds it an alert from the
    /// phone and looks at what the store kept.
    func record(_ alert: PhoneAlert, from deviceId: String = "") {
        let context = container.mainContext
        let stored = (try? context.fetch(FetchDescriptor<PhoneNotification>())) ?? []
        let existing = stored.first { $0.notificationId == alert.id }

        if alert.isCancelled {
            guard let existing else { return }
            context.delete(existing)
            try? context.save()
            return
        }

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
    private func updateDevices(_ live: [LiveDevice]) {
        for device in live { known[device.id] = device }
        sortKnownDevices()
        persist(live)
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
            record.isReachable = device.status == .connected
            record.batteryPercent = device.batteryPercent
            record.isCharging = device.isCharging
            record.lastSeen = device.lastSeen
        }
        try? context.save()
    }
}
