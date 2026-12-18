import Foundation
import CKonnektKit
import UserNotifications

/// What macOS says about permission to use Notification Center.
enum NotificationPermission: Equatable, Sendable {
    /// The app has not checked the permission yet.
    case unknown
    /// macOS has not asked the user yet.
    case notDetermined
    /// The user or macOS has blocked notifications.
    case denied
    /// Notifications are allowed.
    case allowed
    /// Notifications are allowed, but quietly.
    case provisional

    /// Reads the system's authorization state.
    init(status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        case .authorized: self = .allowed
        case .provisional: self = .provisional
        @unknown default: self = .unknown
        }
    }

    /// True when macOS can show a notification.
    var allowsDelivery: Bool {
        self == .allowed || self == .provisional
    }

    /// The state in the words the settings screen uses.
    var title: String {
        switch self {
        case .unknown: "Checking…"
        case .notDetermined: "Not asked yet"
        case .denied: "Blocked"
        case .allowed: "Allowed"
        case .provisional: "Allowed quietly"
        }
    }
}

/// Shows the phone's alerts in Notification Center.
///
/// The phone sends the alerts it shows in its shade. This turns them into
/// the notifications macOS shows, takes them away again when the phone
/// takes them away, and hands the user's picks back to the app.
@MainActor
final class NotificationPresenter {
    /// The center the notifications go to.
    private let center: UNUserNotificationCenter
    /// The bridge that tells the app what the user did.
    private let delegate = NotificationDelegate()

    /// The categories the phone's alerts use, oldest first.
    ///
    /// The system holds a category until it is replaced, so the list is kept
    /// short. Only the alerts that are still on screen need one.
    private var categories: [UNNotificationCategory] = []

    /// How many categories are kept.
    private static let categoryLimit = 50
    /// The identifier of the action that asks for a reply.
    ///
    /// The system has no name for it on macOS, so the app picks one.
    static let replyActionIdentifier = "ckonnekt.reply"
    /// The identifier of the action that copies a verification code.
    static let copyCodeActionIdentifier = "ckonnekt.copy-code"
    /// The identifier of the action that mutes the phone's ringer.
    static let muteRingerActionIdentifier = "ckonnekt.mute-ringer"

