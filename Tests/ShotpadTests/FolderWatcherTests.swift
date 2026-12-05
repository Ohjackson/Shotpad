import XCTest
@testable import Shotpad

final class FolderWatcherTests: XCTestCase {
    func testReportsAddedAndRemovedFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ShotpadWatch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        var expectation = self.expectation(description: "added")
        let watcher = FolderWatcher(folder: folder) { expectation.fulfill() }
        // Written the way macOS saves a screenshot: a hidden file, renamed once complete.
        let hidden = folder.appendingPathComponent(".Screenshot.png")
        try Data([0x89]).write(to: hidden)
        try FileManager.default.moveItem(at: hidden, to: folder.appendingPathComponent("Screenshot.png"))
        wait(for: [expectation], timeout: 2)
        XCTAssertEqual(ShotLibrary.scan(folder).map(\.name), ["Screenshot.png"])

        expectation = self.expectation(description: "removed")
        try FileManager.default.removeItem(at: folder.appendingPathComponent("Screenshot.png"))
        wait(for: [expectation], timeout: 2)
        XCTAssertEqual(ShotLibrary.scan(folder), [])
        withExtendedLifetime(watcher) {}
    }
}
