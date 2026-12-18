import Foundation
import Testing

@testable import CKonnektKit

@Suite("Notification icons")
struct NotificationIconTests {
    @Test("The protocol digest is lower-case MD5")
    func digest() {
        let digest = NotificationIconPayload.digest(of: Data("hello".utf8))

        #expect(digest == "5d41402abc4b2a76b9719d911017c592")
        #expect(NotificationIconPayload.matches(data: Data("hello".utf8), expectedHash: digest))
    }

    @Test("Only a hexadecimal protocol hash is accepted")
    func hashNames() {
        let hash = "5d41402abc4b2a76b9719d911017c592"

        #expect(NotificationIconPayload.normalizedHash(hash) == hash)
        #expect(NotificationIconPayload.normalizedHash(hash.uppercased()) == hash)
        #expect(NotificationIconPayload.normalizedHash("  \(hash)  ") == hash)
        #expect(NotificationIconPayload.normalizedHash("short") == nil)
        #expect(NotificationIconPayload.normalizedHash("../\(hash)") == nil)
        #expect(NotificationIconPayload.normalizedHash(String(repeating: "z", count: 32)) == nil)
    }

    @Test("An icon is kept by its hash across cache instances")
    func persistentCache() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-icon-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }

        let data = Data("icon bytes".utf8)
        let hash = NotificationIconPayload.digest(of: data)
        let cache = NotificationIconCache(directory: folder)

        #expect(cache.store(data, for: hash))
        #expect(cache.data(for: hash) == data)
        #expect(NotificationIconCache(directory: folder).data(for: hash) == data)
    }

    @Test("A cached icon is checked when it is read")
    func corruptCache() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-icon-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }

        let data = Data("icon bytes".utf8)
        let hash = NotificationIconPayload.digest(of: data)
        let cache = NotificationIconCache(directory: folder)
        #expect(cache.store(data, for: hash))

        let file = folder.appending(path: hash + ".png")
        try Data("corrupt bytes".utf8).write(to: file)
        #expect(cache.data(for: hash) == nil)
    }

    @Test("Bytes that do not match the named hash are refused")
    func mismatchedBytes() {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-icon-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }

        let data = Data("icon bytes".utf8)
        let hash = NotificationIconPayload.digest(of: data)
        let cache = NotificationIconCache(directory: folder)

        #expect(cache.store(Data("other bytes".utf8), for: hash) == false)
        #expect(cache.data(for: hash) == nil)

        #expect(cache.store(data, for: hash))
        #expect(cache.store(Data("other bytes".utf8), for: hash) == false)
        #expect(cache.data(for: hash) == data)
    }
}
