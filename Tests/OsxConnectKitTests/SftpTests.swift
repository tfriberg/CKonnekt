import Foundation
import Testing
@testable import OsxConnectKit

@Suite("The phone's file listing")
struct SftpListingTests {
    @Test("A file line gives the name, the size and the kind")
    func fileLine() throws {
        let output = """
        sftp> ls -l /storage
        -rw-r--r--    ? user  wheel         107 Nov 20 12:50 /storage/notes.txt
        drwxr-xr-x    ? user  wheel        4096 Nov 20 12:50 /storage/DCIM
        """
        let listing = SftpListing.parse(output)
        #expect(listing.messages.isEmpty)
        #expect(listing.entries.count == 2)

        let file = try #require(listing.entries.first)
        #expect(file.name == "notes.txt")
        #expect(file.path == "/storage/notes.txt")
        #expect(file.isDirectory == false)
        #expect(file.size == 107)
        #expect(file.modified != nil)

        let folder = try #require(listing.entries.last)
        #expect(folder.name == "DCIM")
        #expect(folder.isDirectory)
    }

    @Test("A name with a space in it is read whole")
    func nameWithSpace() throws {
        let output = "-rw-r--r--    1 user  wheel         512 Nov 20 12:50 /storage/My Notes.txt"
        let listing = SftpListing.parse(output)
        let file = try #require(listing.entries.first)
        #expect(file.name == "My Notes.txt")
        #expect(file.path == "/storage/My Notes.txt")
        #expect(file.size == 512)
    }

    @Test("The complaints of the server are kept apart from the files")
    func messages() {
        let output = """
        sftp> ls -l /storage
        Couldn't stat remote file: No such file or directory
        """
        let listing = SftpListing.parse(output)
        #expect(listing.entries.isEmpty)
        #expect(listing.messages.count == 1)
        #expect(listing.messages.first?.contains("No such file") == true)
    }

    @Test("What the program says on its way in is not a complaint")
    func chatter() {
        let output = """
        Password authentication
        sftp> ls -l /storage
        d---------   2 u0_a999  media_rw     3452 Jul 21 14:20 Alarms
        """
        let listing = SftpListing.parse(output, in: "/storage")
        #expect(listing.messages.isEmpty)
        #expect(listing.entries.count == 1)
    }

    @Test("A folder with nothing in it has no entries and no complaints")
    func emptyFolder() {
        let output = """
        Password authentication
        sftp> ls -l /storage/Alarms
        sftp> quit
        """
        let listing = SftpListing.parse(output, in: "/storage")
        #expect(listing.entries.isEmpty)
        #expect(listing.messages.isEmpty)
    }

    @Test("A file of last year keeps its year")
    func olderFile() throws {
        let output = "-rw-r--r--    1 user  wheel         512 Nov 20  2023 /storage/old.txt"
        let listing = SftpListing.parse(output)
        let file = try #require(listing.entries.first)
        let calendar = Calendar(identifier: .gregorian)
        #expect(calendar.component(.year, from: file.modified ?? .now) == 2023)
    }

    @Test("The phone gives only the name, so the path is made from the folder")
    func bareNames() throws {
        // This is what the phone's own server sends: the name of the file,
        // with no path in front of it.
        let output = """
        d---------   2 u0_a999  media_rw     3452 Jul 21 14:20 Alarms
        d---------   4 u0_a999  media_rw     3452 Jul 24 13:15 DCIM
        """
        let listing = SftpListing.parse(output, in: "/storage/emulated/0")
        #expect(listing.entries.count == 2)
        #expect(listing.entries.first?.name == "Alarms")
        #expect(listing.entries.first?.path == "/storage/emulated/0/Alarms")
        #expect(listing.entries.last?.path == "/storage/emulated/0/DCIM")
        #expect(listing.entries.last?.isDirectory == true)
    }
}

@Suite("The helper that gives the password to the sftp program")
struct SftpAskpassTests {
    @Test("The helper hands over the password from the environment")
    func password() throws {
        let program = try SftpAskpass.program()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [program.path]
        var environment = ProcessInfo.processInfo.environment
        environment[SftpAskpass.passwordVariable] = "s3cret pass"
        process.environment = environment

        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        #expect(process.terminationStatus == 0)
        #expect(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines) == "s3cret pass")
    }
}

@Suite("The phone's file server")
struct SftpPacketsTests {
    @Test("The phone is asked to start its server")
    func request() {
        let packet = SftpPackets.startBrowsing()
        #expect(packet.type == "kdeconnect.sftp.request")
        #expect(packet["startBrowsing"] == .bool(true))
    }

    @Test("The phone's answer gives the address and the password")
    func parse() throws {
        let packet = NetworkPacket(type: .sftp, body: [
            "ip": .string("192.0.2.216"),
            "port": .number(1739),
            "user": .string("kdeconnect"),
            "password": .string("secret"),
            "path": .string("/storage/emulated/0"),
        ])
        let server = try #require(SftpPackets.parse(packet))
        #expect(server.host == "192.0.2.216")
        #expect(server.port == 1739)
        #expect(server.user == "kdeconnect")
        #expect(server.password == "secret")
        #expect(server.places.count == 1)
        #expect(server.places.first?.path == "/storage/emulated/0")
    }

    @Test("A phone that shares several folders names them all")
    func severalPlaces() throws {
        let packet = NetworkPacket(type: .sftp, body: [
            "ip": .string("192.0.2.216"),
            "port": .number(1740),
            "user": .string("kdeconnect"),
            "password": .string("secret"),
            "path": .string("/"),
            "multiPaths": .array([.string("/storage/emulated/0"), .string("/storage/sdcard1")]),
            "pathNames": .array([.string("Phone"), .string("SD card")]),
        ])
        let server = try #require(SftpPackets.parse(packet))
        #expect(server.places.count == 2)
        #expect(server.places.first?.name == "Phone")
        #expect(server.places.last?.name == "SD card")
    }

    @Test("A phone that will not share its files says why")
    func error() {
        let packet = NetworkPacket(type: .sftp, body: [
            "errorMessage": .string("Missing permission"),
        ])
        #expect(SftpPackets.error(in: packet) == "Missing permission")
        #expect(SftpPackets.parse(packet) == nil)
    }
}
