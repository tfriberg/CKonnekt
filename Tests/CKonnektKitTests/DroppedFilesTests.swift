import Foundation
import Testing
@testable import CKonnektKit

@Suite("Dropped files")
struct DroppedFilesTests {
    /// A folder with files in it, made for the test.
    private func makeFolder(_ name: String, files: Int) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-tests")
            .appending(path: name)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in 0..<files {
            let file = folder.appending(path: "file-\(index).txt")
            try Data("hello".utf8).write(to: file)
        }
        return folder
    }

    @Test("A drop of one file sends that file")
    func oneFile() throws {
        let folder = try makeFolder("one", files: 1)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "file-0.txt")

        #expect(DroppedFiles.outcome(for: [file]) == .send([file]))
    }

    @Test("A drop of several files sends all of them")
    func severalFiles() throws {
        let folder = try makeFolder("several", files: 3)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = (0..<3).map { folder.appending(path: "file-\($0).txt") }

        #expect(DroppedFiles.outcome(for: files) == .send(files))
    }

    @Test("A drop of a folder says folders are not sent")
    func folder() throws {
        let folder = try makeFolder("folder", files: 3)
        defer { try? FileManager.default.removeItem(at: folder) }

        #expect(
            DroppedFiles.outcome(for: [folder])
                == .refuse(DroppedFiles.foldersAreNotSent)
        )
    }

    @Test("A folder among files refuses the whole drop")
    func folderAmongFiles() throws {
        let folder = try makeFolder("mixed", files: 1)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "file-0.txt")
        let nested = folder.appending(path: "nested", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)

        #expect(
            DroppedFiles.outcome(for: [file, nested])
                == .refuse(DroppedFiles.foldersAreNotSent)
        )
    }

    @Test("A file that is not there is not sent")
    func missingFile() {
        let missing = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-tests-missing.txt")

        #expect(
            DroppedFiles.outcome(for: [missing])
                == .refuse(DroppedFiles.nothingToSend)
        )
    }

    @Test("A drop with more files than the app takes says so")
    func tooManyFiles() throws {
        let folder = try makeFolder("many", files: 60)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = (0..<60).map { folder.appending(path: "file-\($0).txt") }

        #expect(
            DroppedFiles.outcome(for: files)
                == .refuse(DroppedFiles.tooManyFiles())
        )
    }

    @Test("The most files one drop carries is said to the user once")
    func limitIsSaidOnce() {
        #expect(DroppedFiles.tooManyFiles().contains("\(DroppedFiles.maximumFiles)"))
        #expect(DroppedFiles.foldersAreNotSent.isEmpty == false)
        #expect(DroppedFiles.nothingToSend.isEmpty == false)
    }
}
