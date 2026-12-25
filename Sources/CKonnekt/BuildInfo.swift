import Foundation

/// The build metadata written into the installed app's Info.plist.
///
/// The build number changes every time `build.sh` runs. The source commit
/// and the dirty marker make it possible to tell an installed development
/// build from one made from a different checkout.
struct BuildInfo: Equatable {
    /// The Apple bundle version, such as `0.1.0`.
    let version: String
    /// The nanosecond build number, such as `1764000000123456789`.
    ///
    /// This is kept in a custom Info.plist key. `CFBundleVersion` remains a
    /// short Apple-compatible three-part version.
    let number: String
    /// The short Git commit the build was made from.
    let commit: String
    /// The Git branch the build was made from, or `unknown` for a detached
    /// head. This is how a build installed for testing says which line it
    /// came from.
    let branch: String
    /// Whether the installed app's build inputs had uncommitted changes when
    /// it was built.
    let hasUncommittedChanges: Bool
    /// The build configuration, `debug` or `release`.
    let configuration: String
    /// When the build was made, in UTC.
    let builtAt: String
    /// The kind of code signature the build carries.
    ///
    /// The build writes it into the app's Info.plist: `developer-id`,
    /// `apple-development`, `self-signed`, `signed` or `adhoc`. It is what
    /// decides whether macOS delivers the phone's alerts to Notification
    /// Center, so the settings screen says which one it is.
    let signing: String

    /// The build metadata of the running app.
    static var current: BuildInfo {
        let info = Bundle.main.infoDictionary ?? [:]
        return BuildInfo(
            version: info["CFBundleVersion"] as? String ?? "development",
            number: info["CKonnektBuildNumber"] as? String ?? "local",
            commit: info["CKonnektBuildCommit"] as? String ?? "unknown",
            branch: info["CKonnektBuildBranch"] as? String ?? "unknown",
            hasUncommittedChanges: info["CKonnektBuildDirty"] as? String == "true",
            configuration: info["CKonnektBuildConfiguration"] as? String ?? "development",
            builtAt: info["CKonnektBuildDate"] as? String ?? "unknown",
            signing: info["CKonnektSigning"] as? String ?? "unknown"
        )
    }

    /// The source shown on the build tab: the branch and the commit the
    /// build came from, so a build installed for testing says which line it
    /// is. A build from `main` is named by its commit alone.
    var sourceDescription: String {
        guard commit != "unknown" else { return "Unknown source" }
        let line = isDevelopmentBranch ? "\(branch) @ \(commit)" : commit
        return hasUncommittedChanges
            ? "\(line) (uncommitted changes)"
            : "\(line) (clean build inputs)"
    }

    /// True when the build was made from a line someone is working on. Such
    /// a build is a build someone is testing, however its configuration was
    /// made, and it says so.
    var isDevelopmentBranch: Bool {
        branch != "main" && branch != "unknown"
    }

    /// True when the build details are shown.
    ///
    /// The branch, the commit, the configuration and the time the build was
    /// made are for the person building CKonnekt. A release build made from
    /// `main` shows the version only, so the people who use the app never
    /// see a commit hash; a build made from a development branch says which
    /// line it is, because that is the build someone is testing.
    var showsBuildDetails: Bool {
        configuration != "release" || isDevelopmentBranch
    }

    /// The build time in words people can read.
    var builtAtDescription: String {
        let parser = ISO8601DateFormatter()
        guard let date = parser.date(from: builtAt) else { return builtAt }
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "MMM d, yyyy 'at' HH:mm:ss 'UTC'"
        return formatter.string(from: date)
    }

    /// The signature in the words the settings screen uses.
    ///
    /// The kind matters to the person using the app, because it decides
    /// whether macOS delivers the phone's alerts to Notification Center.
    var signingDescription: String {
        switch signing {
        case "developer-id": "Developer ID (trusted on every Mac)"
        case "apple-development": "Apple Development (trusted on this Mac)"
        case "self-signed": "Self-signed (trusted on this Mac)"
        case "signed": "Signed"
        case "adhoc": "Ad hoc (Notification Center is blocked)"
        default: "Unknown"
        }
    }
}
