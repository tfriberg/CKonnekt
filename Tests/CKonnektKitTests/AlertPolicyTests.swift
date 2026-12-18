import Foundation
import Testing

@testable import CKonnektKit

@Suite("Alert policy")
struct AlertPolicyTests {
    /// An alert from an app that is not blocked reaches the user.
    @Test("An alert from an app that is not blocked is shown")
    func anAllowedAlertIsShown() {
        let alert = makeAlert(appName: "Signal")
        #expect(AlertPolicy.decision(for: alert, blockedApps: ["Spotify"]) == .show)
    }

    /// An alert from an app the user has stopped is dropped.
    @Test("An alert from a blocked app is dropped")
    func aBlockedAlertIsDropped() {
        let alert = makeAlert(appName: "Spotify")
        #expect(AlertPolicy.decision(for: alert, blockedApps: ["Spotify"]) == .drop)
    }

    /// An alert during quiet mode is kept in the app, but not shown.
    @Test("An alert during quiet mode is recorded without being shown")
    func aSuppressedAlertIsRecordedOnly() {
        let alert = makeAlert(appName: "Signal")
        #expect(AlertPolicy.decision(
            for: alert,
            blockedApps: [],
            isSuppressed: true
        ) == .recordOnly)
    }

    /// A blocked app stays blocked while quiet mode is on.
    @Test("A blocked app is still dropped during quiet mode")
    func aBlockedAlertWinsOverQuietMode() {
        let alert = makeAlert(appName: "Spotify")
        #expect(AlertPolicy.decision(
            for: alert,
            blockedApps: ["Spotify"],
            isSuppressed: true
        ) == .drop)
    }

    /// The app name can come in with different spaces and letters.
    @Test("The name is compared without regard to case and spaces")
    func theNameIsForgiving() {
        #expect(AlertPolicy.isBlocked(" spotify ", blockedApps: ["Spotify"]))
        #expect(AlertPolicy.isBlocked("Spotify", blockedApps: [" spotify "]))
        #expect(AlertPolicy.isBlocked("Spotify", blockedApps: []) == false)
    }

    /// An alert with no app name is not blocked by anything.
    @Test("An alert with no app name is shown")
    func anAlertWithoutAnAppName() {
        let alert = makeAlert(appName: "")
        #expect(AlertPolicy.decision(for: alert, blockedApps: ["", "Spotify"]) == .show)
    }

    /// The phone sends the alerts it already had when the Mac asks for them
    /// with the silent flag. The stock desktop client keeps those in its list
    /// and shows no popup for them.
    @Test("A silent alert is recorded without being shown")
    func aSilentAlertIsRecordedOnly() {
        let packet = NetworkPacket(type: .notification, body: [
            "id": .string("alert-1"),
            "appName": .string("Signal"),
            "title": .string("Alex"),
            "silent": .bool(true),
        ])
        guard let alert = PhoneAlert.parse(packet) else {
            Issue.record("the silent alert was not read")
            return
        }
        #expect(AlertPolicy.decision(for: alert, blockedApps: []) == .recordOnly)
    }

    /// A dismissal goes through even when the app is blocked, so the phone
    /// and the Mac do not drift apart.
    @Test("A dismissal is never blocked")
    func aDismissalIsNeverBlocked() {
        var packet = NetworkPacket(type: .notification, body: [
            "id": .string("alert-1"),
            "appName": .string("Spotify"),
            "isCancel": .bool(true),
        ])
        guard let alert = PhoneAlert.parse(packet) else {
            Issue.record("the dismissal was not read")
            return
        }
        #expect(AlertPolicy.decision(for: alert, blockedApps: ["Spotify"]) == .remove)

        // The phone does not say which app a dismissal came from.
        packet.body["appName"] = .string("")
        guard let withoutApp = PhoneAlert.parse(packet) else {
            Issue.record("the dismissal was not read")
            return
        }
        #expect(AlertPolicy.decision(for: withoutApp, blockedApps: ["Spotify"]) == .remove)
        #expect(AlertPolicy.decision(
            for: withoutApp,
            blockedApps: ["Spotify"],
            isSuppressed: true
        ) == .remove)
    }

    private func makeAlert(appName: String) -> PhoneAlert {
        let packet = NetworkPacket(type: .notification, body: [
            "id": .string("alert-1"),
            "appName": .string(appName),
            "title": .string("Alex"),
        ])
        return PhoneAlert.parse(packet) ?? PhoneAlert(
            id: "alert-1",
            appName: appName,
            title: "",
            text: "",
            timestamp: nil,
            actionTitles: [],
            replyId: nil,
            isClearable: true,
            isSilent: false,
            isCancelled: false,
            conversation: []
        )
    }
}
