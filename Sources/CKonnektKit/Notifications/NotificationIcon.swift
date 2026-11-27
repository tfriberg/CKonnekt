import CryptoKit
import Foundation

/// The small PNG payload that carries a phone notification's app icon.
///
/// The stock Android app identifies the PNG with the MD5 digest of its
/// bytes. MD5 is used here only to match that protocol field and to reject a
/// payload that does not belong to the notification.
public enum NotificationIconPayload {
    /// The protocol's digest of the icon bytes.
    public static func digest(of data: Data) -> String {
        Insecure.MD5.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// True when the icon bytes are the ones the phone named.
    public static func matches(data: Data, expectedHash: String) -> Bool {
        guard let hash = normalizedHash(expectedHash) else { return false }
        return digest(of: data).caseInsensitiveCompare(hash) == .orderedSame
    }

    /// A safe hash made only of lower-case hexadecimal digits.
    ///
    /// The hash becomes a file name in the icon cache, so anything else is
    /// refused before it can escape that folder.
    public static func normalizedHash(_ hash: String) -> String? {
        let normalized = hash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.count == 32 else { return nil }
        guard normalized.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        return normalized
    }
}

/// Keeps notification icons by the hash the phone gives them.
///
/// Android sends an icon only when it changes. On later snapshots it sends
/// only the hash, because it expects the other end to still have the icon.
/// Keeping the PNG here makes that promise true across app restarts too.
public struct NotificationIconCache: Sendable {
    /// The folder holding the cached PNG files.
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// The cached icon for a hash, when it is still there.
    public func data(for hash: String) -> Data? {
        guard let hash = NotificationIconPayload.normalizedHash(hash) else { return nil }
        guard let data = try? Data(contentsOf: fileURL(for: hash)) else { return nil }
        guard NotificationIconPayload.matches(data: data, expectedHash: hash) else { return nil }
        return data
    }

    /// Saves an icon under the hash the phone gave it.
    ///
    /// The bytes are checked against the hash before they are written, so a
    /// payload for another notification cannot replace this one.
    @discardableResult
    public func store(_ data: Data, for hash: String) -> Bool {
        guard NotificationIconPayload.matches(data: data, expectedHash: hash) else {
            return false
        }
        guard let hash = NotificationIconPayload.normalizedHash(hash) else { return false }
        do {
            // The folder holds the icons of the phone's notifications, so it
            // is closed to the other accounts on this Mac.
            FilePrivacy.makePrivateDirectory(at: directory)
            let url = fileURL(for: hash)
            try data.write(to: url, options: .atomic)
            FilePrivacy.makePrivateFile(at: url)
            return true
        } catch {
            return false
        }
    }

    /// The file name for a hash.
    private func fileURL(for hash: String) -> URL {
        directory.appending(path: hash + ".png", directoryHint: .notDirectory)
    }
}
