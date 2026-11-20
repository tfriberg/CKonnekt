import Foundation
import OsxConnectKit
import ServiceManagement

/// Whether OsxConnect starts when the user logs in.
///
/// The system keeps this, not the app: `SMAppService.mainApp` is the app's
/// own login item, and the switch reads the state the system reports.
enum LoginItem {
    /// True when the app is set to open at login.
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// The state in words, for the settings screen.
    static var statusText: String {
        switch SMAppService.mainApp.status {
        case .enabled: "Opens at login"
        case .requiresApproval: "Waiting for approval in System Settings"
        case .notRegistered: "Does not open at login"
        case .notFound: "The login item was not found"
        @unknown default: "Unknown"
        }
    }

    /// Turns the login item on or off, and returns the state the system
    /// reports afterwards.
    ///
    /// Registration can fail when the app is not signed the way the system
    /// wants. The switch shows what actually happened, not what was asked
    /// for.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            DebugLog.write("[OsxConnect] login item: \(error.localizedDescription)")
        }
        return isEnabled
    }
}
