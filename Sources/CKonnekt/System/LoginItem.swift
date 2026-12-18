import Foundation
import CKonnektKit
import ServiceManagement

/// Whether CKonnekt starts when the user logs in.
///
/// The system keeps this, not the app: `SMAppService.mainApp` is the app's
/// own login item, and the switch reads the state the system reports.
///
/// Asking the system costs a call into it, so the settings screen reads the
/// state once, when the panel opens, and keeps it. A view that asked while
/// it draws would make every redraw wait for the system.
enum LoginItem {
    /// What the system says about the login item.
    enum State: Equatable {
        /// The app opens when the user logs in.
        case enabled
        /// The app is set to open at login, but macOS wants the user to
        /// allow it in System Settings.
        case requiresApproval
        /// The app does not open when the user logs in.
        case notRegistered
        /// The system does not know about the login item.
        case notFound

        /// The state in words, for the settings screen.
        var statusText: String {
            switch self {
            case .enabled: "Opens at login"
            case .requiresApproval: "Waiting for approval in System Settings"
            case .notRegistered: "Does not open at login"
            case .notFound: "The login item was not found"
            }
        }

        /// True when the user has to do something about the state.
        var needsAttention: Bool {
            switch self {
            case .requiresApproval, .notFound: true
            case .enabled, .notRegistered: false
            }
        }
    }

    /// The state the system reports.
    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notRegistered: .notRegistered
        case .notFound: .notFound
        @unknown default: .notRegistered
        }
    }

    /// Turns the login item on or off, and returns the state the system
    /// reports afterwards.
    ///
    /// Registration can fail when the app is not signed the way the system
    /// wants. The switch shows what actually happened, not what was asked
    /// for.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> State {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            DebugLog.write("[CKonnekt] login item: \(error.localizedDescription)")
        }
        return state
    }
}
