import Foundation
import Testing

@testable import CKonnektKit

@Suite("Telephony requests")
struct TelephonyRequestsTests {
    @Test("The phone is asked to mute with an empty packet")
    func muteRequest() {
        let packet = TelephonyRequests.muteRinger()

        #expect(packet.type == "kdeconnect.telephony.request_mute")
        #expect(packet.body.isEmpty)
        #expect(packet.payloadSize == nil)
        #expect(packet.payloadTransferInfo == nil)
        #expect(NetworkPacket.outgoingCapabilities.contains(packet.type))
    }
}
