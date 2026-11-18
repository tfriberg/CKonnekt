import Foundation
import Testing

@testable import OsxConnectKit

@Suite("Network packet")
struct NetworkPacketTests {
    @Test("A packet round trips through the wire format")
    func roundTrip() throws {
        let packet = NetworkPacket(
            type: .pair,
            body: [
                "pair": .bool(true),
                "timestamp": .number(1_700_000_000),
            ]
        )

        let data = packet.serialized
        #expect(data.last == 0x0A, "Every packet ends with a newline")

        let parsed = try #require(NetworkPacket.parse(data.dropLast()))
        #expect(parsed.type == "kdeconnect.pair")
        #expect(parsed.bool("pair") == true)
        #expect(parsed.int("timestamp") == 1_700_000_000)
    }

    @Test("A packet keeps its body fields")
    func bodyFields() throws {
        let packet = NetworkPacket(
            type: .notification,
            body: [
                "id": .string("42"),
                "appName": .string("WhatsApp"),
                "title": .string("Alice"),
                "text": .string("Hello"),
                "actions": .array([.string("Reply"), .string("Mark as Read")]),
                "isCancel": .bool(false),
            ]
        )

        let parsed = try #require(NetworkPacket.parse(packet.serialized.dropLast()))
        #expect(parsed.string("id") == "42")
        #expect(parsed.string("appName") == "WhatsApp")
        #expect(parsed.strings("actions") == ["Reply", "Mark as Read"])
        #expect(parsed.bool("isCancel") == false)
    }

    @Test("A packet with a payload carries its transfer information")
    func payload() throws {
        let packet = NetworkPacket(
            type: .shareRequest,
            body: ["filename": .string("photo.jpg")],
            payloadSize: 1024,
            payloadTransferInfo: ["port": .number(1740)]
        )

        let parsed = try #require(NetworkPacket.parse(packet.serialized.dropLast()))
        #expect(parsed.payloadSize == 1024)
        #expect(parsed.payloadTransferInfo?["port"]?.numberValue == 1740)
    }

    @Test("Garbage does not parse")
    func garbage() {
        #expect(NetworkPacket.parse(Data("not json".utf8)) == nil)
        #expect(NetworkPacket.parse(Data("{}".utf8)) == nil)
        #expect(NetworkPacket.parse(Data()) == nil)
    }
}

@Suite("Packet reader")
struct PacketReaderTests {
    @Test("Packets arrive whole, however the bytes are split")
    func splitReads() throws {
        var reader = PacketReader()
        let first = NetworkPacket(type: .ping, body: ["message": .string("hi")]).serialized
        let second = NetworkPacket(type: .battery).serialized

        var stream = Data()
        stream.append(first)
        stream.append(second)

        // Feed the stream one byte at a time.
        var received: [NetworkPacket] = []
        for byte in stream {
            received.append(contentsOf: reader.append(Data([byte])))
        }

        #expect(received.count == 2)
        #expect(received[0].type == "kdeconnect.ping")
        #expect(received[0].string("message") == "hi")
        #expect(received[1].type == "kdeconnect.battery")
    }

    @Test("An incomplete packet waits for more bytes")
    func incompletePacket() {
        var reader = PacketReader()
        let packet = NetworkPacket(type: .ping).serialized
        let head = packet.prefix(10)
        #expect(reader.append(Data(head)).isEmpty)
        #expect(!reader.pending.isEmpty)
        #expect(reader.append(Data(packet.suffix(from: packet.index(packet.startIndex, offsetBy: 10)))).count == 1)
    }

    @Test("An empty line is skipped")
    func emptyLine() {
        var reader = PacketReader()
        #expect(reader.append(Data("\n\n".utf8)).isEmpty)
    }
}

@Suite("Device identity")
struct DeviceIdentityTests {
    @Test("A generated device id passes the phone's check")
    func generatedId() {
        let id = DeviceId.generate()
        #expect(DeviceId.isValid(id))
        #expect(id.count >= 32 && id.count <= 38)
    }

