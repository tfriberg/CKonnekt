import Foundation

/// The files in a drop.
///
/// A drop carries files, not folders. A folder holds more files than anyone
/// wants to send by accident, and sending the files inside one says nothing
/// about the shape it had; that is a feature of its own, and 1.0 does not
/// have it. A folder is refused with a sentence that says so, rather than
/// doing nothing at all.
public enum DroppedFiles {
    /// The most files one drop may carry.
    public static let maximumFiles = 50

    /// What a drop should do.
    ///
    /// Every place a drop can land — the menu bar icon, the window, and the
    /// Files page — asks this one rule, so a drop behaves the same way
    /// wherever it lands.
    public enum Outcome: Equatable {
        /// The files to send.
        case send([URL])
        /// Why nothing is sent, in the words the user reads.
        case refuse(String)
    }

    /// What a drop of these items should do.
    public static func outcome(for urls: [URL], maximum: Int = maximumFiles) -> Outcome {
        var files: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                continue
            }
            if isDirectory.boolValue { return .refuse(foldersAreNotSent) }
            files.append(url)
        }
        if files.isEmpty { return .refuse(nothingToSend) }
        if files.count > maximum { return .refuse(tooManyFiles(maximum)) }
        return .send(files)
    }

    /// The words a drop with a folder in it is refused with.
    public static let foldersAreNotSent =
        "Folders are not sent yet. Drop the files inside it, or use Send File…"

    /// The words a drop with nothing in it is refused with.
    public static let nothingToSend =
        "There was nothing in that drop to send. A file that is not there "
        + "cannot be sent."

    /// The words a drop with more files than the app takes is refused with.
    public static func tooManyFiles(_ maximum: Int = maximumFiles) -> String {
        "Only \(maximum) files can be sent at once. Drop fewer files."
    }
}
