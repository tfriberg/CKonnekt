import Foundation
import Testing

@testable import CKonnektKit

@Suite("The announced name")
struct AnnouncedNameTests {
    @Test("The characters the phone does not take are taken out")
    func removesTheAwkwardCharacters() {
        #expect(AnnouncedName.sanitize("Tom's Mac (book)") == "Toms Mac book")
        #expect(AnnouncedName.sanitize("a,b;c:d.e!f?g[h]i<j>") == "abcdefghij")
    }

    @Test("The name is cut to the length the phone shows")
    func cutsTheName() {
        let long = String(repeating: "x", count: 64)
        #expect(AnnouncedName.sanitize(long).count == AnnouncedName.maximumLength)
    }

    @Test("The spaces around a name are taken off")
    func trimsTheName() {
        #expect(AnnouncedName.sanitize("  Living Room  ") == "Living Room")
    }

    @Test("The name of the Mac is never empty")
    func defaultNameIsUsable() {
        #expect(AnnouncedName.defaultName().isEmpty == false)
        #expect(AnnouncedName.defaultName().count <= AnnouncedName.maximumLength)
    }

    @Test("The name keeps the case the Mac shows it in")
    func defaultNameKeepsTheCase() {
        // The domain name is all lower case, so the Mac's own name is the one
        // that has to be used.
        #expect(AnnouncedName.defaultName(localized: "tiMac", host: "timac.local") == "tiMac")
        #expect(AnnouncedName.defaultName(localized: nil, host: "timac.local") == "timac")
        #expect(AnnouncedName.defaultName(localized: "", host: "timac.local") == "timac")
        #expect(AnnouncedName.defaultName(localized: nil, host: nil) == "Mac")
    }

    @Test("The name of this Mac is the name the Mac shows")
    func defaultNameMatchesTheMac() {
        let shown = Host.current().localizedName ?? Host.current().name ?? "Mac"
        let short = shown.split(separator: ".").first.map(String.init) ?? shown
        #expect(AnnouncedName.defaultName() == AnnouncedName.sanitize(short))
    }
}

@Suite("Private files")
struct FilePrivacyTests {
    @Test("A folder is closed to the other accounts")
    func folderIsPrivate() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-privacy-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }

        FilePrivacy.makePrivateDirectory(at: folder)
        #expect(FilePrivacy.permissions(of: folder) == 0o700)
    }

    @Test("A file is closed to the other accounts")
    func fileIsPrivate() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-privacy-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }

        let file = folder.appending(path: "note.txt")
        try FilePrivacy.writePrivate(Data("hello".utf8), to: file)
        #expect(FilePrivacy.permissions(of: file) == 0o600)
        #expect(FilePrivacy.permissions(of: folder) == 0o700)
    }
}

@Suite("The debug log")
struct DebugLogTests {
    @Test("The log is not in the shared temporary folder")
    func logIsPrivate() {
        #expect(DebugLog.path.path.contains("/tmp/") == false)
        #expect(DebugLog.path.path.contains("Application Support/CKonnekt"))
    }

    @Test("A log that has grown too large starts a new file")
    func rotatesWhenTooLarge() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-log-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let log = folder.appending(path: "ckonnekt-debug.log")
        try Data(repeating: 0x20, count: DebugLog.maximumSize + 1024).write(to: log)

        DebugLog.rotateIfNeeded(at: log)

        // The big file is the old one now, and the name in use is free for
        // the next line.
        let moved = folder.appending(path: "ckonnekt-debug.log.1")
        #expect(FileManager.default.fileExists(atPath: moved.path))
        #expect(FileManager.default.fileExists(atPath: log.path) == false)
        #expect(FilePrivacy.permissions(of: moved) == 0o600)
    }

    @Test("A log that is still small is left alone")
    func keepsASmallLog() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-log-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let log = folder.appending(path: "ckonnekt-debug.log")
        try Data("a short line\n".utf8).write(to: log)

        DebugLog.rotateIfNeeded(at: log)

        #expect(FileManager.default.fileExists(atPath: log.path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "ckonnekt-debug.log.1").path) == false)
    }

    @Test("A packet event does not carry what the packet said")
    func eventDescriptionKeepsTheBodyOut() {
        let packet = NetworkPacket(
            type: .smsMessages,
            body: ["message": .string("the message that must not be logged")]
        )
        let event = ConnectionManager.Event.packet(
            deviceId: "phone",
            packet: packet,
            receivedAt: Date(),
            trustEpoch: UUID()
        )
        let description = event.description
        #expect(description.contains("kdeconnect.sms.messages"))
        #expect(description.contains("the message that must not be logged") == false)
    }
}

@Suite("Protocol packets")
struct ProtocolPacketTests {
    @Test("The identity and the pairing packets are protocol packets")
    func protocolPackets() {
        #expect(NetworkPacket(type: .identity).isProtocolPacket)
        #expect(NetworkPacket(type: .pair).isProtocolPacket)
    }

    @Test("Everything else is not")
    func otherPackets() {
        #expect(NetworkPacket(type: .clipboard).isProtocolPacket == false)
        #expect(NetworkPacket(type: .mousepadRequest).isProtocolPacket == false)
        #expect(NetworkPacket(type: .smsMessages).isProtocolPacket == false)
    }
}
