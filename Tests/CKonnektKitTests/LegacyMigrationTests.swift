import Foundation
import Testing

@testable import CKonnektKit

@Suite("Legacy migration")
struct LegacyMigrationTests {
    @Test("The store, credentials, and preferences move without changing")
    func migratesLocalState() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "ckonnekt-migration-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appending(path: "legacy", directoryHint: .isDirectory)
        let current = root.appending(path: "current", directoryHint: .isDirectory)
        let legacySuite = "CKonnektMigrationTests.legacy.\(UUID().uuidString)"
        let currentSuite = "CKonnektMigrationTests.current.\(UUID().uuidString)"
        let legacyDefaults = try #require(UserDefaults(suiteName: legacySuite))
        let currentDefaults = try #require(UserDefaults(suiteName: currentSuite))
        defer {
            legacyDefaults.removePersistentDomain(forName: legacySuite)
            currentDefaults.removePersistentDomain(forName: currentSuite)
        }

        try FileManager.default.createDirectory(
            at: legacy.appending(path: "credentials/peers", directoryHint: .isDirectory),
            withIntermediateDirectories: true
        )
        try Data("store".utf8).write(to: legacy.appending(path: "OsxConnect.store"))
        try Data("wal".utf8).write(to: legacy.appending(path: "OsxConnect.store-wal"))
        try Data("shm".utf8).write(to: legacy.appending(path: "OsxConnect.store-shm"))
        try Data("identity".utf8).write(
            to: legacy.appending(path: "credentials/identity.json")
        )
        try Data("peer".utf8).write(
            to: legacy.appending(path: "credentials/peers/phone.der")
        )
        legacyDefaults.set("dark", forKey: "appearance.mode")
        legacyDefaults.set("teal", forKey: "appearance.accent")
        legacyDefaults.set("notifications", forKey: "settings.tab")

        let result = try LegacyMigration.migrateIfNeeded(
            configuration: .init(
                legacySupportDirectory: legacy,
                newSupportDirectory: current,
                legacyDefaultsSuiteName: legacySuite,
                newDefaultsSuiteName: currentSuite,
                legacyStoreBaseName: "OsxConnect",
                newStoreBaseName: "CKonnekt"
            )
        )

        #expect(result.copiedSupportData)
        #expect(result.copiedPreferences)
        #expect(try Data(contentsOf: current.appending(path: "CKonnekt.store")) == Data("store".utf8))
        #expect(try Data(contentsOf: current.appending(path: "CKonnekt.store-wal")) == Data("wal".utf8))
        #expect(try Data(contentsOf: current.appending(path: "CKonnekt.store-shm")) == Data("shm".utf8))
        #expect(try Data(contentsOf: current.appending(path: "credentials/identity.json")) == Data("identity".utf8))
        #expect(try Data(contentsOf: current.appending(path: "credentials/peers/phone.der")) == Data("peer".utf8))
        #expect(currentDefaults.string(forKey: "appearance.mode") == "dark")
        #expect(currentDefaults.string(forKey: "appearance.accent") == "teal")
        #expect(currentDefaults.string(forKey: "settings.tab") == "notifications")
        #expect(FileManager.default.fileExists(atPath: current.appending(path: ".legacy-migration-complete").path))
    }

    @Test("Current CKonnekt data wins and a later launch changes nothing")
    func keepsCurrentStateAndIsIdempotent() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "ckonnekt-migration-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appending(path: "legacy", directoryHint: .isDirectory)
        let current = root.appending(path: "current", directoryHint: .isDirectory)
        let legacySuite = "CKonnektMigrationTests.legacy.\(UUID().uuidString)"
        let currentSuite = "CKonnektMigrationTests.current.\(UUID().uuidString)"
        let legacyDefaults = try #require(UserDefaults(suiteName: legacySuite))
        let currentDefaults = try #require(UserDefaults(suiteName: currentSuite))
        defer {
            legacyDefaults.removePersistentDomain(forName: legacySuite)
            currentDefaults.removePersistentDomain(forName: currentSuite)
        }

        try FileManager.default.createDirectory(
            at: legacy.appending(path: "credentials/peers", directoryHint: .isDirectory),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: current.appending(path: "credentials/peers", directoryHint: .isDirectory),
            withIntermediateDirectories: true
        )
        try Data("legacy store".utf8).write(to: legacy.appending(path: "OsxConnect.store"))
        try Data("legacy identity".utf8).write(
            to: legacy.appending(path: "credentials/identity.json")
        )
        try Data("missing peer".utf8).write(
            to: legacy.appending(path: "credentials/peers/missing.der")
        )
        try Data("current store".utf8).write(to: current.appending(path: "CKonnekt.store"))
        try Data("current identity".utf8).write(
            to: current.appending(path: "credentials/identity.json")
        )
        legacyDefaults.set("light", forKey: "appearance.mode")
        currentDefaults.set("dark", forKey: "appearance.mode")

        let configuration = LegacyMigration.Configuration(
            legacySupportDirectory: legacy,
            newSupportDirectory: current,
            legacyDefaultsSuiteName: legacySuite,
            newDefaultsSuiteName: currentSuite,
            legacyStoreBaseName: "OsxConnect",
            newStoreBaseName: "CKonnekt"
        )
        let first = try LegacyMigration.migrateIfNeeded(configuration: configuration)
        #expect(first.copiedSupportData)
        #expect(first.copiedPreferences == false)
        #expect(try Data(contentsOf: current.appending(path: "CKonnekt.store")) == Data("current store".utf8))
        #expect(try Data(contentsOf: current.appending(path: "credentials/identity.json")) == Data("current identity".utf8))
        #expect(try Data(contentsOf: current.appending(path: "credentials/peers/missing.der")) == Data("missing peer".utf8))
        #expect(currentDefaults.string(forKey: "appearance.mode") == "dark")

        try Data("changed later".utf8).write(to: current.appending(path: "CKonnekt.store"))
        let second = try LegacyMigration.migrateIfNeeded(configuration: configuration)
        #expect(second == .init(copiedSupportData: false, copiedPreferences: false))
        #expect(try Data(contentsOf: current.appending(path: "CKonnekt.store")) == Data("changed later".utf8))
    }
}
