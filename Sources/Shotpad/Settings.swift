import Cocoa
import ServiceManagement

/// User preferences in UserDefaults. Every setter posts `didChange` so the UI re-applies live.
final class Settings {
    static let shared = Settings()
    static let didChange = Notification.Name("Shotpad.settingsDidChange")

    private let defaults = UserDefaults.standard

    private enum Key {
        static let folder = "folder"
        static let hideOnFocusLoss = "hideOnFocusLoss"
        static let hotKeyCode = "hotKeyCode"
        static let hotKeyModifiers = "hotKeyModifiers"
        static let thumbnailSize = "thumbnailSize"
        static let lastFrame = "lastFrame"
    }

    static let defaultFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Desktop/screenshot", isDirectory: true)
    static let thumbnailSizeRange: ClosedRange<Double> = 80...240

    private init() {
        defaults.register(defaults: [
            Key.hideOnFocusLoss: true,
            Key.hotKeyCode: HotKey.standard.keyCode,
            Key.hotKeyModifiers: HotKey.standard.modifiers,
            Key.thumbnailSize: 128.0,
        ])
    }

    /// The folder shown in the grid. `SHOTPAD_FOLDER` overrides it for a dev build.
    var folder: URL {
        get {
            if let override = ProcessInfo.processInfo.environment["SHOTPAD_FOLDER"] {
                return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
            }
            return defaults.string(forKey: Key.folder).map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Self.defaultFolder
        }
        set { defaults.set(newValue.path, forKey: Key.folder); changed() }
    }

    var hideOnFocusLoss: Bool {
        get { defaults.bool(forKey: Key.hideOnFocusLoss) }
        set { defaults.set(newValue, forKey: Key.hideOnFocusLoss); changed() }
    }

    var hotKey: HotKey {
        get { HotKey(keyCode: defaults.integer(forKey: Key.hotKeyCode), modifiers: defaults.integer(forKey: Key.hotKeyModifiers)) }
        set {
            defaults.set(newValue.keyCode, forKey: Key.hotKeyCode)
            defaults.set(newValue.modifiers, forKey: Key.hotKeyModifiers)
            changed()
        }
    }

    /// Width of a thumbnail in points.
    var thumbnailSize: Double {
        get { min(max(defaults.double(forKey: Key.thumbnailSize), Self.thumbnailSizeRange.lowerBound), Self.thumbnailSizeRange.upperBound) }
        set { defaults.set(min(max(newValue, Self.thumbnailSizeRange.lowerBound), Self.thumbnailSizeRange.upperBound), forKey: Key.thumbnailSize); changed() }
    }

    /// Panel frame from the last move/resize: its size always comes back, its position if still on a screen.
    var lastFrame: NSRect? {
        get { defaults.string(forKey: Key.lastFrame).map(NSRectFromString) }
        set { defaults.set(newValue.map(NSStringFromRect), forKey: Key.lastFrame) }
    }

    func resetHotKey() {
        defaults.removeObject(forKey: Key.hotKeyCode)
        defaults.removeObject(forKey: Key.hotKeyModifiers)
        changed()
    }

    private func changed() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

enum LoginItem {
    /// Login items need a real .app bundle; a bare `swift build` binary has no bundle id.
    static var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns an error message to show the user, or nil on success.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> String? {
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            if service.status != .requiresApproval { return error.localizedDescription }
        }
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
        return nil
    }
}

/// Where macOS saves ⌘⇧3/4/5 screenshots and screen recordings.
///
/// macOS 26 and later read `location-screenshot` and `location-screenrecording`; earlier versions
/// read `location`. Shotpad writes all three, and reads the one this macOS uses.
enum ScreenCaptureLocation {
    static let domain = "com.apple.screencapture" as CFString
    static let legacyKey = "location"
    static let screenshotKey = "location-screenshot"
    static let recordingKey = "location-screenrecording"

    /// The key this macOS reads for screenshots.
    static var activeKey: String {
        if #available(macOS 26, *) { return screenshotKey }
        return legacyKey
    }

    /// Nil when it was never changed (macOS then saves to the Desktop).
    static var current: URL? {
        CFPreferencesAppSynchronize(domain)
        guard let path = CFPreferencesCopyAppValue(activeKey as CFString, domain) as? String, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    static func isSet(to folder: URL) -> Bool {
        current?.standardizedFileURL.path == folder.standardizedFileURL.path
    }

    /// `defaults write com.apple.screencapture location-screenshot <folder>` (plus the recording and
    /// pre-macOS 26 keys), then restarts the processes that may have the old place cached, so the
    /// next screenshot goes there. Returns an error message, or nil on success.
    static func set(to folder: URL) -> String? {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for key in [screenshotKey, recordingKey, legacyKey] {
                try run("/usr/bin/defaults", ["write", "com.apple.screencapture", key, "-string", folder.path])
            }
            try? run("/usr/bin/killall", ["screencaptureui"])
            try? run("/usr/bin/killall", ["SystemUIServer"])
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw NSError(domain: "Shotpad", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: "\(tool) \(arguments.joined(separator: " ")) failed (\(process.terminationStatus))",
            ])
        }
    }
}

func showAlert(_ title: String, _ message: String) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    NSApp.activate(ignoringOtherApps: true)
    alert.window.level = .modalPanel
    alert.runModal()
}
