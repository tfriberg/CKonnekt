import AppKit
import CKonnektKit
import CryptoKit
import Foundation
import SwiftData
import UserNotifications

/// What the app saw while a test session was running.
///
/// The session check is a way of letting the app write down what it can see
/// about itself and the phone, so a person can look at facts instead of
/// guessing. It holds no message text: a text is named by a fingerprint of
/// its words, so the report can be read, or pasted into a bug report,
/// without carrying the words with it.
@MainActor
final class SessionLedger {
    /// The one ledger of the run.
    static let shared = SessionLedger()

    /// Why a text was put on the wire.
    enum Reason: String, Codable {
        /// The user wrote the text.
        case written = "written by the user"
        /// The user pressed Send again.
        case sentAgain = "sent again by the user"
        /// The text waited for the phone and went out when the phone came back.
        case waitedForPhone = "went out when the phone came back"
    }

    /// One text put on the wire.
    struct Send: Codable {
        /// The bubble's id.
        let messageUid: UUID
        /// The conversation the bubble is in.
        let threadUid: UUID
        /// Why it went out.
        let reason: Reason
        /// When it went out.
        let at: Date
    }

    /// What the phone said it holds in a conversation.
    struct PhoneCount: Codable {
        /// The conversation the phone named.
        let conversation: String
        /// The phone that said it.
        let deviceId: String
        /// How many texts the phone holds there.
        let texts: Int
        /// How many of them are the phone's own sent copies.
        let sentCopies: Int
        /// When the phone said it.
        let at: Date
    }

    /// Every text the Mac put on the wire since the app started.
    private(set) var sends: [Send] = []

    /// What the phone last said it holds, per conversation.
    private(set) var phoneCounts: [String: PhoneCount] = [:]

    /// A text was put on the wire.
    func recordSend(messageUid: UUID, threadUid: UUID, reason: Reason) {
        sends.append(
            Send(messageUid: messageUid, threadUid: threadUid, reason: reason, at: Date.now)
        )
    }

    /// The phone said how many texts a conversation holds.
    func recordPhoneCount(conversation: String, deviceId: String, texts: Int, sentCopies: Int) {
        phoneCounts[conversation] = PhoneCount(
            conversation: conversation,
            deviceId: deviceId,
            texts: texts,
            sentCopies: sentCopies,
            at: Date.now
        )
    }

    /// How many times a text was put on the wire in this run.
    func sendCount(for messageUid: UUID) -> Int {
        sends.count { $0.messageUid == messageUid }
    }

    /// How many times a text was put on the wire without the user asking.
    ///
    /// The only way the Mac may put a text on the wire a second time is when
    /// the user presses Send again. A text that waits for the phone goes out
    /// once, and only when it never left the Mac.
    func sendsWithoutTheUser(for messageUid: UUID) -> Int {
        sends.count { $0.messageUid == messageUid && $0.reason != .sentAgain }
    }
}

/// The session check: what the app can see about itself and the phone.
///
/// The mode is started with `--session-check`. The app runs the way it
/// always does, and every two seconds it writes down what it sees in a
/// report that only the user can read. The report holds facts and checks:
/// the facts are what the app knows, and the checks are the rules that have
/// to hold. Nothing in the report is a message body.
@MainActor
final class SessionCheck {
    /// True when the app was started with `--session-check`.
    static var requested: Bool { CommandLine.arguments.contains("--session-check") }

    /// Where the report goes.
    ///
    /// It is in the app's own folder, so it is covered by the same
    /// permissions as the rest of the app's data.
    static var reportURL: URL {
        Store.directory
            .appending(path: "Session", directoryHint: .isDirectory)
            .appending(path: "session-check.json")
    }

    /// The one checker of the run.
    static let shared = SessionCheck()

    /// The model the report is read from.
    private var model: AppModel?

    /// The timer that refreshes the report.
    private var timer: Timer?

    /// How many SMS requests the debug log holds, and the size of the file
    /// when it was counted. The log is only read again when it has grown.
    private var loggedRequests: (size: Int, count: Int)?

