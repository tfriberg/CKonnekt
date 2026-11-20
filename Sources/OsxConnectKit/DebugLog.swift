import Foundation

/// Writes debug lines to the console and to a file.
///
/// The file matters when the app is started from Finder or the Dock, where
/// there is no console to read. Debug builds only.
public enum DebugLog {
    /// Where the file goes.
    public static let path = "/tmp/osxconnect-debug.log"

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
        let url = URL(fileURLWithPath: path)
        lock.lock()
        defer { lock.unlock() }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
        #endif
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
