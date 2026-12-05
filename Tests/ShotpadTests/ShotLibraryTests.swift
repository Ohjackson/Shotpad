import XCTest
import Carbon.HIToolbox
@testable import Shotpad

final class ShotLibraryTests: XCTestCase {
    private func shot(_ name: String, _ seconds: TimeInterval) -> Shot {
        Shot(url: URL(fileURLWithPath: "/tmp/\(name)"), date: Date(timeIntervalSinceReferenceDate: seconds))
    }

    func testFiltersScreenshotFiles() {
        XCTAssertTrue(ShotLibrary.isShot(URL(fileURLWithPath: "/a/Screenshot 2026-12-05 at 20.51.03.png")))
        XCTAssertTrue(ShotLibrary.isShot(URL(fileURLWithPath: "/a/스크린샷 2026-12-05 오후 8.51.03.PNG")))
        XCTAssertTrue(ShotLibrary.isShot(URL(fileURLWithPath: "/a/Screen Recording.mov")))
        XCTAssertTrue(ShotLibrary.isShot(URL(fileURLWithPath: "/a/photo.jpeg")))
        XCTAssertFalse(ShotLibrary.isShot(URL(fileURLWithPath: "/a/.Screenshot 2026-12-05 at 20.51.03.png")))
        XCTAssertFalse(ShotLibrary.isShot(URL(fileURLWithPath: "/a/notes.txt")))
        XCTAssertFalse(ShotLibrary.isShot(URL(fileURLWithPath: "/a/.DS_Store")))
        XCTAssertFalse(ShotLibrary.isShot(URL(fileURLWithPath: "/a/archive")))
    }

    func testSortsNewestFirstThenByName() {
        let sorted = ShotLibrary.sorted([shot("a.png", 10), shot("c.png", 30), shot("b.png", 20),
                                         shot("Shot.png", 40), shot("Shot 2.png", 40)])
        XCTAssertEqual(sorted.map(\.name), ["Shot 2.png", "Shot.png", "c.png", "b.png", "a.png"])
    }

    func testScanListsOnlyScreenshotsNewestFirst() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ShotpadTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let files = ["old.png": 100.0, "new.png": 300.0, "middle.jpg": 200.0, ".hidden.png": 400.0, "readme.txt": 500.0]
        for (name, seconds) in files {
            let url = folder.appendingPathComponent(name)
            try Data([0x89]).write(to: url)
            let date = Date(timeIntervalSinceReferenceDate: seconds)
            try FileManager.default.setAttributes([.creationDate: date, .modificationDate: date], ofItemAtPath: url.path)
        }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub.png"), withIntermediateDirectories: true)

        XCTAssertEqual(ShotLibrary.scan(folder).map(\.name), ["new.png", "middle.jpg", "old.png"])
    }

    func testScanOfMissingFolderIsEmpty() {
        XCTAssertEqual(ShotLibrary.scan(URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString)")), [])
    }

    func testSelectionFollowsFilesAcrossReload() {
        let a = shot("a.png", 1), b = shot("b.png", 2), c = shot("c.png", 3), d = shot("d.png", 4)
        // A new screenshot arrives at the top: the same files stay selected.
        XCTAssertEqual(ShotLibrary.selectionAfterReload(old: [c, b, a], selected: [1, 2], new: [d, c, b, a]), [2, 3])
        // The selected file was trashed: the one that took its place is selected.
        XCTAssertEqual(ShotLibrary.selectionAfterReload(old: [c, b, a], selected: [1], new: [c, a]), [1])
        // The last one was trashed: the new last one is selected.
        XCTAssertEqual(ShotLibrary.selectionAfterReload(old: [c, b, a], selected: [2], new: [c, b]), [1])
        // Nothing selected stays nothing; an empty folder selects nothing.
        XCTAssertEqual(ShotLibrary.selectionAfterReload(old: [c, b, a], selected: [], new: [d, c, b, a]), [])
        XCTAssertEqual(ShotLibrary.selectionAfterReload(old: [a], selected: [0], new: []), [])
    }

    func testHotKeyDisplayString() {
        XCTAssertEqual(HotKey.standard.displayString, "⇧⌘'")
        XCTAssertEqual(HotKey(keyCode: kVK_Space, modifiers: controlKey | optionKey).displayString, "⌃⌥Space")
        XCTAssertEqual(HotKey(keyCode: kVK_F5, modifiers: 0).displayString, "F5")
    }
}

final class ScreenshotLocationTests: XCTestCase {
    let desktop = Settings.desktop
    let folder = URL(fileURLWithPath: "/Users/me/Desktop/screenshot", isDirectory: true)
    let other = URL(fileURLWithPath: "/Users/me/Pictures", isDirectory: true)

    func testFolderFollowsMacOSUnlessChosen() {
        XCTAssertEqual(Settings.resolveFolder(custom: nil, screenshotLocation: nil), desktop)
        XCTAssertEqual(Settings.resolveFolder(custom: nil, screenshotLocation: folder), folder)
        XCTAssertEqual(Settings.resolveFolder(custom: other, screenshotLocation: folder), other)
    }

    func testLocationHint() {
        // Following macOS, which saves to the Desktop: suggest a folder of their own.
        XCTAssertEqual(LocationHint.current(folder: desktop, follows: true, screenshotLocation: nil), .savingToDesktop)
        XCTAssertEqual(LocationHint.current(folder: desktop, follows: true, screenshotLocation: desktop), .savingToDesktop)
        XCTAssertNil(LocationHint.current(folder: folder, follows: true, screenshotLocation: folder))
        // A chosen folder that macOS doesn't save to.
        XCTAssertEqual(LocationHint.current(folder: other, follows: false, screenshotLocation: folder), .savingElsewhere(folder))
        XCTAssertEqual(LocationHint.current(folder: other, follows: false, screenshotLocation: nil), .savingElsewhere(desktop))
        XCTAssertNil(LocationHint.current(folder: folder, follows: false, screenshotLocation: folder))
    }

    func testScreenshotsOnlyFilter() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ShotpadFilter-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["marked.png", "photo.png", "Screen Recording 2026-12-05.mov", "clip.mov"] {
            try Data([0x89]).write(to: dir.appendingPathComponent(name))
        }
        // What macOS writes on a screenshot: a binary plist `true`.
        let mark = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        let path = dir.appendingPathComponent("marked.png").path
        XCTAssertEqual(mark.withUnsafeBytes { setxattr(path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, mark.count, 0, 0) }, 0)

        let all = ShotLibrary.scan(dir)
        XCTAssertEqual(Set(ShotLibrary.filter(all, screenshotsOnly: true).map(\.name)), ["marked.png", "Screen Recording 2026-12-05.mov"])
        XCTAssertEqual(ShotLibrary.filter(all, screenshotsOnly: false).count, 4)
    }
}
