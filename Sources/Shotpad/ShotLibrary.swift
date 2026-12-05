import Foundation

/// One file in the watched folder.
struct Shot: Equatable {
    let url: URL
    /// When the file was created (falls back to its modification date).
    let date: Date

    var name: String { url.lastPathComponent }
}

/// Lists the screenshots in a folder, newest first. Pure functions so they can be tested.
enum ShotLibrary {
    /// Pictures, PDFs and screen recordings: everything ⌘⇧3/4/5 can save, plus common image types.
    static let extensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp", "pdf", "mov", "mp4",
    ]

    /// Whether a file belongs in the grid. Hidden files are left out: macOS writes a screenshot as
    /// ".Screenshot …" first and renames it once it's complete.
    static func isShot(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        guard !name.hasPrefix("."), !name.isEmpty else { return false }
        return extensions.contains(url.pathExtension.lowercased())
    }

    /// Newest first; files with the same date are ordered by name, newest-looking name first,
    /// so "Screenshot … 2" comes before "Screenshot …".
    static func sorted(_ shots: [Shot]) -> [Shot] {
        shots.sorted { a, b in
            if a.date != b.date { return a.date > b.date }
            let aName = a.url.deletingPathExtension().lastPathComponent, bName = b.url.deletingPathExtension().lastPathComponent
            return aName.localizedStandardCompare(bName) == .orderedDescending
        }
    }

    static let resourceKeys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey, .isRegularFileKey]

    /// The folder's screenshots, newest first. Not recursive. A missing folder lists nothing.
    static func scan(_ folder: URL, fileManager: FileManager = .default) -> [Shot] {
        guard let urls = try? fileManager.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: resourceKeys, options: [.skipsHiddenFiles]
        ) else { return [] }
        let shots = urls.compactMap { url -> Shot? in
            guard isShot(url),
                  let values = try? url.resourceValues(forKeys: Set(resourceKeys)),
                  values.isRegularFile == true else { return nil }
            let date = values.creationDate ?? values.contentModificationDate ?? .distantPast
            return Shot(url: url.standardizedFileURL, date: date)
        }
        return sorted(shots)
    }

    /// After the list changes, keeps the same files selected. If none of them is left (they were
    /// trashed), selects the file now at the position of the first one, like Finder.
    static func selectionAfterReload(old: [Shot], selected: Set<Int>, new: [Shot]) -> Set<Int> {
        guard !new.isEmpty, !selected.isEmpty else { return [] }
        let selectedURLs = Set(selected.compactMap { old.indices.contains($0) ? old[$0].url : nil })
        let kept = Set(new.indices.filter { selectedURLs.contains(new[$0].url) })
        if !kept.isEmpty { return kept }
        return [min(selected.min() ?? 0, new.count - 1)]
    }
}

extension URL {
    /// "~/Desktop/screenshot" for display.
    var abbreviatedPath: String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
