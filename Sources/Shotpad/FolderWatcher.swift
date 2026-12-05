import Foundation

/// Calls `onChange` (on the main queue, debounced) when a file is added to, removed from or
/// renamed in a folder. If the folder itself is deleted or moved, it keeps checking for it to come back.
final class FolderWatcher {
    private let folder: URL
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private var retryTimer: Timer?

    init(folder: URL, onChange: @escaping () -> Void) {
        self.folder = folder
        self.onChange = onChange
        start()
    }

    deinit {
        retryTimer?.invalidate()
        pending?.cancel()
        source?.cancel()
    }

    private func start() {
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
            scheduleRetry()
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .delete, .rename, .revoke], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, let source = self.source else { return }
            if !source.data.isDisjoint(with: [.delete, .rename, .revoke]) {
                // The folder itself went away (or moved): watch for a new one at the same path.
                self.stop()
                self.fire()
                self.scheduleRetry()
            } else {
                self.fire()
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    private func stop() {
        source?.cancel()
        source = nil
    }

    private func scheduleRetry() {
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.start()
            if self.source != nil { self.fire() }
        }
    }

    /// A screenshot is written as a hidden file and then renamed, which is several events in a row.
    private func fire() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
}
