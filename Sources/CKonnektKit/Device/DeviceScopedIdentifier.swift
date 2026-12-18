import Foundation

/// An identifier that belongs to one paired phone.
///
/// Android device ids are local to a phone. Two phones can both use the same
/// thread id, contact uid, notification id, or transfer id. CKonnekt keeps
/// the phone id beside every local id so one phone can never act on
/// another's data.
public struct DeviceScopedIdentifier: Hashable, Sendable, CustomStringConvertible {
    /// The paired phone that owns the local identifier.
    public let deviceId: String

    /// The identifier used inside that phone.
    public let localId: String

    public init(deviceId: String, localId: String) {
        self.deviceId = deviceId
        self.localId = localId
    }

    /// A stable, collision-free text form for Notification Center and caches.
    ///
    /// Both parts are encoded, so a colon or another separator inside a
    /// phone's local id cannot make two identifiers look alike.
    public var encoded: String {
        Self.encode(deviceId) + "." + Self.encode(localId)
    }

    /// Reads an identifier written by `encoded`.
    public init?(encoded: String) {
        let parts = encoded.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
              let deviceId = Self.decode(String(parts[0])),
              let localId = Self.decode(String(parts[1]))
        else { return nil }
        self.deviceId = deviceId
        self.localId = localId
    }

    public var description: String { encoded }

    private static func encode(_ value: String) -> String {
        Data(value.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func decode(_ value: String) -> String? {
        var standard = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = standard.count % 4
        if remainder != 0 {
            standard += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: standard) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