    /// The user typed a reply to an alert.
    ///
    /// The values are the phone id, the phone's id for the alert, and what
    /// the user wrote. The phone id keeps two phones that use the same local
    /// alert id apart.
    var onReply: ((String, String, String) -> Void)?
    /// The user picked one of the phone's actions.
    ///
    /// The values are the phone id, the phone's id for the alert, and the
    /// title of the action.
    var onAction: ((String, String, String) -> Void)?
    /// The user took the notification away.
    var onDismiss: ((String, String) -> Void)?
    /// The user clicked the alert itself.
    var onOpen: ((String, String) -> Void)?
    /// The user asked to copy a verification code.
    ///
    /// The values are the phone id, the phone's id for the alert, and the
    /// code that was found in it.
    var onCopyCode: ((String, String, String) -> Void)?
    /// The user asked to mute the phone's ringer.
    ///
    /// The value is the phone that raised the call.
    var onMuteRinger: ((String) -> Void)?

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        delegate.onReply = { [weak self] deviceId, id, text in
            self?.onReply?(deviceId, id, text)
        }
        delegate.onAction = { [weak self] deviceId, id, title in
            self?.onAction?(deviceId, id, title)
        }
        delegate.onDismiss = { [weak self] deviceId, id in
            self?.onDismiss?(deviceId, id)
        }
        delegate.onOpen = { [weak self] deviceId, id in
            self?.onOpen?(deviceId, id)
        }
        delegate.onCopyCode = { [weak self] deviceId, id, code in
            self?.onCopyCode?(deviceId, id, code)
        }
        delegate.onMuteRinger = { [weak self] deviceId in
            self?.onMuteRinger?(deviceId)
        }
        center.delegate = delegate
    }

    /// What macOS currently allows the app to do.
    func currentPermission() async -> NotificationPermission {
        let settings = await center.notificationSettings()
        return NotificationPermission(status: settings.authorizationStatus)
    }

    /// Asks the user for permission to show notifications.
    ///
    /// The prompt comes once. If the user says no, or macOS has already
    /// blocked the app, the phone's alerts are still kept in the app, they
    /// just do not appear on the desktop.
    func requestPermission() async -> NotificationPermission {
        let current = await currentPermission()
        DebugLog.write("[CKonnekt] notification status before asking: \(current)")
        guard current == .notDetermined else { return current }

        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            DebugLog.write("[CKonnekt] notification permission granted: \(granted)")
        } catch {
            let nsError = error as NSError
            DebugLog.write(
                "[CKonnekt] notification permission failed: \(error.localizedDescription)"
                    + " domain=\(nsError.domain) code=\(nsError.code)"
                    + " underlying=\(String(describing: nsError.userInfo))"
            )
            return .denied
        }
        return await currentPermission()
    }

    /// Shows an alert from the phone, or takes it away when the phone has
    /// dismissed it.
    ///
    /// The secrets in the alert are hidden when `hidesSecrets` is true, so a
    /// one-time code or a password is not read out from a banner or from the
    /// lock screen.
    func present(
        _ alert: PhoneAlert,
        from deviceId: String,
        iconData: Data? = nil,
        hidesSecrets: Bool = false
    ) async {
        guard alert.isCancelled == false else {
            await remove(alert.id, from: deviceId)
            return
        }
        guard await currentPermission().allowsDelivery else {
            DebugLog.write("[CKonnekt] the notification was kept in the app, but Notification Center is blocked")
            return
        }

        let content = Self.content(
            for: alert,
            from: deviceId,
            iconData: iconData,
            hidesSecrets: hidesSecrets
        )
        let category = Self.category(for: alert, from: deviceId, hidesSecrets: hidesSecrets)
        register(category)
        content.categoryIdentifier = category.identifier

        let scopedId = DeviceScopedIdentifier(deviceId: deviceId, localId: alert.id).encoded
        let request = UNNotificationRequest(identifier: scopedId, content: content, trigger: nil)
        do {
            try await center.add(request)
        } catch {
            DebugLog.write(
                "[CKonnekt] could not show the notification: \(error.localizedDescription)"
            )
        }
        await reportDelivered()
    }

    /// Shows a call.
    ///
    /// The protocol has no way to answer or decline a call, so those actions
    /// are not offered. A ringing call can mute the phone's ringer.
    func present(call: CallNotice, from deviceId: String, identifier: String) async {
        guard await currentPermission().allowsDelivery else {
            DebugLog.write("[CKonnekt] the call was kept in the app, but Notification Center is blocked")
            return
        }
        let content = Self.content(for: call, from: deviceId, identifier: identifier)
        if call.isMissed == false {
            let category = Self.category(for: call, from: deviceId, identifier: identifier)
            register(category)
            content.categoryIdentifier = category.identifier
        }
        let scopedId = DeviceScopedIdentifier(deviceId: deviceId, localId: identifier).encoded
        let request = UNNotificationRequest(identifier: scopedId, content: content, trigger: nil)
        do {
            try await center.add(request)
        } catch {
            DebugLog.write("[CKonnekt] could not show the call: \(error.localizedDescription)")
        }
        await reportDelivered()
    }

    /// Takes an alert away from Notification Center.
    func remove(_ id: String, from deviceId: String) async {
        let scopedId = DeviceScopedIdentifier(deviceId: deviceId, localId: id).encoded
        center.removeDeliveredNotifications(withIdentifiers: [scopedId])
    }

    /// Shows a ping from the phone.
    ///
    /// Both reference clients show it the same way: the name of the device
    /// that pinged is the title, and the text under it is the message the
    /// ping carried, or "Ping!" when it carried none. The phone's Send ping
    /// action is in the device's plugin menu, and it has to do something on
    /// the Mac.
    func presentPing(message: String, from deviceId: String, deviceName: String) async {
        guard await currentPermission().allowsDelivery else {
            DebugLog.write("[CKonnekt] the ping was not shown: Notification Center is blocked")
            return
        }
        let content = UNMutableNotificationContent()
        content.title = deviceName
        content.body = message.isEmpty ? "Ping!" : message
        content.sound = .default
        content.userInfo = ["deviceId": deviceId]
        let identifier = DeviceScopedIdentifier(
            deviceId: deviceId,
            localId: "ping-\(UUID().uuidString)"
        ).encoded
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        do {
            try await center.add(request)
        } catch {
            DebugLog.write("[CKonnekt] could not show the ping: \(error.localizedDescription)")
        }
        await reportDelivered()
    }

    /// Writes down what the system says is on screen.
    ///
    /// This is how a test can tell that an alert really reached
    /// Notification Center.
    func reportDelivered() async {
        let delivered = await center.deliveredNotifications()
        let names = delivered
            .map { "\($0.request.identifier) [\($0.request.content.title)]" }
            .joined(separator: ", ")
        DebugLog.write("[CKonnekt] delivered notifications: \(names)")
    }

    /// The content of a notification from the phone.
    ///
    /// The secrets in the alert are hidden when `hidesSecrets` is true.
    static func content(
        for alert: PhoneAlert,
        from deviceId: String = "",
        iconData: Data? = nil,
        hidesSecrets: Bool = false
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        let masked = hidesSecrets ? SensitiveContent.mask(alert) : nil
        let title = masked?.title ?? alert.displayTitle
        if title.isEmpty {
            // An alert without a title still has to say where it came from.
            content.title = alert.appName
        } else {
            content.title = title
            content.subtitle = alert.appName
        }
        content.body = body(for: alert, hidesSecrets: hidesSecrets)
        if alert.isSilent == false {
            content.sound = .default
        }
        // The system stamps the notification with the time it was shown.
        // The time the phone posted it is kept alongside, so the app can
        // show the right one in its own list. The phone and local ids make
        // an action unambiguous when two phones use the same local id.
        var userInfo: [AnyHashable: Any] = [
            "phoneTimestamp": alert.timestamp?.timeIntervalSince1970 ?? 0,
            "deviceId": deviceId,
            "localId": alert.id,
        ]
        if let code = VerificationCode.find(in: alert) {
            userInfo["verificationCode"] = code
        }
        content.userInfo = userInfo
        if let iconData, let attachment = notificationAttachment(for: iconData) {
            content.attachments = [attachment]
        }
        return content
    }

    /// The content of a call notification.
    static func content(
        for call: CallNotice,
        from deviceId: String = "",
        identifier: String = ""
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = call.title
        content.body = call.body
        content.sound = .default
        content.userInfo = [
            "deviceId": deviceId,
            "localId": identifier,
        ]
        return content
    }

    /// The body of the notification.
    ///
    /// The phone can offer more actions than one notification carries. The
    /// ones that do not fit are written into the body, so nothing is lost.
    ///
    /// An alert that carries a conversation shows the conversation, not only
    /// the last message. The stock desktop client does the same, so the Mac
    /// and the phone say the same thing about a chat.
    ///
    /// The secrets in the alert are hidden when `hidesSecrets` is true.
    static func body(for alert: PhoneAlert, hidesSecrets: Bool = false) -> String {
        let masked = hidesSecrets ? SensitiveContent.mask(alert) : nil
        let text = AlertBody.text(
            title: alert.title,
            body: alert.text,
            conversation: alert.conversation,
            masked: masked
        )
        return AlertActions.body(
            text: text,
            titles: masked?.actionTitles ?? alert.actionTitles
        )
    }

    /// The category that carries the phone's actions.
    ///
    /// The secrets in the alert are hidden when `hidesSecrets` is true. The
    /// action keeps the phone's own title as its identifier, so the phone
    /// still gets back the action it offered.
    static func category(
        for alert: PhoneAlert,
        from deviceId: String = "",
        hidesSecrets: Bool = false
    ) -> UNNotificationCategory {
        var actions: [UNNotificationAction] = []
        if VerificationCode.find(in: alert) != nil {
            actions.append(
                UNNotificationAction(
                    identifier: copyCodeActionIdentifier,
                    title: "Copy Code",
                    options: []
                )
            )
        }
        let masked = hidesSecrets ? SensitiveContent.mask(alert) : nil
        let shown = AlertActions.shown(alert.actionTitles)
        for (index, title) in shown.enumerated() where title.isEmpty == false {
            let visible = masked.map { index < $0.actionTitles.count ? $0.actionTitles[index] : title } ?? title
            actions.append(UNNotificationAction(identifier: title, title: visible, options: []))
        }
        if alert.replyId != nil {
            actions.append(
                UNTextInputNotificationAction(
                    identifier: Self.replyActionIdentifier,
                    title: "Reply",
                    options: [],
                    textInputButtonTitle: "Send",
                    textInputPlaceholder: Self.replyPlaceholder(for: alert)
                )
            )
        }
        return UNNotificationCategory(
            identifier: Self.categoryIdentifier(for: alert.id, from: deviceId),
            actions: actions,
            intentIdentifiers: []
        )
    }

    /// The words in the field where the user types the reply.
    ///
    /// The stock desktop client names the group in the field of a reply to a
    /// group, and the person otherwise.
    static func replyPlaceholder(for alert: PhoneAlert) -> String {
        if alert.isGroupConversation {
            return "Reply in \(alert.groupName)…"
        }
        if alert.isConversation {
            return "Reply to \(alert.title)…"
        }
        return "Reply to \(alert.appName)…"
    }

    /// The category for a ringing call.
    static func category(
        for call: CallNotice,
        from deviceId: String = "",
        identifier: String = ""
    ) -> UNNotificationCategory {
        UNNotificationCategory(
            identifier: Self.callCategoryIdentifier(from: deviceId, identifier: identifier),
            actions: [
                UNNotificationAction(
                    identifier: muteRingerActionIdentifier,
                    title: "Mute Ringer",
                    options: []
                ),
            ],
            intentIdentifiers: []
        )
    }

    /// The phone app's PNG icon as a macOS notification attachment.
    static func notificationAttachment(for data: Data) -> UNNotificationAttachment? {
        let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        guard data.starts(with: pngSignature) else { return nil }
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt", directoryHint: .isDirectory)
            .appending(path: "NotificationAttachments", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "phone-icon-\(UUID().uuidString).png")
            try data.write(to: file, options: .atomic)
            return try UNNotificationAttachment(identifier: "phone-app-icon", url: file, options: nil)
        } catch {
            DebugLog.write("[CKonnekt] could not attach the phone app icon: \(error.localizedDescription)")
            return nil
        }
    }

    /// The name of the category for an alert.
    static func categoryIdentifier(for id: String, from deviceId: String = "") -> String {
        "phone-alert:" + DeviceScopedIdentifier(deviceId: deviceId, localId: id).encoded
    }

    /// The name of the category for a call.
    static func callCategoryIdentifier(from deviceId: String, identifier: String) -> String {
        "phone-call:" + DeviceScopedIdentifier(deviceId: deviceId, localId: identifier).encoded
    }

    /// Gives the system the categories, and lets the old ones go.
    private func register(_ category: UNNotificationCategory) {
        categories.removeAll { $0.identifier == category.identifier }
        categories.append(category)
        if categories.count > Self.categoryLimit {
            categories.removeFirst(categories.count - Self.categoryLimit)
        }
        center.setNotificationCategories(Set(categories))
    }
}

