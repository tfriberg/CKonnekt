import Foundation

/// The files in a drop.
///
/// A drop can hold a folder, and a folder holds more files than anyone
/// wants to send by accident. The files are counted first, and a drop with
/// more files than the app takes is refused with a message.
public enum DroppedFiles {
    /// The most files one drop may carry.
    public static let maximumFiles = 50

    /// The files a drop carries.
    ///
    /// A folder is opened and the files inside it are sent. The walk stops
    /// one file over the limit, so the caller can say how many there were
    /// without walking a whole disk.
    public static func expand(_ urls: [URL], maximum: Int = maximumFiles) -> [URL] {
        var files: [URL] = []
        for url in urls {
            guard files.count <= maximum else { break }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                files += contents(of: url, maximum: maximum + 1 - files.count)
            } else {
                files.append(url)
            }
        }
        return files
    }

    /// The files inside a folder.
    private static func contents(of folder: URL, maximum: Int) -> [URL] {
        guard maximum > 0 else { return [] }
        var files: [URL] = []
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let walker = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        for case let url as URL in walker {
            guard files.count < maximum else { break }
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true else { continue }
            files.append(url)
        }
        return files
    }
}