    /// Starts the mode.
    func start(model: AppModel) {
        guard Self.requested else { return }
        self.model = model
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        // The first report waits a moment, so the app has finished starting
        // and the menu bar icon is where it belongs.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            await refresh()
        }
    }

    /// Reads what macOS says and writes the report.
    func refresh() async {
        await readNotificationStatus()
        writeNow()
    }

    /// Writes the report.
    func writeNow() {
        guard let model else { return }
        let report = makeReport(model: model)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(report) else { return }
        try? FilePrivacy.writePrivate(data, to: Self.reportURL)
        print(Self.summary(of: report))
    }

    /// One line about the report, for the console.
    static func summary(of report: SessionReport) -> String {
        let failed = report.checks.count { $0.required && $0.ok == false }
        let sent = report.texts.count { $0.macSends > 0 }
        return "[CKonnekt] session check: \(failed) of "
            + "\(report.checks.count { $0.required }) required checks failed, "
            + "\(report.devices.count) devices, \(sent) texts sent, "
            + "\(report.queue.count) waiting for the phone"
    }

    // MARK: - The report

    /// The report the session check writes.
    struct SessionReport: Codable {
        /// When the report was made.
        var generatedAt: Date
        /// What the app knows about itself.
        var app: AppFacts
        /// The checks, and whether they hold.
        var checks: [Check]
        /// The phones.
        var devices: [DeviceFacts]
        /// The conversations.
        var conversations: [ConversationFacts]
        /// The texts the Mac sent.
        var texts: [TextFacts]
        /// The texts waiting for the phone.
        var queue: [TextFacts]
        /// What the app did, in the order it did it.
        var events: [SessionLedger.Send]
    }

    /// One check.
    struct Check: Codable {
        /// What the check is about.
        var id: String
        /// Whether it holds.
        var ok: Bool
        /// Whether it has to hold.
        ///
        /// A check that only tells a fact is not a failure. The phone may be
        /// away on purpose while a test runs, and that is not a fault.
        var required: Bool
        /// What the check saw.
        var detail: String
    }

    /// What the app knows about itself.
    struct AppFacts: Codable {
        var version: String
        var build: String
        var commit: String
        var branch: String
        var configuration: String
        var signing: String
        var signingDescription: String
        var notifications: String
        var accessibility: String
        var storePath: String
        var storePermissions: String
        var logPath: String
        var logExists: Bool
        var logBytes: Int
        var logPermissions: String
        var menuBarIcon: MenuBarFacts
    }

    /// What the app knows about its menu bar icon.
    struct MenuBarFacts: Codable {
        /// The name macOS knows the icon by.
        var name: String
        /// Whether the icon sits on one of the screens.
        var onScreen: Bool
        /// Whether the icon takes a file drop.
        var takesADrop: Bool
        /// Where the icon sits.
        var frame: String
    }

    /// A value that may be missing, and says so in the report.
    ///
    /// The report is read by a program, so a value that is not there is
    /// written as `null` and not left out. A key that is missing is a key
    /// that has to be guessed at.
    struct Maybe<T: Codable>: Codable {
        /// The value, when there is one.
        var value: T?

        init(_ value: T?) {
            self.value = value
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                value = nil
            } else {
                value = try container.decode(T.self)
            }
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            if let value {
                try container.encode(value)
            } else {
                try container.encodeNil()
            }
        }
    }

    /// What the app knows about a phone.
    struct DeviceFacts: Codable {
        var id: String
        var name: String
        var type: String
        var status: String
        var paired: Bool
        var address: String
        var hostName: String
        var battery: Maybe<Int>
        var charging: Maybe<Bool>
        var lastSeen: Maybe<String>
    }

    /// What the app knows about a conversation.
    struct ConversationFacts: Codable {
        /// The conversation's id.
        var uid: String
        /// The number the conversation is with, with most of it hidden.
        var address: String
        /// The phone the conversation belongs to.
        var deviceId: String
        /// How many rows the Mac holds.
        var rows: Int
        /// How many of them are the phone's own rows.
        var phoneRows: Int
        /// How many of the phone's rows confirmed a bubble of the Mac's.
        var echoedIntoBubbles: Int
        /// How many texts the phone last said it holds here.
        var phoneReportedTexts: Maybe<Int>
        /// How many of them the phone said are its own sent copies.
        var phoneReportedSentCopies: Maybe<Int>
        /// When the phone said it.
        var phoneReportedAt: Maybe<String>
    }

    /// What the app knows about one text it sent.
    struct TextFacts: Codable {
        /// The bubble's id.
        var uid: String
        /// The conversation the bubble is in.
        var thread: String
        /// The number the text went to, with most of it hidden.
        var address: String
        /// A fingerprint of the words, so the same text can be told apart
        /// without carrying the words.
        var fingerprint: String
        /// What the bubble says about the text getting there.
        var state: String
        /// Whether the text was ever on the wire.
        var wentToTheWire: Bool
        /// How many times the Mac put this text on the wire in this run.
        var macSends: Int
        /// How many of those the user asked for.
        var userSends: Int
        /// How many of the phone's own copies carry the same words.
        var phoneCopies: Int
    }

    // MARK: - Building the report

    /// Builds the report.
    ///
    /// The self-test builds the report too, so a rule that stops holding is
    /// found without a phone.
    func makeReport(model: AppModel) -> SessionReport {
        let context = model.container.mainContext
        let threads = (try? context.fetch(FetchDescriptor<MessageThread>())) ?? []
        let conversations = threads.map { facts(for: $0) }
        let texts = texts(in: threads)
        let queue = texts.filter { $0.state == SmsDelivery.queued.rawValue }
        return SessionReport(
            generatedAt: Date.now,
            app: appFacts(),
            checks: checks(
                conversations: conversations,
                texts: texts,
                queue: queue
            ),
            devices: model.devices.map { facts(for: $0) },
            conversations: conversations,
            texts: texts,
            queue: queue,
            events: SessionLedger.shared.sends
        )
    }

    /// What the app knows about itself.
    private func appFacts() -> AppFacts {
        let build = BuildInfo.current
        let store = Store.url
        let log = DebugLog.path
        let manager = FileManager.default
        let logSize = ((try? manager.attributesOfItem(atPath: log.path))?[.size] as? NSNumber)?.intValue ?? 0
        return AppFacts(
            version: build.version,
            build: build.number,
            commit: build.commit,
            branch: build.branch,
            configuration: build.configuration,
            signing: build.signing,
            signingDescription: build.signingDescription,
            notifications: notificationStatus,
            accessibility: MacAccessibility.isTrusted ? "granted" : "not granted",
            storePath: Self.shortPath(store.path),
            storePermissions: Self.permissions(of: store),
            logPath: Self.shortPath(log.path),
            logExists: manager.fileExists(atPath: log.path),
            logBytes: logSize,
            logPermissions: manager.fileExists(atPath: log.path) ? Self.permissions(of: log) : "none",
            menuBarIcon: menuBarFacts()
        )
    }

    /// What the app knows about its menu bar icon.
    private func menuBarFacts() -> MenuBarFacts {
        let controller = MenuBarController.shared
        let button = controller.statusItemButton
        let frame = button?.window?.frame ?? .zero
        return MenuBarFacts(
            name: controller.statusItemAutosaveName ?? "none",
            onScreen: MenuBarController.isOnScreen(button),
            takesADrop: controller.dropTargetSitsOnTheButton,
            frame: "\(frame.origin.x), \(frame.origin.y), \(frame.width), \(frame.height)"
        )
    }

    /// What macOS allows the app to show.
    private var notificationStatus: String {
        switch NotificationPermission(status: currentNotificationStatus) {
        case .unknown: return "unknown"
        case .notDetermined: return "not asked yet"
        case .denied: return "blocked"
        case .allowed: return "allowed"
        case .provisional: return "allowed quietly"
        }
    }

    /// The system's answer about notifications.
    ///
    /// The report is written from the main thread and the system answers
    /// asynchronously, so the last answer the app got is kept.
    @ObservationIgnored private var currentNotificationStatus: UNAuthorizationStatus = .notDetermined

    /// Asks the system what it allows, and keeps the answer.
    func readNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        currentNotificationStatus = settings.authorizationStatus
    }

    /// What the app knows about a phone.
    private func facts(for device: LiveDevice) -> DeviceFacts {
        DeviceFacts(
            id: device.id,
            name: device.name,
            type: device.type,
            status: device.status.rawValue,
            paired: device.isPaired,
            address: device.host,
            hostName: device.hostName,
            battery: Maybe(device.batteryPercent),
            charging: Maybe(device.isCharging),
            lastSeen: Maybe(device.lastSeen.map { Self.time($0) })
        )
    }

    /// What the app knows about a conversation.
    private func facts(for thread: MessageThread) -> ConversationFacts {
        let phoneRows = thread.messages.count { Self.cameFromThePhone($0) }
        let echoed = thread.messages.count { $0.phoneId.isEmpty == false }
        let reported = reportedCount(for: thread)
        return ConversationFacts(
            uid: thread.uid.uuidString,
            address: Self.mask(thread.address),
            deviceId: thread.deviceId,
            rows: thread.messages.count,
            phoneRows: phoneRows,
            echoedIntoBubbles: echoed,
            phoneReportedTexts: Maybe(reported?.texts),
            phoneReportedSentCopies: Maybe(reported?.sentCopies),
            phoneReportedAt: Maybe(reported.map { Self.time($0.at) })
        )
    }

    /// What the phone last said about a conversation.
    private func reportedCount(for thread: MessageThread) -> SessionLedger.PhoneCount? {
        let counts = SessionLedger.shared.phoneCounts
        if let found = counts[thread.threadId] { return found }
        for id in thread.phoneThreadIds {
            if let found = counts[id] { return found }
        }
        return nil
    }

    /// What the app knows about every text it sent.
    private func texts(in threads: [MessageThread]) -> [TextFacts] {
        var rows: [TextFacts] = []
        for thread in threads {
            let copies = phoneCopies(in: thread)
            for message in thread.messages where message.isOutgoing && Self.cameFromThePhone(message) == false {
                let sends = SessionLedger.shared.sendCount(for: message.uid)
                let userSends = SessionLedger.shared.sends.count {
                    $0.messageUid == message.uid && $0.reason == .sentAgain
                }
                let fingerprint = Self.fingerprint(message.body)
                rows.append(
                    TextFacts(
                        uid: message.uid.uuidString,
                        thread: thread.uid.uuidString,
                        address: Self.mask(thread.address),
                        fingerprint: fingerprint,
                        state: message.deliveryState,
                        wentToTheWire: message.wentToTheWire,
                        macSends: sends,
                        userSends: userSends,
                        phoneCopies: copies[fingerprint] ?? 0
                    )
                )
            }
        }
        // The newest texts first, so the report starts where the work is.
        return rows.sorted { $0.uid > $1.uid }
    }

    /// How many of the phone's own copies carry each set of words.
    ///
    /// The phone's copy of a text the Mac sent is the only proof that it
    /// went out. The count is by words, because the phone does not name the
    /// attempt a copy belongs to.
    private func phoneCopies(in thread: MessageThread) -> [String: Int] {
        var counts: [String: Int] = [:]
        // A row that confirmed a bubble of the Mac's is held by that bubble.
        for message in thread.messages
        where message.isOutgoing && Self.cameFromThePhone(message) == false {
            let fingerprint = Self.fingerprint(message.body)
            if message.phoneId.isEmpty == false { counts[fingerprint, default: 0] += 1 }
            counts[fingerprint, default: 0] += message.retiredPhoneIds.count
        }
        // A row the phone sent on its own is a copy of a text the Mac may or
        // may not have sent.
        for message in thread.messages where message.isOutgoing && Self.cameFromThePhone(message) {
            let fingerprint = Self.fingerprint(message.body)
            counts[fingerprint, default: 0] += 1
        }
        return counts
    }

    // MARK: - The checks

    /// The rules that have to hold.
    private func checks(
        conversations: [ConversationFacts],
        texts: [TextFacts],
        queue: [TextFacts]
    ) -> [Check] {
        var checks: [Check] = []

        let build = BuildInfo.current
        checks.append(
            Check(
                id: "the-build-is-signed",
                ok: build.signing != "adhoc",
                required: true,
                detail: build.signingDescription
            )
        )

        checks.append(
            Check(
                id: "macos-may-show-the-phone-s-alerts",
                ok: notificationStatus == "allowed" || notificationStatus == "allowed quietly",
                required: true,
                detail: notificationStatus
            )
        )

        checks.append(
            Check(
                id: "the-files-are-private",
                ok: privateFiles(),
                required: true,
                detail: privateFilesDetail()
            )
        )

        let icon = menuBarFacts()
        checks.append(
            Check(
                id: "the-menu-bar-icon-is-on-screen",
                ok: icon.onScreen && icon.takesADrop,
                required: true,
                detail: "at \(icon.frame), named \(icon.name), takes a drop: \(icon.takesADrop)"
            )
        )

        checks.append(
            Check(
                id: "the-phone-may-move-the-pointer",
                ok: MacAccessibility.isTrusted,
                required: false,
                detail: MacAccessibility.isTrusted ? "granted" : "not granted"
            )
        )

        let missing = conversations.filter {
            guard let reported = $0.phoneReportedTexts.value else { return false }
            return $0.phoneRows + $0.echoedIntoBubbles < reported
        }
        let counted = conversations.count { $0.phoneReportedTexts.value != nil }
        checks.append(
            Check(
                id: "every-row-the-phone-says-it-has-is-here",
                ok: missing.isEmpty,
                required: true,
                detail: missing.isEmpty
                    ? "the phone counted \(counted) of \(conversations.count) conversations, and the Mac holds every row it counted"
                    : "\(missing.count) conversations are missing rows the phone says it has"
            )
        )

        let queuedAfterTheWire = queue.filter { $0.wentToTheWire }
        checks.append(
            Check(
                id: "a-text-that-was-on-the-wire-is-never-queued",
                ok: queuedAfterTheWire.isEmpty,
                required: true,
                detail: queuedAfterTheWire.isEmpty
                    ? "no text that left the Mac is waiting to be sent"
                    : "\(queuedAfterTheWire.count) texts that left the Mac are waiting to be sent"
            )
        )

        let sentTwice = texts.filter { $0.macSends - $0.userSends > 1 }
        checks.append(
            Check(
                id: "the-mac-never-sent-a-text-twice-on-its-own",
                ok: sentTwice.isEmpty,
                required: true,
                detail: sentTwice.isEmpty
                    ? "no text was put on the wire twice without the user asking"
                    : "\(sentTwice.count) texts were put on the wire twice without the user asking"
            )
        )

        let tooManyCopies = texts.filter { text in
            guard text.macSends > 0 else { return false }
            let sendsForTheText = texts
                .filter { $0.thread == text.thread && $0.fingerprint == text.fingerprint }
                .reduce(0) { $0 + $1.macSends }
            return text.phoneCopies > sendsForTheText
        }
        checks.append(
            Check(
                id: "the-phone-has-no-more-copies-of-a-text-than-the-mac-sent",
                ok: tooManyCopies.isEmpty,
                required: true,
                detail: tooManyCopies.isEmpty
                    ? "every text the Mac sent has no more copies on the phone than sends"
                    : "\(tooManyCopies.count) texts have more copies on the phone than the Mac sent"
            )
        )

        let logged = loggedSmsRequests()
        let ledgerSends = SessionLedger.shared.sends.count
        checks.append(
            Check(
                id: "the-log-shows-the-sends-the-app-made",
                ok: logged >= ledgerSends,
                required: false,
                detail: "the log holds \(logged) SMS requests, the app made \(ledgerSends) in this run"
            )
        )

        return checks
    }

    /// True when the files the app writes are readable only by the user.
    private func privateFiles() -> Bool {
        let manager = FileManager.default
        let store = Store.url
        if manager.fileExists(atPath: store.path),
           FilePrivacy.permissions(of: store) != FilePrivacy.filePermissions {
            return false
        }
        let log = DebugLog.path
        if manager.fileExists(atPath: log.path),
           FilePrivacy.permissions(of: log) != FilePrivacy.filePermissions {
            return false
        }
        let folder = Store.directory
        if manager.fileExists(atPath: folder.path),
           FilePrivacy.permissions(of: folder) != FilePrivacy.directoryPermissions {
            return false
        }
        return true
    }

    /// What the private files look like.
    private func privateFilesDetail() -> String {
        "the store is \(Self.permissions(of: Store.url)), "
            + "the log is \(Self.permissions(of: DebugLog.path)), "
            + "the folder is \(Self.permissions(of: Store.directory))"
    }

    /// How many SMS requests the debug log holds.
    ///
    /// The log is the instrument that tells a send from the Mac apart from a
    /// send from the phone. It is only read again when it has grown, because
    /// it can be two megabytes.
    private func loggedSmsRequests() -> Int {
        let url = DebugLog.path
        let manager = FileManager.default
        let size = ((try? manager.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
        if let cached = loggedRequests, cached.size == size { return cached.count }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return 0 }
        let count = text.split(separator: "\n").count {
            $0.contains("sending kdeconnect.sms.request")
        }
        loggedRequests = (size, count)
        return count
    }

    // MARK: - Small helpers

    /// True when a row came from the phone.
    ///
    /// The phone names its own rows with a number, and a bubble the Mac made
    /// has a UUID for its id.
    static func cameFromThePhone(_ message: Message) -> Bool {
        Int(message.messageId) != nil
    }

    /// A number with most of it hidden.
    ///
    /// The report names a conversation, so two of them can be told apart,
    /// without carrying the whole number.
    static func mask(_ address: String) -> String {
        let digits = address.filter(\.isNumber)
        guard digits.count > 4 else { return address }
        return "…" + digits.suffix(4)
    }

    /// A short fingerprint of a text.
    ///
    /// Two texts with the same words have the same fingerprint, so the
    /// report can show that a text was sent once and that the phone holds
    /// one copy of it, without writing the words down.
    static func fingerprint(_ body: String) -> String {
        let digest = SHA256.hash(data: Data(body.utf8))
        return digest.prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    /// A path with the home folder shortened.
    static func shortPath(_ path: String) -> String {
        path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    /// The permissions of a file, in the words a person can read.
    static func permissions(of url: URL) -> String {
        guard let mode = FilePrivacy.permissions(of: url) else { return "none" }
        return String(format: "%04o", mode)
    }

    /// A moment in time, in the words a person can read.
    static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
}
