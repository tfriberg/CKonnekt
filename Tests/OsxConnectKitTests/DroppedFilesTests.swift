import Foundation
import Testing
@testable import OsxConnectKit

@Suite("Dropped files")
struct DroppedFilesTests {
    /// A folder with files in it, made for the test.
    private func makeFolder(_ name: String, files: Int) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "OsxConnect-tests")
            .appending(path: name)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in 0..<files {
            let file = folder.appending(path: "file-\(index).txt")
            try Data("hello".utf8).write(to: file)
        }
        return folder
    }

    @Test("A file that was dropped is the file itself")
    func oneFile() throws {
        let folder = try makeFolder("one", files: 1)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "file-0.txt")

        let files = DroppedFiles.expand([file])
        #expect(files == [file])
    }

    @Test("A folder that was dropped sends the files inside it")
    func folder() throws {
        let folder = try makeFolder("folder", files: 3)
        defer { try? FileManager.default.removeItem(at: folder) }

        let files = DroppedFiles.expand([folder])
        #expect(files.count == 3)
        // The temporary folder is a link to the real one, so the paths are
        // compared the way the file system sees them.
        let root = folder.resolvingSymlinksInPath().path
        #expect(files.allSatisfy { $0.resolvingSymlinksInPath().path.hasPrefix(root) })
    }

    @Test("A drop with more files than the app takes is refused")
    func tooManyFiles() throws {
        let folder = try makeFolder("many", files: 60)
        defer { try? FileManager.default.removeItem(at: folder) }

        let files = DroppedFiles.expand([folder])
        // The walk stops one file over the limit, so the app can say how
        // many there were without walking the whole folder.
        #expect(files.count == DroppedFiles.maximumFiles + 1)
        #expect(files.count > DroppedFiles.maximumFiles)
    }

    @Test("A file that is not there is not sent")
    func missingFile() {
        let missing = FileManager.default.temporaryDirectory
            .appending(path: "OsxConnect-tests-missing.txt")
        #expect(DroppedFiles.expand([missing]).isEmpty)
    }
}
