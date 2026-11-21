import Foundation
import Testing
@testable import OsxConnectKit

@Suite("Ring policy")
struct RingPolicyTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("The first ring goes out")
    func firstRing() {
        #expect(RingPolicy().canRing(at: now))
    }

    @Test("A second ring within five seconds is ignored")
    func secondRingTooSoon() {
        let policy = RingPolicy().ringing(at: now)
        #expect(policy.canRing(at: now.addingTimeInterval(4.9)) == false)
    }

    @Test("A ring after five seconds goes out")
    func ringAfterTheWait() {
        let policy = RingPolicy().ringing(at: now)
        #expect(policy.canRing(at: now.addingTimeInterval(5)))
    }

    @Test("Ringing again moves the wait")
    func ringingMovesTheWait() {
        var policy = RingPolicy()
        policy = policy.ringing(at: now)
        policy = policy.ringing(at: now.addingTimeInterval(10))
        #expect(policy.canRing(at: now.addingTimeInterval(14)) == false)
        #expect(policy.canRing(at: now.addingTimeInterval(15)))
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

    @Test("The connect packet can ask the phone to send its clipboard")
    func connectPacket() {
        let packet = ClipboardPackets.connect(send: true)
        #expect(packet.type == NetworkPacket.PacketType.clipboardConnect.rawValue)
        #expect(packet["send"] == .bool(true))
    }

    @Test("A connect packet with send turned on asks for the clipboard")
    func asksForClipboard() {
        #expect(ClipboardPackets.asksForClipboard(in: ClipboardPackets.connect(send: true)))
        #expect(ClipboardPackets.asksForClipboard(in: ClipboardPackets.connect(send: false)) == false)
        #expect(ClipboardPackets.asksForClipboard(in: ClipboardPackets.text("See you at seven")) == false)
    }

    @Test("An empty clipboard is not worth sending")
    func emptyClipboard() {
        #expect(ClipboardPackets.text(in: ClipboardPackets.text("")) == nil)
        #expect(ClipboardPackets.text(in: NetworkPacket(type: .clipboard)) == nil)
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
