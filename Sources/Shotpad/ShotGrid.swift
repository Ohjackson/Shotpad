import Cocoa
import Carbon.HIToolbox
import Quartz

/// The grid's keyboard and mouse handling. Keys are matched by key code, so they work with
/// any input source (Korean included).
final class ShotCollectionView: NSCollectionView {
    weak var grid: ShotGrid?

    override func keyDown(with event: NSEvent) {
        if grid?.handleKey(event) == true { return }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2, indexPathForItem(at: convert(event.locationInWindow, from: nil)) != nil {
            grid?.openSelection()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        // Right-clicking an item selects it first (unless it's already part of the selection), like Finder.
        if let indexPath = indexPathForItem(at: convert(event.locationInWindow, from: nil)),
           !selectionIndexPaths.contains(indexPath) {
            selectionIndexPaths = [indexPath]
            delegate?.collectionView?(self, didSelectItemsAt: [indexPath])
        }
        return grid?.contextMenu()
    }

    override func becomeFirstResponder() -> Bool {
        defer { grid?.refreshSelectionLook() }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        defer { grid?.refreshSelectionLook() }
        return super.resignFirstResponder()
    }

    // MARK: Quick Look (the panel looks for a controller along the responder chain)

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        grid?.beginPreview(panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        grid?.endPreview(panel)
    }
}

/// The screenshot grid: lists the folder, keeps it current, and handles Quick Look, dragging out,
/// copying, opening and trashing.
@MainActor
final class ShotGrid: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate,
    QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    let scrollView = NSScrollView()
    let collectionView = ShotCollectionView()
    private let layout = NSCollectionViewFlowLayout()

    private(set) var shots: [Shot] = []
    /// Files left out by "screenshots only".
    private(set) var hiddenCount = 0
    var screenshotsOnly = false {
        didSet { if screenshotsOnly != oldValue { reload() } }
    }
    private(set) var folder: URL?
    private var watcher: FolderWatcher?

    /// True from the start of a drag out of the grid until it ends: the panel must stay put meanwhile.
    private(set) var isDragging = false
    var onDragEnded: (() -> Void)?
    /// The list or the selection changed.
    var onChange: (() -> Void)?

    var thumbnailSize: CGFloat = 128 {
        didSet {
            guard thumbnailSize != oldValue else { return }
            updateItemSize()
            collectionView.reloadData()
        }
    }

    override init() {
        super.init()
        layout.minimumInteritemSpacing = 8
        layout.minimumLineSpacing = 12
        layout.sectionInset = NSEdgeInsets(top: 10, left: 12, bottom: 12, right: 12)
        updateItemSize()

        collectionView.grid = self
        collectionView.collectionViewLayout = layout
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [.clear]
        collectionView.register(ShotItem.self, forItemWithIdentifier: ShotItem.identifier)
        // Files go out to other apps as copies; the grid never takes drops.
        collectionView.setDraggingSourceOperationMask(.copy, forLocal: false)
        collectionView.setDraggingSourceOperationMask([], forLocal: true)

        scrollView.documentView = collectionView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
    }

    private func updateItemSize() {
        let width = thumbnailSize
        layout.itemSize = NSSize(width: width, height: width * 0.75 + ShotItem.labelHeight + 6)
    }

    // MARK: - Folder

