import Foundation
import CKonnektKit

/// A deterministic packet transport for the in-app self-test.
///
/// The self-test must not claim that a phone received something when no
/// phone is present. This transport records the exact packet and target and
/// returns a programmed result, so checks can say "the simulated transport
/// accepted this packet" instead of pretending that Android reported a sent
/// status.
@MainActor
final class SelfTestPacketTransport {
    /// One packet the app tried to send.
    struct Attempt: Sendable {
        let packet: NetworkPacket
        let deviceId: String
    }

    static let shared = SelfTestPacketTransport()

    private var storedOutcome: SendOutcome = .sent
    private var storedAttempts: [Attempt] = []

    /// The result returned by the next sends.
    var outcome: SendOutcome {
        get { storedOutcome }
        set { storedOutcome = newValue }
    }

    /// Every packet the app tried to send.
    var attempts: [Attempt] {
        storedAttempts
    }

    /// The sender that AppModel can use in place of the network manager.
    var sender: @MainActor @Sendable (NetworkPacket, String) -> SendOutcome {
        { [self] packet, deviceId in
            send(packet, to: deviceId)
        }
    }

    /// Removes the old attempts and chooses the result for the next sends.
    func reset(outcome: SendOutcome = .sent) {
        storedOutcome = outcome
        storedAttempts = []
    }

    private func send(_ packet: NetworkPacket, to deviceId: String) -> SendOutcome {
        storedAttempts.append(Attempt(packet: packet, deviceId: deviceId))
        return storedOutcome
    }
}
