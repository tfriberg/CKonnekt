import Foundation

/// Keeps the files the app writes readable only by the user.
///
/// The app keeps messages, contacts, notification text, clipboard history and
/// the private key of this Mac on disk. On a Mac that several people use,
/// a file that anyone can read is a file that leaks. macOS creates a new
/// file with the permissions of the process, so without this every file the
/// app writes would be readable by the other accounts on the machine.
///
/// The rules are the ones the credentials folder already follows: a folder
/// is `0700` and a file is `0600`. The attributes are set every time, because
/// a file that already exists keeps the permissions it was made with.
public enum FilePrivacy {
    /// The permissions a folder gets: the user may read, write and enter it.
    public static let directoryPermissions = 0o700
    /// The permissions a file gets: the user may read and write it.
    public static let filePermissions = 0o600

    /// Creates a folder that only the user can enter.
    ///
    /// The folder is created when it is not there yet, and its permissions
    /// are set either way.
    public static func makePrivateDirectory(at url: URL) {
        try? FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true
        )
        try? FileManager.default.setAttributes(
            [.posixPermissions: directoryPermissions],
            ofItemAtPath: url.path
        )
    }

    /// Makes a file readable only by the user.
    ///
    /// The file is not created here. A file that is not there has nothing to
    /// protect, and the caller is the one that knows how to write it.
    public static func makePrivateFile(at url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.setAttributes(
            [.posixPermissions: filePermissions],
            ofItemAtPath: url.path
        )
    }

    /// Writes a file that only the user can read.
    ///
    /// The write goes to a temporary file first and is then moved into place,
    /// so a crash halfway through never leaves half a file behind.
    public static func writePrivate(_ data: Data, to url: URL) throws {
        let folder = url.deletingLastPathComponent()
        makePrivateDirectory(at: folder)
        try data.write(to: url, options: .atomic)
        makePrivateFile(at: url)
    }

    /// The permissions of a file, for the self-test and the tests.
    public static func permissions(of url: URL) -> Int? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.posixPermissions] as? NSNumber)?.intValue
    }
}
