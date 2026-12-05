import Cocoa
import QuickLookThumbnailing

/// Finder-quality thumbnails from Quick Look, cached per file and date.
@MainActor
final class Thumbnails {
    static let shared = Thumbnails()

    private let cache = NSCache<NSString, NSImage>()
    private var waiting: [NSString: [(NSImage) -> Void]] = [:]

    init() {
        cache.countLimit = 600
    }

    private func key(_ shot: Shot, _ size: CGFloat) -> NSString {
        "\(shot.url.path)|\(shot.date.timeIntervalSinceReferenceDate)|\(Int(size))" as NSString
    }

    func cached(_ shot: Shot, size: CGFloat) -> NSImage? {
        cache.object(forKey: key(shot, size))
    }

    /// Calls `completion` on the main thread once the thumbnail is ready (right away if cached).
    func load(_ shot: Shot, size: CGFloat, completion: @escaping (NSImage) -> Void) {
        let key = key(shot, size)
        if let image = cache.object(forKey: key) {
            completion(image)
            return
        }
        if waiting[key] != nil {
            waiting[key]?.append(completion)
            return
        }
        waiting[key] = [completion]
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: shot.url, size: CGSize(width: size, height: size), scale: scale, representationTypes: .thumbnail)
        let keyString = key as String
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
            let cgImage = representation?.cgImage
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let key = keyString as NSString
                    let image: NSImage
                    if let cgImage {
                        image = NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale))
                        self.cache.setObject(image, forKey: key)
                    } else {
                        image = NSWorkspace.shared.icon(forFile: shot.url.path) // not cached: may succeed later
                    }
                    let callbacks = self.waiting.removeValue(forKey: key) ?? []
                    callbacks.forEach { $0(image) }
                }
            }
        }
    }
}
