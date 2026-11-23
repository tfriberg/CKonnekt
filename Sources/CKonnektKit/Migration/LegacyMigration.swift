import Foundation

/// Moves local state from the former app to CKonnekt exactly once.
///
/// The network identity is deliberately not migrated by recreating it. The
/// phone pins the certificate it saw during pairing, so the host identity
/// and every pinned peer certificate have to move byte for byte.
public enum LegacyMigration {
    /// The paths and preference domains involved in the migration.
    public struct Configuration: Sendable {
        /// The former app's Application Support directory.
        public var legacySupportDirectory: URL
        /// CKonnekt's Application Support directory.
        public var newSupportDirectory: URL
        /// The former app's UserDefaults suite name.
        public var legacyDefaultsSuiteName: String
        /// CKonnekt's UserDefaults suite name. Nil means the standard defaults
        /// for the running app.
        public var newDefaultsSuiteName: String?
        /// The former app's SwiftData store base name.
        public var legacyStoreBaseName: String
        /// CKonnekt's SwiftData store base name.
        public var newStoreBaseName: String

        public init(
            legacySupportDirectory: URL,
            newSupportDirectory: URL,
            legacyDefaultsSuiteName: String,
            newDefaultsSuiteName: String? = nil,
            legacyStoreBaseName: String,
            newStoreBaseName: String
        ) {
            self.legacySupportDirectory = legacySupportDirectory
            self.newSupportDirectory = newSupportDirectory
            self.legacyDefaultsSuiteName = legacyDefaultsSuiteName
            self.newDefaultsSuiteName = newDefaultsSuiteName
            self.legacyStoreBaseName = legacyStoreBaseName
            self.newStoreBaseName = newStoreBaseName
        }

        /// The migration used by the installed app.
        public static var live: Configuration {
            let support = URL.applicationSupportDirectory
            return Configuration(
                legacySupportDirectory: support.appending(path: "OsxConnect", directoryHint: .isDirectory),
                newSupportDirectory: support.appending(path: "CKonnekt", directoryHint: .isDirectory),
                legacyDefaultsSuiteName: "com.osxconnect.app",
                newDefaultsSuiteName: nil,
                legacyStoreBaseName: "OsxConnect",
                newStoreBaseName: "CKonnekt"
            )
        }
    }

    /// What the migration changed.
    public struct Result: Equatable, Sendable {
        /// Whether any local data file was copied.
        public var copiedSupportData: Bool
        /// Whether any preference was copied.
        public var copiedPreferences: Bool

        public init(copiedSupportData: Bool, copiedPreferences: Bool) {
            self.copiedSupportData = copiedSupportData
            self.copiedPreferences = copiedPreferences
        }
    }

    /// The marker is written only after both the data and preferences have
    /// been migrated. Its name is product-neutral so the active CKonnekt
    /// directory contains no former product identifier.
    private static let completionMarkerName = ".legacy-migration-complete"

    /// Migrates the former app's local state when it has not been migrated
    /// already.
    ///
    /// Existing CKonnekt files are never overwritten. This makes a second
    /// launch harmless and also lets an interrupted migration be completed
    /// without losing data that CKonnekt already wrote.
    @discardableResult
    public static func migrateIfNeeded(configuration: Configuration = .live) throws -> Result {
        let files = FileManager.default
        let marker = configuration.newSupportDirectory.appending(path: completionMarkerName)
        if files.fileExists(atPath: marker.path) {
            return Result(copiedSupportData: false, copiedPreferences: false)
        }

        let copiedSupportData = try copySupportData(configuration: configuration)
        let copiedPreferences = try copyPreferences(configuration: configuration)

        try files.createDirectory(
            at: configuration.newSupportDirectory,
            withIntermediateDirectories: true
        )
        try Data("CKonnekt legacy migration complete\n".utf8).write(to: marker, options: .atomic)
        return Result(
            copiedSupportData: copiedSupportData,
            copiedPreferences: copiedPreferences
        )
    }

    /// Copies the former support directory without overwriting CKonnekt data.
    private static func copySupportData(configuration: Configuration) throws -> Bool {
        let files = FileManager.default
        let source = configuration.legacySupportDirectory
        guard files.fileExists(atPath: source.path) else { return false }

        let parent = configuration.newSupportDirectory.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appending(
            path: ".ckonnekt-migration-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )

        do {
            try files.copyItem(at: source, to: staging)
            try renameStoreFiles(in: staging, configuration: configuration)
            try files.createDirectory(
                at: configuration.newSupportDirectory,
                withIntermediateDirectories: true
            )
            let copied = try merge(
                source: staging,
                destination: configuration.newSupportDirectory
            )
            try? files.removeItem(at: staging)
            return copied
        } catch {
            try? files.removeItem(at: staging)
            throw error
        }
    }

    /// Gives the copied store and its SQLite sidecars CKonnekt's name.
    private static func renameStoreFiles(in directory: URL, configuration: Configuration) throws {
        let files = FileManager.default
        let names = [
            "\(configuration.legacyStoreBaseName).store",
            "\(configuration.legacyStoreBaseName).store-shm",
            "\(configuration.legacyStoreBaseName).store-wal",
        ]
        for name in names {
            let oldURL = directory.appending(path: name)
            guard files.fileExists(atPath: oldURL.path) else { continue }
            let newName = configuration.newStoreBaseName
                + String(name.dropFirst(configuration.legacyStoreBaseName.count))
            let newURL = directory.appending(path: newName)
            guard files.fileExists(atPath: newURL.path) == false else { continue }
            try files.moveItem(at: oldURL, to: newURL)
        }
    }

    /// Moves everything from the staging directory into the real directory.
    ///
    /// A missing file is copied. A file that already exists is kept, because
    /// it belongs to the newer app. Directories are merged so one missing
    /// credential can still be recovered.
    @discardableResult
    private static func merge(source: URL, destination: URL) throws -> Bool {
        let files = FileManager.default
        var copiedAnything = false
        let children = try files.contentsOfDirectory(
            at: source,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        for child in children {
            let target = destination.appending(path: child.lastPathComponent)
            if files.fileExists(atPath: target.path) == false {
                try files.moveItem(at: child, to: target)
                copiedAnything = true
                continue
            }

            let values = try child.resourceValues(forKeys: [.isDirectoryKey])
            let targetValues = try target.resourceValues(forKeys: [.isDirectoryKey])
            if values.isDirectory == true, targetValues.isDirectory == true {
                if try merge(source: child, destination: target) {
                    copiedAnything = true
                }
            }
        }
        return copiedAnything
    }

    /// Copies the former app's preferences into CKonnekt's domain.
    ///
    /// Current CKonnekt values win. Path-specific contact-reader versions are
    /// intentionally left behind: the new store path needs its own version.
    private static func copyPreferences(configuration: Configuration) throws -> Bool {
        guard let legacy = UserDefaults(suiteName: configuration.legacyDefaultsSuiteName) else {
            return false
        }
        let current: UserDefaults
        if let suiteName = configuration.newDefaultsSuiteName {
            guard let defaults = UserDefaults(suiteName: suiteName) else { return false }
            current = defaults
        } else {
            current = .standard
        }

        let domain = legacy.persistentDomain(forName: configuration.legacyDefaultsSuiteName) ?? [:]
        var copiedAnything = false
        for (key, value) in domain {
            guard key.hasPrefix("contacts.readerVersion.") == false else { continue }
            guard current.object(forKey: key) == nil else { continue }
            current.set(value, forKey: key)
            copiedAnything = true
        }
        return copiedAnything
    }
}
