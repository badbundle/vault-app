import Foundation
import Testing
import VaultRatings

struct AppInstallDateTests {
    @Test
    func read_isWhenTheDirectoryWasMade() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let made = Date(timeIntervalSince1970: 1_800_000_000)
        try FileManager.default.setAttributes([.creationDate: made], ofItemAtPath: directory.path())
        // Adding to it since then changes nothing.
        try Data().write(to: directory.appending(path: "file"))

        #expect(AppInstallDate.read(from: directory) == made)
    }

    @Test
    func read_noDirectory_isNil() {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

        #expect(AppInstallDate.read(from: directory) == nil)
    }
}
