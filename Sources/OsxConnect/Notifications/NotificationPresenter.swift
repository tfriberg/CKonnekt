import Foundation
import OsxConnectKit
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
    static let replyActionIdentifier = "osxconnect.reply"

    /// The user typed a reply to an alert.
    ///
    /// The first value is the phone's id for the alert, the second is what
    /// the user wrote.
    var onReply: ((String, String) -> Void)?
    /// The user picked one of the phone's actions.
    ///
    /// The first value is the phone's id for the alert, the second is the
    /// title of the action.
    var onAction: ((String, String) -> Void)?
    /// The user took the notification away.
    var onDismiss: ((String) -> Void)?
    /// The user clicked the alert itself.
    var onOpen: ((String) -> Void)?

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        delegate.onReply = { [weak self] id, text in self?.onReply?(id, text) }
        delegate.onAction = { [weak self] id, title in self?.onAction?(id, title) }
        delegate.onDismiss = { [weak self] id in self?.onDismiss?(id) }
        delegate.onOpen = { [weak self] id in self?.onOpen?(id) }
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
        DebugLog.write("[OsxConnect] notification status before asking: \(current)")
        guard current == .notDetermined else { return current }

        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            DebugLog.write("[OsxConnect] notification permission granted: \(granted)")
        } catch {
            let nsError = error as NSError
            DebugLog.write(
                "[OsxConnect] notification permission failed: \(error.localizedDescription)"
                    + " domain=\(nsError.domain) code=\(nsError.code)"
                    + " underlying=\(String(describing: nsError.userInfo))"
            )
            return .denied
        }
        return await currentPermission()
    }

    /// Shows an alert from the phone, or takes it away when the phone has
    /// dismissed it.
    func present(_ alert: PhoneAlert) async {
        guard alert.isCancelled == false else {
            await remove(alert.id)
            return
        }
        guard await currentPermission().allowsDelivery else {
            DebugLog.write("[OsxConnect] the notification was kept in the app, but Notification Center is blocked")
            return
        }

        let content = UNMutableNotificationContent()
        if alert.title.isEmpty {
            // An alert without a title still has to say where it came from.
            content.title = alert.appName
        } else {
            content.title = alert.title
            content.subtitle = alert.appName
        }
        content.body = body(for: alert)
        if alert.isSilent == false {
            content.sound = .default
        }
        // The system stamps the notification with the time it was shown.
        // The time the phone posted it is kept alongside, so the app can
        // show the right one in its own list.
        content.userInfo = ["phoneTimestamp": alert.timestamp?.timeIntervalSince1970 ?? 0]

        let category = category(for: alert)
        register(category)
        content.categoryIdentifier = category.identifier

        let request = UNNotificationRequest(identifier: alert.id, content: content, trigger: nil)
        do {
            try await center.add(request)
        } catch {
            DebugLog.write(
                "[OsxConnect] could not show the notification: \(error.localizedDescription)"
            )
        }
        await reportDelivered()
    }

    /// Shows a call.
    ///
    /// The alert has no actions, because the protocol has no way to answer
    /// or decline a call. The phone keeps the audio.
    func present(call: CallNotice, identifier: String) async {
        guard await currentPermission().allowsDelivery else {
            DebugLog.write("[OsxConnect] the call was kept in the app, but Notification Center is blocked")
            return
        }
        let content = UNMutableNotificationContent()
        content.title = call.title
        content.body = call.body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        do {
            try await center.add(request)
        } catch {
            DebugLog.write("[OsxConnect] could not show the call: \(error.localizedDescription)")
        }
        await reportDelivered()
    }

    /// Takes an alert away from Notification Center.
    func remove(_ id: String) async {
        center.removeDeliveredNotifications(withIdentifiers: [id])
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
        DebugLog.write("[OsxConnect] delivered notifications: \(names)")
    }

    /// The body of the notification.
    ///
    /// The phone can offer more actions than one notification carries. The
    /// ones that do not fit are written into the body, so nothing is lost.
    private func body(for alert: PhoneAlert) -> String {
        AlertActions.body(text: alert.text, titles: alert.actionTitles)
    }

    /// The category that carries the phone's actions.
    private func category(for alert: PhoneAlert) -> UNNotificationCategory {
        var actions: [UNNotificationAction] = []
        for title in AlertActions.shown(alert.actionTitles) where title.isEmpty == false {
            actions.append(UNNotificationAction(identifier: title, title: title, options: []))
        }
        if alert.replyId != nil {
            actions.append(
                UNTextInputNotificationAction(
                    identifier: Self.replyActionIdentifier,
                    title: "Reply",
                    options: [],
                    textInputButtonTitle: "Send",
                    textInputPlaceholder: ""
                )
            )
        }
        return UNNotificationCategory(
            identifier: Self.categoryIdentifier(for: alert.id),
            actions: actions,
            intentIdentifiers: []
        )
    }

    /// The name of the category for an alert.
    static func categoryIdentifier(for id: String) -> String {
        "phone-alert:" + id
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
    var onReply: ((String, String) -> Void)?
    /// The user picked one of the phone's actions.
    var onAction: ((String, String) -> Void)?
    /// The user took the notification away.
    var onDismiss: ((String) -> Void)?
    /// The user clicked the alert itself.
    var onOpen: ((String) -> Void)?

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
        completionHandler()

        Task { @MainActor [weak self] in
            self?.handle(identifier: identifier, action: actionIdentifier, text: userText)
        }
    }

    /// The user did something with a notification.
    private func handle(identifier: String, action: String, text: String?) {
        if action == NotificationPresenter.replyActionIdentifier {
            onReply?(identifier, text ?? "")
            return
        }
        if action == UNNotificationDismissActionIdentifier {
            // The user took the notification away, so it goes away on the
            // phone too.
            onDismiss?(identifier)
            return
        }
        if action == UNNotificationDefaultActionIdentifier {
            onOpen?(identifier)
            return
        }
        onAction?(identifier, action)
    }
}