    func setFolder(_ folder: URL) {
        guard folder.standardizedFileURL != self.folder?.standardizedFileURL else { return }
        self.folder = folder
        watcher = FolderWatcher(folder: folder) { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
        shots = []
        collectionView.reloadData()
        reload()
    }

    var folderExists: Bool {
        var isDirectory: ObjCBool = false
        guard let folder else { return false }
        return FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Lists the folder again, keeping the selection on the same files.
    func reload() {
        guard let folder else { return }
        let all = ShotLibrary.scan(folder)
        let newShots = ShotLibrary.filter(all, screenshotsOnly: screenshotsOnly)
        let hidden = all.count - newShots.count
        guard newShots != shots || hidden != hiddenCount else { return }
        hiddenCount = hidden
        let oldShots = shots
        let selected = selectedIndexes
        shots = newShots
        collectionView.reloadData()
        let keep = ShotLibrary.selectionAfterReload(old: oldShots, selected: Set(selected), new: newShots)
        select(keep, scroll: false)
        refreshPreview()
        onChange?()
    }

    // MARK: - Selection

    var selectedIndexes: [Int] {
        collectionView.selectionIndexPaths.map(\.item).sorted()
    }

    var selectedShots: [Shot] {
        selectedIndexes.compactMap { shots.indices.contains($0) ? shots[$0] : nil }
    }

    func select(_ indexes: Set<Int>, scroll: Bool) {
        let paths = Set(indexes.filter { shots.indices.contains($0) }.map { IndexPath(item: $0, section: 0) })
        collectionView.selectionIndexPaths = paths
        if scroll, let first = paths.min() {
            collectionView.scrollToItems(at: [first], scrollPosition: .nearestHorizontalEdge)
        }
        selectionChanged()
    }

    /// Selects the newest screenshot and scrolls to the top.
    func selectNewest() {
        guard !shots.isEmpty else { return }
        select([0], scroll: false)
        collectionView.scroll(.zero)
    }

    func refreshSelectionLook() {
        for item in collectionView.visibleItems() {
            (item as? ShotItem)?.updateSelection()
        }
    }

    private func selectionChanged() {
        refreshPreview()
        onChange?()
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        selectionChanged()
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        selectionChanged()
    }

    // MARK: - Data source

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        shots.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: ShotItem.identifier, for: indexPath)
        if let item = item as? ShotItem, shots.indices.contains(indexPath.item) {
            item.configure(shots[indexPath.item], thumbnailSize: thumbnailSize)
        }
        return item
    }

    // MARK: - Dragging out

