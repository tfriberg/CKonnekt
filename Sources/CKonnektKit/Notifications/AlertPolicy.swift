/// What the Mac does with an alert from the phone.
///
/// The user can stop one app from reaching the Mac. The rule lives here so
/// it can be tested without the app, and so the app and the tests agree.
public enum AlertPolicy {
    /// What happens to an alert.
    public enum Decision: Equatable, Sendable {
        /// The alert reaches the user.
        case show
        /// The app is blocked, so the alert is dropped.
        case drop
        /// The alert is kept in CKonnekt, but stays out of Notification Center.
        case recordOnly
        /// The phone took the alert away, so the Mac takes it away too.
        case remove
    }

    /// Decides what to do with an alert.
    ///
    /// The blocked apps are the names the user has stopped. A dismissal
    /// always goes through, even for a blocked app, so the phone and the Mac
    /// stay in step. While notifications are suppressed, the alert is still
    /// recorded in CKonnekt.
    public static func decision(
        for alert: PhoneAlert,
        blockedApps: Set<String>,
        isSuppressed: Bool = false
    ) -> Decision {
        if alert.isCancelled {
            return .remove
        }
        if isBlocked(alert.appName, blockedApps: blockedApps) {
            return .drop
        }
        if isSuppressed {
            return .recordOnly
        }
        return .show
    }

    /// Whether an app is blocked.
    ///
    /// The names are compared without regard to case and without the spaces
    /// around them, so a name that comes in a little different still lands
    /// on the same app.
    public static func isBlocked(_ appName: String, blockedApps: Set<String>) -> Bool {
        let name = appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard name.isEmpty == false else { return false }
        return blockedApps.contains { blocked in
            blocked.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == name
        }
    }
}
