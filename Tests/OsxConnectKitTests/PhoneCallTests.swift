import Foundation
import Testing
@testable import OsxConnectKit

@Suite("Phone calls")
struct PhoneCallTests {
    private func packet(_ body: [String: JSONValue]) -> NetworkPacket {
        NetworkPacket(type: .telephony, body: body)
    }

    @Test("A ringing call names the caller")
    func ringing() throws {
        let call = try #require(PhoneCall.parse(packet([
            "event": .string("ringing"),
            "phoneNumber": .string("+1 202 555 0100"),
            "contactName": .string("Alex"),
        ])))
        #expect(call.event == .ringing)
        #expect(call.name == "Alex")
        let notice = try #require(call.notice)
        #expect(notice.title == "Alex")
        #expect(notice.body == "Incoming call from Alex")
        #expect(notice.isMissed == false)
    }

    @Test("A call without a name shows the number")
    func numberAsName() throws {
        let call = try #require(PhoneCall.parse(packet([
            "event": .string("ringing"),
            "phoneNumber": .string("+1 202 555 0101"),
        ])))
        #expect(call.notice?.title == "+1 202 555 0101")
    }

    @Test("A missed call is a different alert")
    func missedCall() throws {
        let call = try #require(PhoneCall.parse(packet([
            "event": .string("missedCall"),
            "phoneNumber": .string("+1 202 555 0101"),
            "contactName": .string("Jordan"),
        ])))
        let notice = try #require(call.notice)
        #expect(notice.isMissed)
        #expect(notice.body == "Missed call from Jordan")
    }

    @Test("A call being talked about raises no alert")
    func talking() throws {
        let call = try #require(PhoneCall.parse(packet([
            "event": .string("talking"),
            "phoneNumber": .string("+1 202 555 0101"),
        ])))
        #expect(call.notice == nil)
    }

    @Test("The end of a call takes the alert away instead of raising one")
    func cancelled() throws {
        let call = try #require(PhoneCall.parse(packet([
            "event": .string("ringing"),
            "phoneNumber": .string("+1 202 555 0101"),
            "isCancel": .bool(true),
        ])))
        #expect(call.isCancelled)
        #expect(call.notice == nil)
        #expect(call.identifier == "call-+1 202 555 0101")
    }

    @Test("A packet that is not telephony is ignored")
    func wrongType() {
        #expect(PhoneCall.parse(NetworkPacket(type: .ping)) == nil)
    }
}
