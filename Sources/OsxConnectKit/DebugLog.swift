import Foundation

/// Writes debug lines to the console and to a file.
///
/// The file matters when the app is started from Finder or the Dock, where
/// there is no console to read. Debug builds only.
public enum DebugLog {
    /// Where the file goes.
    public static let path = "/tmp/osxconnect-debug.log"

    /// Writes one line.
    public static func write(_ message: String) {
        #if DEBUG
        print(message)
        let line = message + "\n"
        guard let data = line.data(using: .utf8) else { return }
        let url = URL(fileURLWithPath: path)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
        #endif
    }
}
