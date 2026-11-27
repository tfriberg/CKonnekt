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
    /// Whether the installed app's build inputs had uncommitted changes when
    /// it was built.
    let hasUncommittedChanges: Bool
    /// The build configuration, `debug` or `release`.
    let configuration: String
    /// When the build was made, in UTC.
    let builtAt: String

    /// The build metadata of the running app.
    static var current: BuildInfo {
        let info = Bundle.main.infoDictionary ?? [:]
        return BuildInfo(
            version: info["CFBundleVersion"] as? String ?? "development",
            number: info["CKonnektBuildNumber"] as? String ?? "local",
            commit: info["CKonnektBuildCommit"] as? String ?? "unknown",
            hasUncommittedChanges: info["CKonnektBuildDirty"] as? String == "true",
            configuration: info["CKonnektBuildConfiguration"] as? String ?? "development",
            builtAt: info["CKonnektBuildDate"] as? String ?? "unknown"
        )
    }

    /// The source shown on the Dashboard.
    var sourceDescription: String {
        guard commit != "unknown" else { return "Unknown source" }
        return hasUncommittedChanges
            ? "\(commit) (uncommitted changes)"
            : "\(commit) (clean build inputs)"
    }

    /// True when this build is one made while working on the app.
    ///
    /// The build card on the Dashboard is for the person building CKonnekt.
    /// A release build leaves it out, so the people who use the app do not
    /// see the commit and the build number.
    var isDevelopmentBuild: Bool {
        configuration != "release"
    }

    /// The version and build number in one line.
    var versionDescription: String {
        "Version \(version) (Build \(number))"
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
}
