import Foundation
import Testing

@testable import CKonnektKit

/// The Mac does not keep trying a device it cannot reach.
///
/// A short burst of tries covers a link that dropped for a moment. A device
/// that is really gone is left alone, and the user can ask for a reconnect.
@Suite("Trying a device that is gone")
struct ReconnectPolicyTests {
    @Test("The Mac tries a device three times on its own")
    func threeTries() {
        #expect(ReconnectPolicy.maximumAutomaticTries == 3)
        #expect(ReconnectPolicy.delay(afterTries: 0) == 1)
        #expect(ReconnectPolicy.delay(afterTries: 1) == 2)
        #expect(ReconnectPolicy.delay(afterTries: 2) == 4)
    }

    @Test("The tries are spent, so no more are scheduled")
    func stopsAfterThreeTries() {
        #expect(ReconnectPolicy.delay(afterTries: 3) == nil)
        #expect(ReconnectPolicy.delay(afterTries: 4) == nil)
        #expect(ReconnectPolicy.delay(afterTries: 40) == nil)
    }

    @Test("The wait grows between the tries")
    func theWaitGrows() {
        let delays = (0..<ReconnectPolicy.maximumAutomaticTries).compactMap {
            ReconnectPolicy.delay(afterTries: $0)
        }
        #expect(delays == [1, 2, 4])
        #expect(delays == delays.sorted())
    }
}

/// What a device card offers for a device in a given state.
@Suite("The action on a device card")
struct DeviceActionTests {
    @Test("An offline device offers a reconnect")
    func offlineOffersReconnect() {
        #expect(DeviceKind.phone.action(for: .offline) == .reconnect)
        #expect(DeviceKind.desktop.action(for: .offline) == .reconnect)
        #expect(DeviceKind.unknown.action(for: .offline) == .reconnect)
    }

    @Test("A device that is there offers a locate, when it has a ringer")
    func connectedOffersLocate() {
        #expect(DeviceKind.phone.action(for: .connected) == .locate)
        #expect(DeviceKind.tablet.action(for: .connected) == .locate)
    }

    @Test("A computer has no ringer, so it is not located")
    func computerIsNotLocated() {
        #expect(DeviceKind.desktop.action(for: .connected) == nil)
        #expect(DeviceKind.laptop.action(for: .connected) == nil)
        #expect(DeviceKind.tv.action(for: .connected) == nil)
        #expect(DeviceKind.unknown.action(for: .connected) == nil)
    }

    @Test("A device that is still connecting keeps the locate action, greyed out")
    func connectingKeepsTheLocateAction() {
        #expect(DeviceKind.phone.action(for: .connecting) == .locate)
        #expect(DeviceKind.phone.action(for: .discovered) == .locate)
    }
}
