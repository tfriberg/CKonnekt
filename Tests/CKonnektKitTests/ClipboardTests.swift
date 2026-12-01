import Foundation
import Testing
@testable import CKonnektKit

@Suite("Locate policy")
struct LocatePolicyTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("The first locate goes out")
    func firstLocate() {
        #expect(LocatePolicy().canLocate(at: now))
    }

    @Test("A second locate within five seconds is ignored")
    func secondLocateTooSoon() {
        let policy = LocatePolicy().locating(at: now)
        #expect(policy.canLocate(at: now.addingTimeInterval(4.9)) == false)
    }

    @Test("A locate after five seconds goes out")
    func locateAfterTheWait() {
        let policy = LocatePolicy().locating(at: now)
        #expect(policy.canLocate(at: now.addingTimeInterval(5)))
    }

    @Test("Locating again moves the wait")
    func locatingMovesTheWait() {
        var policy = LocatePolicy()
        policy = policy.locating(at: now)
        policy = policy.locating(at: now.addingTimeInterval(10))
        #expect(policy.canLocate(at: now.addingTimeInterval(14)) == false)
        #expect(policy.canLocate(at: now.addingTimeInterval(15)))
    }
}

@Suite("Locate policy for several phones")
struct LocatePolicyBookTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("One phone's cooldown does not stop another phone from being located")
    func phonesHaveSeparateCooldowns() {
        var policies = LocatePolicyBook()
        policies.recordLocate(deviceId: "phone-a", at: now)
        #expect(policies.canLocate(deviceId: "phone-a", at: now.addingTimeInterval(1)) == false)
        #expect(policies.canLocate(deviceId: "phone-b", at: now.addingTimeInterval(1)))
        #expect(policies.canLocate(deviceId: "phone-a", at: now.addingTimeInterval(5)))
    }
}

@Suite("Clipboard freshness")
struct ClipboardFreshnessTests {
    private let phoneTime = Date(timeIntervalSince1970: 1_700_000_000)
    private let macTime = Date(timeIntervalSince1970: 2_000_000_000)

    @Test("A phone's first clipboard timestamp is accepted")
    func firstPhoneUpdate() {
        let freshness = ClipboardFreshness()
        #expect(freshness.accepts(phoneUpdatedAt: phoneTime, from: "phone-a"))
    }

    @Test("An older clipboard timestamp from the same phone is stale")
    func olderPhoneUpdateIsStale() {
        var freshness = ClipboardFreshness()
        freshness.recordPhoneUpdate(phoneTime, from: "phone-a")
        #expect(freshness.accepts(phoneUpdatedAt: phoneTime.addingTimeInterval(-1), from: "phone-a") == false)
        #expect(freshness.accepts(phoneUpdatedAt: phoneTime, from: "phone-a"))
        #expect(freshness.accepts(phoneUpdatedAt: phoneTime.addingTimeInterval(1), from: "phone-a"))
    }

    @Test("Each phone's clipboard timestamps are independent")
    func phonesHaveIndependentTimestamps() {
        var freshness = ClipboardFreshness()
        freshness.recordPhoneUpdate(phoneTime, from: "phone-a")
        #expect(freshness.accepts(phoneUpdatedAt: phoneTime.addingTimeInterval(-60), from: "phone-b"))
    }

    @Test("Phone timestamps can be restored after an app restart")
    func phoneTimestampsSurviveRestart() {
        var freshness = ClipboardFreshness()
        freshness.recordPhoneUpdate(phoneTime, from: "phone-a")
        let restored = ClipboardFreshness(phoneTimestamps: freshness.phoneTimestamps)
        #expect(restored.accepts(phoneUpdatedAt: phoneTime.addingTimeInterval(-1), from: "phone-a") == false)
        #expect(restored.accepts(phoneUpdatedAt: phoneTime.addingTimeInterval(-60), from: "phone-b"))
    }

    @Test("Removing a phone forgets only that phone's timestamp")
    func removingAPhoneForgetsItsTimestamp() {
        var freshness = ClipboardFreshness()
        freshness.recordPhoneUpdate(phoneTime, from: "phone-a")
        freshness.recordPhoneUpdate(macTime, from: "phone-b")
        freshness.removePhone("phone-a")
        #expect(freshness.accepts(phoneUpdatedAt: phoneTime.addingTimeInterval(-1), from: "phone-a"))
        #expect(freshness.accepts(phoneUpdatedAt: macTime.addingTimeInterval(-1), from: "phone-b") == false)
    }

    @Test("The Mac clock does not decide whether a phone update is fresh")
    func localAndPhoneClocksAreSeparate() {
        var freshness = ClipboardFreshness()
        freshness.recordLocalUpdate(at: macTime)
        #expect(freshness.accepts(phoneUpdatedAt: phoneTime, from: "phone-a"))
        freshness.recordPhoneUpdate(phoneTime, from: "phone-a")
        #expect(freshness.localUpdatedAt == macTime)
    }
}

@Suite("Clipboard packets")
struct ClipboardPacketsTests {
    @Test("Copied text goes out with its content")
    func textPacket() {
        let packet = ClipboardPackets.text("See you at seven")
        #expect(packet.type == NetworkPacket.PacketType.clipboard.rawValue)
        #expect(ClipboardPackets.text(in: packet) == "See you at seven")
    }

    @Test("The connect packet carries the clipboard and its change time")
    func connectPacket() {
        let packet = ClipboardPackets.connect(
            content: "See you at seven",
            timestamp: 1_700_000_000_000
        )
        #expect(packet.type == NetworkPacket.PacketType.clipboardConnect.rawValue)
        #expect(packet["content"] == .string("See you at seven"))
        #expect(packet["timestamp"] == .number(1_700_000_000_000))
    }

    @Test("A connect packet is read in the stock Android shape")
    func readsConnectPacket() {
        let packet = ClipboardPackets.connect(
            content: "See you at seven",
            timestamp: 1_700_000_000_000
        )
        #expect(ClipboardPackets.connect(in: packet).content == "See you at seven")
        #expect(ClipboardPackets.connect(in: packet).timestamp == 1_700_000_000_000)
        #expect(ClipboardPackets.connect(in: ClipboardPackets.connect()).content == nil)
    }

    @Test("An empty clipboard is not worth sending")
    func emptyClipboard() {
        #expect(ClipboardPackets.text(in: ClipboardPackets.text("")) == nil)
        #expect(ClipboardPackets.text(in: NetworkPacket(type: .clipboard)) == nil)
    }

    @Test("The clipboard image packet names its payload")
    func imagePacket() {
        let packet = ClipboardPackets.file(filename: "Clipboard.png", size: 42, port: 1717)
        #expect(packet.type == NetworkPacket.PacketType.clipboardFile.rawValue)
        #expect(packet["filename"] == .string("Clipboard.png"))
        #expect(packet.payloadSize == 42)
        #expect(packet.payloadTransferInfo?["port"] == .number(1717))
    }

    @Test("The app's own write is not sent back")
    func ownWriteIsNotSent() {
        var sync = ClipboardSync()
        #expect(sync.shouldSend(changeCount: 4))
        sync.rememberWrite(changeCount: 4)
        #expect(sync.shouldSend(changeCount: 4) == false)
        #expect(sync.shouldSend(changeCount: 5))
    }

    @Test("A stale write is forgotten")
    func staleWriteIsForgotten() {
        var sync = ClipboardSync()
        sync.rememberWrite(changeCount: 4)
        sync.forgetIfStale(changeCount: 6)
        #expect(sync.writtenChangeCount == nil)
        #expect(sync.shouldSend(changeCount: 6))
    }
}
