import Foundation
import Testing
@testable import CKonnektKit

@Suite("The kind of a paired device")
struct DeviceKindTests {
    @Test("A computer cannot be located")
    func computerCannotBeLocated() {
        #expect(DeviceKind(rawType: "desktop").canBeLocated == false)
        #expect(DeviceKind(rawType: "laptop").canBeLocated == false)
    }

    @Test("A phone can be located")
    func phoneCanBeLocated() {
        #expect(DeviceKind(rawType: "phone").canBeLocated)
        #expect(DeviceKind(rawType: "tablet").canBeLocated)
    }

    @Test("A peer that says nothing is not located")
    func unknownIsNotLocated() {
        #expect(DeviceKind(rawType: "unknown").canBeLocated == false)
        #expect(DeviceKind(rawType: "").canBeLocated == false)
    }

    @Test("A peer that says nothing is still a device")
    func unknownIsADevice() {
        #expect(DeviceKind(rawType: "").title == "Device")
        #expect(DeviceKind(rawType: "unknown").symbol == "questionmark.circle")
    }

    @Test("A computer is called a computer")
    func computerTitle() {
        #expect(DeviceKind(rawType: "desktop").title == "Computer")
        #expect(DeviceKind(rawType: "laptop").title == "Computer")
        #expect(DeviceKind(rawType: "phone").title == "Phone")
    }

    @Test("Every kind has its own symbol")
    func everyKindHasASymbol() {
        let symbols = DeviceKind.allCases.map(\.symbol)
        #expect(Set(symbols).count == symbols.count)
        #expect(DeviceKind(rawType: "desktop").symbol == "desktopcomputer")
    }
}
