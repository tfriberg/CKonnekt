import Foundation
import Testing
@testable import CKonnektKit

@Suite("The kind of a paired device")
struct DeviceKindTests {
    @Test("A computer cannot ring")
    func computerCannotRing() {
        #expect(DeviceKind(rawType: "desktop").canRing == false)
        #expect(DeviceKind(rawType: "laptop").canRing == false)
    }

    @Test("A phone can ring")
    func phoneCanRing() {
        #expect(DeviceKind(rawType: "phone").canRing)
        #expect(DeviceKind(rawType: "tablet").canRing)
    }

    @Test("A peer that says nothing keeps its actions")
    func unknownKeepsItsActions() {
        #expect(DeviceKind(rawType: "unknown").canRing)
        #expect(DeviceKind(rawType: "").canRing)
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
