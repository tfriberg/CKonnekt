import Foundation
import Testing
@testable import CKonnektKit

@Suite("Device routing")
struct DeviceRoutingTests {
    @Test("The selected phone stays selected while it is paired")
    func keepsTheSelectedPhone() {
        #expect(
            DeviceRouting.selectedDeviceID(
                selected: "phone-b",
                pairedDeviceIDs: ["phone-a", "phone-b"]
            ) == "phone-b"
        )
    }

    @Test("A removed phone gives way to another paired phone")
    func replacesARemovedPhone() {
        #expect(
            DeviceRouting.selectedDeviceID(
                selected: "phone-a",
                pairedDeviceIDs: ["phone-b"]
            ) == "phone-b"
        )
        #expect(
            DeviceRouting.selectedDeviceID(
                selected: "phone-a",
                pairedDeviceIDs: []
            ) == nil
        )
    }

    @Test("A retry keeps the phone named by the first attempt")
    func retryKeepsItsTarget() {
        #expect(
            DeviceRouting.retryDeviceID(
                original: "phone-a",
                selected: "phone-b",
                pairedDeviceIDs: ["phone-a", "phone-b"]
            ) == "phone-a"
        )
    }

    @Test("Two phones with the same name get different owner labels")
    func duplicateNamesStayExact() {
        let alpha = DeviceRouting.PhoneIdentity(name: "Sample Phone", deviceId: "phone-a")
        let bravo = DeviceRouting.PhoneIdentity(name: "Sample Phone", deviceId: "phone-b")
        #expect(
            DeviceRouting.ownerLabel(name: "Sample Phone", deviceId: "phone-a", peers: [bravo])
                == "Sample Phone · hone-a"
        )
        #expect(
            DeviceRouting.ownerLabel(name: "Sample Phone", deviceId: "phone-b", peers: [alpha])
                == "Sample Phone · hone-b"
        )
        #expect(
            DeviceRouting.ownerLabel(name: "Unique", deviceId: "phone-c", peers: [alpha])
                == "Unique"
        )
    }

    @Test("Owner labels stay different when short id suffixes collide")
    func collidingSuffixesStayExact() {
        let alpha = DeviceRouting.PhoneIdentity(name: "Sample Phone", deviceId: "alpha111111")
        let bravo = DeviceRouting.PhoneIdentity(name: "Sample Phone", deviceId: "bravo111111")
        let alphaLabel = DeviceRouting.ownerLabel(
            name: "Sample Phone",
            deviceId: alpha.deviceId,
            peers: [bravo]
        )
        let bravoLabel = DeviceRouting.ownerLabel(
            name: "Sample Phone",
            deviceId: bravo.deviceId,
            peers: [alpha]
        )
        #expect(alphaLabel != bravoLabel)
        #expect(alphaLabel != "Sample Phone · 111111")
        #expect(bravoLabel != "Sample Phone · 111111")
        #expect(alphaLabel.hasPrefix("Sample Phone · "))
        #expect(bravoLabel.hasPrefix("Sample Phone · "))
    }

    @Test("Stored data belongs to exactly one phone")
    func ownershipIsExact() {
        #expect(DeviceRouting.recordBelongs(storedDeviceID: "phone-a", incomingDeviceID: "phone-a"))
        #expect(DeviceRouting.recordBelongs(storedDeviceID: "phone-a", incomingDeviceID: "phone-b") == false)
        #expect(DeviceRouting.recordBelongs(storedDeviceID: "", incomingDeviceID: "phone-a") == false)
        #expect(DeviceRouting.recordBelongs(storedDeviceID: "", incomingDeviceID: "") == false)
    }
}

@Suite("Device-scoped identifiers")
struct DeviceScopedIdentifierTests {
    @Test("An identifier survives a round trip")
    func roundTrip() throws {
        let original = DeviceScopedIdentifier(deviceId: "phone-a", localId: "alert-42")
        let decoded = try #require(DeviceScopedIdentifier(encoded: original.encoded))
        #expect(decoded == original)
    }

    @Test("Separators inside an id cannot make two identifiers look alike")
    func encodesSeparators() {
        let first = DeviceScopedIdentifier(deviceId: "phone.a", localId: "b|c")
        let second = DeviceScopedIdentifier(deviceId: "phone", localId: "a.b|c")
        #expect(first.encoded != second.encoded)
        #expect(DeviceScopedIdentifier(encoded: first.encoded) == first)
        #expect(DeviceScopedIdentifier(encoded: second.encoded) == second)
    }
}