    func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
        true
    }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        guard shots.indices.contains(indexPath.item) else { return nil }
        return shots[indexPath.item].url as NSURL
    }

    func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession,
                        willBeginAt screenPoint: NSPoint, forItemsAt indexPaths: Set<IndexPath>) {
        isDragging = true
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession,
                        endedAt screenPoint: NSPoint, dragOperation operation: NSDragOperation) {
        isDragging = false
        onDragEnded?()
    }

    // MARK: - Keys

    func handleKey(_ event: NSEvent) -> Bool {
        let key = Int(event.keyCode)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        switch (flags, key) {
        case ([], kVK_Space):
            togglePreview()
        case ([], kVK_Return), ([], kVK_ANSI_KeypadEnter), (.command, kVK_ANSI_O), (.command, kVK_DownArrow):
            openSelection()
        case ([], kVK_Delete), (.command, kVK_Delete), ([], kVK_ForwardDelete):
            trashSelection()
        case (.command, kVK_ANSI_C):
            copySelection()
        case (.command, kVK_ANSI_A):
            collectionView.selectAll(nil)
            selectionChanged()
        case ([.command, .shift], kVK_ANSI_C):
            copyPaths()
        case ([.command, .shift], kVK_ANSI_R), ([.command, .option], kVK_ANSI_R):
            revealSelection()
        default:
            return false
        }
        return true
    }

    // MARK: - Actions

    @objc func openSelection() {
        let urls = selectedShots.map(\.url)
        guard !urls.isEmpty else { return }
        urls.forEach { NSWorkspace.shared.open($0) }
    }

    @objc func revealSelection() {
        let urls = selectedShots.map(\.url)
        if urls.isEmpty, let folder {
            NSWorkspace.shared.open(folder)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    /// The files themselves, so they paste into Finder, chat apps and mail. A single picture also
    /// carries its image data for apps that only take pictures.
    @objc func copySelection() {
        let shots = selectedShots
        guard !shots.isEmpty else { return }
        let items = shots.map { shot -> NSPasteboardItem in
            let item = NSPasteboardItem()
            item.setString(shot.url.absoluteString, forType: .fileURL)
            item.setString(shot.url.path, forType: .string)
            if shots.count == 1, ["png", "jpg", "jpeg", "tif", "tiff", "heic", "gif"].contains(shot.url.pathExtension.lowercased()),
               let image = NSImage(contentsOf: shot.url), let tiff = image.tiffRepresentation {
                item.setData(tiff, forType: .tiff)
                if shot.url.pathExtension.lowercased() == "png", let data = try? Data(contentsOf: shot.url) {
                    item.setData(data, forType: .png)
                }
            }
            return item
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
    }

    /// Full paths as text, one per line (handy for a terminal or an AI prompt).
    @objc func copyPaths() {
        let paths = selectedShots.map(\.url.path)
        guard !paths.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(paths.joined(separator: "\n"), forType: .string)
    }

    @objc func trashSelection() {
        let urls = selectedShots.map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.recycle(urls) { [weak self] _, error in
            MainActor.assumeIsolated {
                if let error { NSSound.beep(); NSLog("Shotpad: couldn't move to Trash: \(error.localizedDescription)") }
                self?.reload()
            }
        }
    }

    @objc func previewAction() {
        togglePreview()
    }

    func contextMenu() -> NSMenu? {
        let count = selectedShots.count
        guard count > 0 else { return nil }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        add(String(localized: "Open"), #selector(openSelection))
        add(String(localized: "Quick Look"), #selector(previewAction))
        menu.addItem(.separator())
        add(count == 1 ? String(localized: "Copy") : String(localized: "Copy \(count) Items"), #selector(copySelection))
        add(String(localized: "Copy Path"), #selector(copyPaths))
        add(String(localized: "Show in Finder"), #selector(revealSelection))
        menu.addItem(.separator())
        add(String(localized: "Move to Trash"), #selector(trashSelection))
        return menu
    }

    // MARK: - Quick Look

    private var previewPanel: QLPreviewPanel?

    var isPreviewVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    func togglePreview() {
        if isPreviewVisible {
            QLPreviewPanel.shared().orderOut(nil)
        } else if !selectedShots.isEmpty {
            QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
        }
    }

    func closePreview() {
        if isPreviewVisible { QLPreviewPanel.shared().orderOut(nil) }
    }

    func beginPreview(_ panel: QLPreviewPanel) {
        previewPanel = panel
        panel.dataSource = self
        panel.delegate = self
        // Above the floating grid panel.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
    }

    func endPreview(_ panel: QLPreviewPanel) {
        panel.dataSource = nil
        panel.delegate = nil
        previewPanel = nil
    }

    private func refreshPreview() {
        guard let previewPanel, previewPanel.isVisible else { return }
        if selectedShots.isEmpty {
            previewPanel.orderOut(nil)
        } else {
            previewPanel.reloadData()
        }
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { selectedShots.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        MainActor.assumeIsolated {
            let shots = selectedShots
            return shots.indices.contains(index) ? shots[index].url as NSURL : nil
        }
    }

    /// Arrow keys in the preview move through the grid, like Finder; Space closes it.
    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        MainActor.assumeIsolated {
            guard event.type == .keyDown else { return false }
            let key = Int(event.keyCode)
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function])
            if key == kVK_Space && flags.isEmpty {
                panel.orderOut(nil)
                return true
            }
            // With several files selected, ←/→ page through them inside the preview.
            if selectedShots.count > 1 { return false }
            if [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow].contains(key) {
                collectionView.keyDown(with: event)
                return true
            }
            return false
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: QLPreviewItem!) -> NSRect {
        MainActor.assumeIsolated {
            guard let url = item as? URL ?? (item as? NSURL) as URL?,
                  let index = shots.firstIndex(where: { $0.url == url }),
                  let cell = collectionView.item(at: IndexPath(item: index, section: 0)) as? ShotItem,
                  let window = collectionView.window,
                  let rect = cell.imageRectInWindow else { return .zero }
            let visible = collectionView.convert(collectionView.visibleRect, to: nil)
            guard visible.intersects(rect) else { return .zero }
            return window.convertToScreen(rect)
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, transitionImageFor item: QLPreviewItem!,
                                  contentRect: UnsafeMutablePointer<NSRect>!) -> Any! {
        MainActor.assumeIsolated {
            guard let url = item as? URL ?? (item as? NSURL) as URL?,
                  let shot = shots.first(where: { $0.url == url }) else { return nil }
            return Thumbnails.shared.cached(shot, size: thumbnailSize)
        }
    }
}