/// The bridge between the system and the app.
///
/// The system calls the delegate on a queue of its own choosing, so the
/// work is handed to the main actor.
@MainActor
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    /// The user typed a reply.
    var onReply: ((String, String, String) -> Void)?
    /// The user picked one of the phone's actions.
    var onAction: ((String, String, String) -> Void)?
    /// The user took the notification away.
    var onDismiss: ((String, String) -> Void)?
    /// The user clicked the alert itself.
    var onOpen: ((String, String) -> Void)?
    /// The user asked to copy a verification code.
    var onCopyCode: ((String, String, String) -> Void)?
    /// The user asked to mute the phone's ringer.
    var onMuteRinger: ((String) -> Void)?

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent _: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // The app may be in front when the phone's alert arrives. It still
        // belongs in Notification Center, where the user expects to find it.
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        // The parts that are needed are taken out here, because the
        // response itself cannot cross over to another actor.
        let identifier = response.notification.request.identifier
        let actionIdentifier = response.actionIdentifier
        let userText = (response as? UNTextInputNotificationResponse)?.userText
        let verificationCode = response.notification.request.content.userInfo["verificationCode"] as? String
        let userInfo = response.notification.request.content.userInfo
        let deviceId = userInfo["deviceId"] as? String ?? ""
        let localId = userInfo["localId"] as? String ?? identifier
        completionHandler()

        Task { @MainActor [weak self] in
            self?.handle(
                deviceId: deviceId,
                identifier: localId,
                action: actionIdentifier,
                text: userText,
                verificationCode: verificationCode
            )
        }
    }

    /// The user did something with a notification.
    private func handle(
        deviceId: String,
        identifier: String,
        action: String,
        text: String?,
        verificationCode: String?
    ) {
        if action == NotificationPresenter.replyActionIdentifier {
            onReply?(deviceId, identifier, text ?? "")
            return
        }
        if action == NotificationPresenter.copyCodeActionIdentifier {
            onCopyCode?(deviceId, identifier, verificationCode ?? "")
            return
        }
        if action == NotificationPresenter.muteRingerActionIdentifier {
            onMuteRinger?(deviceId)
            return
        }
        if action == UNNotificationDismissActionIdentifier {
            // The user took the notification away, so it goes away on the
            // phone too.
            onDismiss?(deviceId, identifier)
            return
        }
        if action == UNNotificationDefaultActionIdentifier {
            onOpen?(deviceId, identifier)
            return
        }
        onAction?(deviceId, identifier, action)
    }
}
