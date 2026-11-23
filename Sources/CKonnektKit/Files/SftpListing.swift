import Foundation

/// Reads what the sftp program says about a folder.
///
/// The listing looks like the one `ls -l` gives, with one line per file:
///
///     -rw-r--r--    ? user   wheel      107 Nov 20 12:50 /storage/notes.txt
///     drwxr-xr-x    ? user   wheel      4096 Nov 20 12:50 /storage/DCIM
///
/// The name can have spaces in it, so the line is read from both ends: the
/// mode and the size from the front, the name from the back.
public enum SftpListing {
    /// What a listing says.
    public struct Result: Sendable, Equatable {
        /// The files in the folder.
        public let entries: [SftpEntry]
        /// The lines that were not files: the complaints of the server.
        public let messages: [String]

        public init(entries: [SftpEntry] = [], messages: [String] = []) {
            self.entries = entries
            self.messages = messages
        }
    }

    /// Reads a listing.
    ///
    /// The folder the listing came from is needed because the phone's server
    /// gives only the name of each file, without the path to it.
    public static func parse(_ output: String, in directory: String? = nil) -> Result {
        var entries: [SftpEntry] = []
        var messages: [String] = []

        for line in output.split(separator: "\n", omittingEmptySubsequences: true) {
            let text = String(line)
            // The program echoes the commands it runs after its prompt.
            guard text.hasPrefix("sftp>") == false else { continue }
            // The program says what it is doing on its way in.
            guard chatter.contains(text.trimmingCharacters(in: .whitespaces)) == false else { continue }
            if let entry = parseLine(text, in: directory) {
                entries.append(entry)
            } else {
                messages.append(text.trimmingCharacters(in: .whitespaces))
            }
        }
        return Result(entries: entries, messages: messages)
    }

    /// The lines the sftp program writes that are not errors.
    private static let chatter = [
        "Password authentication",
        "Entering interactive mode.",
    ]

    /// Reads one line of a listing.
    private static func parseLine(_ line: String, in directory: String?) -> SftpEntry? {
        let parts = line.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 8 else { return nil }

        // The mode comes first: a letter that says what the file is, and
        // nine letters that say who may read it. A plain file starts with a
        // dash, a folder with a "d" and a link with an "l".
        let mode = String(parts[0])
        guard mode.count >= 10 else { return nil }
        let kind = mode.first!
        guard "-dlbcpsD".contains(kind) else { return nil }
        let permissions = mode.dropFirst()
        guard permissions.count >= 9 else { return nil }
        guard permissions.prefix(9).allSatisfy({ "rwxstST-".contains($0) }) else { return nil }

        // The link count, the owner and the group come next, then the size.
        guard let size = Int(parts[4]) else { return nil }

        // The date takes three words: the month, the day and the time or
        // the year. The name is everything after it.
        let month = monthNumber(String(parts[5]))
        guard month != nil, let day = Int(parts[6]) else { return nil }
        let time = String(parts[7])
        let name = parts.dropFirst(8).joined(separator: " ")
        guard name.isEmpty == false else { return nil }

        return SftpEntry(
            name: (name as NSString).lastPathComponent,
            path: fullPath(name, in: directory),
            isDirectory: kind == "d",
            size: size,
            modified: date(month: month!, day: day, time: time)
        )
    }

    /// The path to a file in the folder.
    ///
    /// The phone's server gives only the name of the file. The path is the
    /// name in the folder that was asked for.
    private static func fullPath(_ name: String, in directory: String?) -> String {
        guard let directory, directory.isEmpty == false else { return name }
        // Some servers give the whole path already.
        guard name.hasPrefix("/") == false else { return name }
        let folder = directory.hasSuffix("/") ? String(directory.dropLast()) : directory
        return folder + "/" + name
    }

    /// The number of a month, from its three letter name.
    private static func monthNumber(_ name: String) -> Int? {
        let months = [
            "Jan", "Feb", "Mar", "Apr", "May", "Jun",
            "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
        ]
        guard let index = months.firstIndex(of: name) else { return nil }
        return index + 1
    }

    /// The date of a file.
    ///
    /// The listing gives the day and the time for a file of this year, and
    /// the year itself for an older one.
    private static func date(month: Int, day: Int, time: String) -> Date? {
        var components = DateComponents()
        components.month = month
        components.day = day
        components.hour = 12
        components.minute = 0

        if let year = Int(time) {
            components.year = year
        } else if time.contains(":") {
            let pieces = time.split(separator: ":")
            components.hour = Int(pieces.first ?? "12") ?? 12
            components.minute = Int(pieces.count > 1 ? pieces[1] : "0") ?? 0
        } else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let year = components.year ?? Calendar(identifier: .gregorian).component(.year, from: Date.now)
        components.year = year
        return calendar.date(from: components)
    }
}