    @Test("The phone accepts 32 to 38 letters, digits, underscore and dash")
    func idRules() {
        #expect(DeviceId.isValid(String(repeating: "a", count: 32)))
        #expect(DeviceId.isValid(String(repeating: "a", count: 38)))
        #expect(!DeviceId.isValid(String(repeating: "a", count: 31)))
        #expect(!DeviceId.isValid(String(repeating: "a", count: 39)))
        #expect(!DeviceId.isValid("has spaces in it............"))
        #expect(!DeviceId.isValid(""))
    }

    @Test("The discovery packet carries the port and the version")
    func discoveryPacket() {
        let identity = DeviceIdentity(id: String(repeating: "a", count: 32), name: "My Mac")
        let packet = identity.discoveryPacket(tcpPort: 1716)
        #expect(packet.type == "kdeconnect.identity")
        #expect(packet.string("deviceId") == String(repeating: "a", count: 32))
        #expect(packet.string("deviceName") == "My Mac")
        #expect(packet.int("protocolVersion") == 8)
        #expect(packet.int("tcpPort") == 1716)
    }

    @Test("The secure identity packet lists the capabilities")
    func secureIdentityPacket() {
        let identity = DeviceIdentity(id: String(repeating: "b", count: 32), name: "My Mac")
        let packet = identity.secureIdentityPacket()
        #expect(packet.type == "kdeconnect.identity")
        #expect(packet.string("deviceType") == "desktop")
        #expect(packet.strings("incomingCapabilities")?.contains("kdeconnect.notification") == true)
        #expect(packet.strings("outgoingCapabilities")?.contains("kdeconnect.sms.messages") == true)
    }

    @Test("An identity reads back from a packet")
    func identityRoundTrip() throws {
        let identity = DeviceIdentity(id: String(repeating: "c", count: 32), name: "Sample Phone")
        let parsed = try #require(DeviceIdentity(packet: identity.secureIdentityPacket()))
        #expect(parsed.id == identity.id)
        #expect(parsed.name == "Sample Phone")
        #expect(parsed.type == .desktop)
    }
}

@Suite("Pairing")
struct PairingTests {
    @Test("A request asks the phone to pair and carries a timestamp")
    func request() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let packet = Pairing.request(now: now)
        #expect(packet.type == "kdeconnect.pair")
        #expect(packet.bool("pair") == true)
        #expect(packet.int("timestamp") == 1_700_000_000)
    }

    @Test("A rejection says no")
    func rejection() {
        let packet = Pairing.reject()
        #expect(packet.bool("pair") == false)
    }
}

@Suite("LAN protocol")
struct LanProtocolTests {
    @Test("The service type and ports match the phone")
    func constants() {
        #expect(LanProtocol.serviceType == "_kdeconnect._udp")
        #expect(LanProtocol.udpDiscoveryPort == 1716)
        #expect(LanProtocol.minimumTCPPort == 1716)
        #expect(LanProtocol.maximumTCPPort == 1764)
    }

    @Test("A TXT record reads the device details")
    func txtRecord() throws {
        let record = try #require(LanProtocol.TXTRecord(txtRecord: [
            "id": "abc",
            "name": "Sample Phone",
            "type": "phone",
            "protocol": "8",
        ]))
        #expect(record.id == "abc")
        #expect(record.name == "Sample Phone")
        #expect(record.protocolVersion == 8)
    }

    @Test("A TXT record without a protocol is version zero")
    func txtRecordWithoutProtocol() throws {
        let record = try #require(LanProtocol.TXTRecord(txtRecord: ["id": "abc", "name": "Sample Phone"]))
        #expect(record.protocolVersion == 0)
    }

    @Test("A TXT record without an id is no record")
    func txtRecordWithoutId() {
        #expect(LanProtocol.TXTRecord(txtRecord: ["name": "Sample Phone"]) == nil)
    }
}
