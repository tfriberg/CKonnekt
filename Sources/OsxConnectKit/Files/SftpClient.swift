import Foundation

/// One file or folder on the phone.
public struct SftpEntry: Sendable, Equatable, Identifiable {
    /// The name of the file or folder.
    public let name: String
    /// The path on the phone.
    public let path: String
    /// True when it is a folder.
    public let isDirectory: Bool
    /// How many bytes it has. A folder has none.
    public let size: Int
    /// When it was last changed.
    public let modified: Date?

    public var id: String { path }

    public init(
        name: String,
        path: String,
        isDirectory: Bool,
        size: Int,
        modified: Date? = nil
    ) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
    }
}

/// Why the phone's files could not be read.
public enum SftpError: Error, LocalizedError, Equatable {
    /// The phone is not sharing its files.
    case noServer
    /// The phone has no such file.
    case notFound(String)
    /// The phone said no.
    case refused(String)

    public var errorDescription: String? {
        switch self {
        case .noServer:
            return "The phone is not sharing its files."
        case .notFound(let path):
            return "The phone has no file at \(path)."
        case .refused(let reason):
            return reason
        }
    }
}

/// The phone's file server, seen from the Mac.
///
/// The phone runs an SFTP server of its own. The Mac asks it to start and
/// then talks to it with the system sftp program, which speaks the same
/// protocol every other program does. The password is handed over through
/// a small helper and never written down.
public struct SftpClient: Sendable {
    /// The address the phone's server listens on.
    public let host: String
    /// The port the phone's server listens on.
    public let port: UInt16
    /// The name to log in with.
    public let user: String
    /// The password to log in with.
    public let password: String
    /// A key to log in with, for a server that asks for one.
    public let identityFile: URL?

    public init(
        host: String,
        port: UInt16,
        user: String,
        password: String,
        identityFile: URL? = nil
    ) {
        self.host = host
        self.port = port
        self.user = user
        self.password = password
        self.identityFile = identityFile
    }

    /// The files in a folder on the phone.
    public func list(_ path: String) throws -> [SftpEntry] {
        let output = try run("ls -l \(quote(path))")
        let listing = SftpListing.parse(output, in: path)
        if listing.entries.isEmpty, listing.messages.isEmpty == false {
            throw SftpError.refused(listing.messages.joined(separator: " "))
        }
        return listing.entries
    }

    /// Takes a file from the phone.
    public func download(_ path: String, to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let output = try run("get \(quote(path)) \(quote(url.path))")
        guard FileManager.default.fileExists(atPath: url.path) else {
            let listing = SftpListing.parse(output)
            throw SftpError.refused(
                listing.messages.isEmpty ? "The file did not come from the phone." : listing.messages.joined(separator: " ")
            )
        }
    }

    /// Runs one command on the phone's server.
    private func run(_ command: String) throws -> String {
        guard host.isEmpty == false else { throw SftpError.noServer }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sftp")
        var arguments = [
            "-q",
            "-P", String(port),
            "-o", "StrictHostKeyChecking=no",
            "-o", "UserKnownHostsFile=/dev/null",
            "-o", "LogLevel=ERROR",
        ]
        if let identityFile {
            arguments += ["-i", identityFile.path, "-o", "PreferredAuthentications=publickey"]
        }
        arguments.append("\(user)@\(host)")
        process.arguments = arguments

        var environment = ProcessInfo.processInfo.environment
        environment["SSH_ASKPASS"] = try SftpAskpass.program().path
        environment["SSH_ASKPASS_REQUIRE"] = "force"
        environment["DISPLAY"] = environment["DISPLAY"] ?? ":0"
        environment["OSXCONNECT_SFTP_PASSWORD"] = password
        process.environment = environment

        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        // The errors go into the same pipe, so neither one can fill up and
        // stop the other from being read.
        process.standardError = output

        do {
            try process.run()
        } catch {
            throw SftpError.refused("The sftp program could not be started.")
        }

        input.fileHandleForWriting.write(Data((command + "\nquit\n").utf8))
        input.fileHandleForWriting.closeFile()

        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let text = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw SftpError.refused(SftpListing.parse(text).messages.joined(separator: " "))
        }
        return text
    }

    /// A path the sftp program reads as one path.
    private func quote(_ path: String) -> String {
        "\"" + path.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

/// The helper program that gives the password to the sftp program.
///
/// OpenSSH asks another program for the password when it cannot ask the
/// terminal. The program is written to the app's own temporary folder and
/// reads the password from the environment, so the password is never on
/// disk.
enum SftpAskpass {
    /// The name of the environment variable the password comes in.
    static let passwordVariable = "OSXCONNECT_SFTP_PASSWORD"

    /// The helper program, made ready to run.
    static func program() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "OsxConnect-sftp", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "askpass.sh")
        // The name of the variable is put in by Swift, so the script reads
        // the password from the environment the sftp program was given.
        let script = """
        #!/bin/sh
        printf '%s\\n' "$\(passwordVariable)"
        """
        try Data(script.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }
}
