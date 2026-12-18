import Foundation

/// Writes debug lines to the console and to a file.
///
/// The file matters when the app is started from Finder or the Dock, where
/// there is no console to read. Debug builds only.
///
/// The file is a private one. It lives in the app's own folder in
/// Application Support, it is readable only by the user, and it is kept
/// small. Nothing that the app receives is written to it in full: the log
/// says what came in and what went out, not what the message said. A log
/// that holds a copy of every text message and every password is a file
/// that gets pasted into a bug report.
public enum DebugLog {
    /// Where the file goes.
    ///
    /// It is inside the app's own folder, so it is covered by the same
    /// permissions as the rest of the app's data.
    ///
    /// A run with its own store keeps its own log. A test run must never mix
    /// its lines into the log of the app the user is running.
    public static var path: URL {
        let folder = URL.applicationSupportDirectory
            .appending(path: "CKonnekt", directoryHint: .isDirectory)
            .appending(path: "Logs", directoryHint: .isDirectory)
        let name = hasItsOwnStore ? "ckonnekt-test.log" : "ckonnekt-debug.log"
        return folder.appending(path: name)
    }

    /// True when the run was given a store of its own.
    private static var hasItsOwnStore: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    /// The oldest file kept when the log is rotated.
    ///
    /// The name follows the log it belongs to, so a run with its own log
    /// never moves the log of another run.
    private static func previousName(for url: URL) -> String {
        url.lastPathComponent + ".1"
    }

    /// How large the log may grow before it is rotated.
    ///
    /// Two megabytes is enough for a long session and small enough that a
    /// log attached to a bug report is still readable.
    public static let maximumSize = 2 * 1024 * 1024

    /// Writes one line.
    ///
    /// The lines come from the network thread and from the main thread at
    /// the same time, so the file is written under a lock. Without it, two
    /// lines can land on top of each other and the log loses one of them.
    public static func write(_ message: String) {
        #if DEBUG
        let stamp = Clock.stamp.string(from: Date())
        let line = "[\(stamp)] \(message)"
        print(line)
        let data = (line + "\n").data(using: .utf8) ?? Data()
        let url = path
        lock.lock()
        defer { lock.unlock() }
        rotateIfNeeded(at: url)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
        FilePrivacy.makePrivateFile(at: url)
        #endif
    }

    /// Starts a new file when the old one has grown too large.
    ///
    /// The old file is kept under a second name, so the last two runs are
    /// in the log folder and nothing older is.
    ///
    /// This is internal so the tests can give it a file of their own.
    static func rotateIfNeeded(at url: URL) {
        let manager = FileManager.default
        let folder = url.deletingLastPathComponent()
        FilePrivacy.makePrivateDirectory(at: folder)

        let attributes = try? manager.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size > maximumSize else { return }

        let previous = folder.appending(path: previousName(for: url))
        try? manager.removeItem(at: previous)
        try? manager.moveItem(at: url, to: previous)
        FilePrivacy.makePrivateFile(at: previous)
    }

    /// Keeps two lines from landing on top of each other.
    private static let lock = NSLock()

    /// The clock on each line.
    ///
    /// The time since midnight is enough to see the order of two events that
    /// happen within the same second.
    private enum Clock {
        static let stamp: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm:ss.SSS"
            return formatter
        }()
    }
}
