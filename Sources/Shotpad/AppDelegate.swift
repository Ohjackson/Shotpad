import Cocoa
import Carbon.HIToolbox
import Quartz

/// `SHOTPAD_DATA_DIR` points a dev build at a separate folder, so it can run next to the
/// installed app (the single-instance lock lives in this folder).
let appSupportDir: URL = {
    let fm = FileManager.default
    let dir = ProcessInfo.processInfo.environment["SHOTPAD_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shotpad", isDirectory: true)
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}()

/// Held for the process lifetime (released by the OS even on kill -9) so two copies never run at once.
func acquireSingleInstanceLock() -> Bool {
    let fd = open(appSupportDir.appendingPathComponent(".lock").path, O_RDWR | O_CREAT, 0o644)
    guard fd >= 0 else { return true }
    return flock(fd, LOCK_EX | LOCK_NB) == 0
}

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The panel's root view. Dragging the header (anything above `headerBottom`) moves the panel;
/// the grid below keeps its own mouse handling, so dragging there draws a selection rectangle.
final class PanelContentView: NSView {
    weak var headerBottom: NSView?

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let headerBottom, point.y >= headerBottom.frame.minY {
            window?.performDrag(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }
}

/// A borderless symbol button for the header.
final class IconButton: NSButton {
    var onClick: (() -> Void)?

    init(symbolName: String, label: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: label)?.withSymbolConfiguration(config)
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        contentTintColor = .secondaryLabelColor
        toolTip = label
        target = self
        action = #selector(clicked)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 24).isActive = true
        heightAnchor.constraint(equalToConstant: 24).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func clicked() { onClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSPopoverDelegate {
    static let cornerRadius: CGFloat = 14

    var panel: OverlayPanel!
    var statusItem: NSStatusItem!
    let grid = ShotGrid()
    let hintBar = HintBar()
    var gridBelowHint: NSLayoutConstraint!
    var gridBelowSeparator: NSLayoutConstraint!
    var titleLabel: NSTextField!
    var folderButton: NSButton!
    var statusLabel: NSTextField!
    var emptyLabel: NSTextField!
    var gearButton: IconButton!
    var localMonitor: Any?
    var toggleMenuItem: NSMenuItem!
    /// The newest file when the panel was last hidden: a newer one gets selected on the next show.
    var newestAtHide: URL?

    lazy var settingsPopover: NSPopover = {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = SettingsViewController()
        popover.delegate = self
        return popover
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // no Dock icon, menu-bar only
        setupStatusItem()
        setupPanel()
        HotKeyCenter.shared.onPress = { [weak self] in self?.toggleOverlay() }
        applySettings()
        NotificationCenter.default.addObserver(forName: Settings.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applySettings() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hideIfClickedAway() }
        }
        if ProcessInfo.processInfo.environment["SHOTPAD_SHOW_ON_LAUNCH"] != nil {
            showOverlay()
        }
    }

    // MARK: - Settings

    func applySettings() {
        let settings = Settings.shared
        applyFolder()
        grid.thumbnailSize = CGFloat(settings.thumbnailSize)
        if HotKeyCenter.shared.current != settings.hotKey, !HotKeyRecorder.isRecording {
            if !HotKeyCenter.shared.register(settings.hotKey) {
                showAlert(String(localized: "Couldn't use \(settings.hotKey.displayString)"),
                          String(localized: "Another app already uses this shortcut. Pick another one in Settings."))
            }
        }
        toggleMenuItem?.title = String(localized: "Show/Hide Screenshots (\(settings.hotKey.displayString))")
        statusItem?.isVisible = settings.showMenuBarIcon
        updateHeader()
    }

    /// The followed folder can move whenever macOS's screenshot location changes, so this runs on every show too.
    func applyFolder() {
        let settings = Settings.shared
        grid.setFolder(settings.folder)
        grid.screenshotsOnly = settings.screenshotsOnly
        updateHint()
    }

    // MARK: - Location hint

    var currentHint: LocationHint? {
        let settings = Settings.shared
        guard ProcessInfo.processInfo.environment["SHOTPAD_FOLDER"] == nil else { return nil }
        let hint = LocationHint.current(folder: settings.folder, follows: settings.followsScreenshotLocation,
                                        screenshotLocation: ScreenCaptureLocation.current)
        return hint?.id == settings.dismissedHint ? nil : hint
    }

    func updateHint() {
        guard gridBelowHint != nil else { return }
        switch currentHint {
        case .savingToDesktop:
            hintBar.show(String(localized: "Your screenshots are saved to the Desktop. Give them a folder of their own?"),
                         action: String(localized: "Use \(Settings.suggestedFolder.abbreviatedPath)"))
        case .savingElsewhere(let url):
            hintBar.show(String(localized: "macOS saves screenshots to \(url.abbreviatedPath), so new ones won't show up here."),
                         action: String(localized: "Save Screenshots Here"))
        case nil:
            hintBar.isHidden = true
        }
        gridBelowSeparator.isActive = hintBar.isHidden
        gridBelowHint.isActive = !hintBar.isHidden
    }

    func hintAction() {
        switch currentHint {
        case .savingToDesktop: askToSaveScreenshots(to: Settings.suggestedFolder)
        case .savingElsewhere: askToSaveScreenshots(to: Settings.shared.folder)
        case nil: break
        }
        if panel.isVisible { panel.makeKey() }
        applyFolder()
    }

    // MARK: - Menu bar item

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.image
        let menu = NSMenu()
        toggleMenuItem = NSMenuItem(title: "", action: #selector(toggleOverlay), keyEquivalent: "")
        menu.addItem(toggleMenuItem)
        menu.addItem(NSMenuItem(title: String(localized: "Open Folder in Finder"), action: #selector(openFolder), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: String(localized: "Settings… (⌘,)"), action: #selector(openSettings), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Open at Login"), action: #selector(toggleLaunchAtLogin), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: String(localized: "Hide Menu Bar Icon…"), action: #selector(hideMenuBarIcon), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Quit"), action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard menuItem.action == #selector(toggleLaunchAtLogin) else { return true }
        menuItem.state = LoginItem.isEnabled ? .on : .off
        return LoginItem.isAvailable
    }

    @objc func toggleLaunchAtLogin() {
        if let message = LoginItem.setEnabled(!LoginItem.isEnabled) {
            showAlert(String(localized: "Couldn't change the login item"), message)
        }
    }

    @objc func openFolder() {
        let folder = Settings.shared.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    /// Explains how to get back first: the shortcut, or opening Shotpad again.
    @objc func hideMenuBarIcon() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Hide the menu bar icon?")
        alert.informativeText = String(localized: "Shotpad keeps running. Open it with \(Settings.shared.hotKey.displayString), and find Settings behind the gear in the panel. To bring the icon back, turn it on in Settings or open Shotpad again from Applications.")
        alert.addButton(withTitle: String(localized: "Hide"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        alert.window.level = .modalPanel
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Settings.shared.showMenuBarIcon = false
    }

    /// Opening Shotpad again (Finder, Spotlight, Launchpad) while it runs: bring the icon back and show the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !Settings.shared.showMenuBarIcon { Settings.shared.showMenuBarIcon = true }
        showOverlay()
        return false
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Panel

    func setupPanel() {
        let width: CGFloat = 720
        let height: CGFloat = 480
        panel = OverlayPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Only the header moves the panel (see PanelContentView); the grid's background is for selecting.
        panel.isMovableByWindowBackground = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.delegate = self
        panel.minSize = NSSize(width: 360, height: 260)

        let container = PanelContentView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        panel.contentView = container

        let background = NSVisualEffectView(frame: container.bounds)
        background.autoresizingMask = [.width, .height]
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.roundedMask(radius: Self.cornerRadius)
        container.addSubview(background)

        let icon = NSImageView(image: MenuBarIcon.image)
        icon.contentTintColor = .secondaryLabelColor
        titleLabel = NSTextField(labelWithString: String(localized: "Screenshots"))
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        folderButton = NSButton(title: "", target: self, action: #selector(openFolder))
        folderButton.isBordered = false
        folderButton.font = .systemFont(ofSize: 11)
        folderButton.contentTintColor = .secondaryLabelColor
        folderButton.lineBreakMode = .byTruncatingMiddle
        folderButton.toolTip = String(localized: "Open Folder in Finder")
        folderButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let finderButton = IconButton(symbolName: "folder", label: String(localized: "Open Folder in Finder"))
        finderButton.onClick = { [weak self] in self?.openFolder() }
        gearButton = IconButton(symbolName: "gearshape", label: String(localized: "Settings (⌘,)"))
        gearButton.onClick = { [weak self] in self?.toggleSettings() }

        let separator = NSBox()
        separator.boxType = .separator
        container.headerBottom = separator

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        emptyLabel = NSTextField(wrappingLabelWithString: "")
        emptyLabel.alignment = .center
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.isHidden = true

        let views: [NSView] = [icon, titleLabel, folderButton, finderButton, gearButton, separator, hintBar, grid.scrollView, statusLabel, emptyLabel]
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: gearButton.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            titleLabel.centerYAnchor.constraint(equalTo: gearButton.centerYAnchor),
            folderButton.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 8),
            folderButton.centerYAnchor.constraint(equalTo: gearButton.centerYAnchor),
            folderButton.trailingAnchor.constraint(lessThanOrEqualTo: finderButton.leadingAnchor, constant: -8),
            finderButton.trailingAnchor.constraint(equalTo: gearButton.leadingAnchor, constant: -2),
            finderButton.centerYAnchor.constraint(equalTo: gearButton.centerYAnchor),
            gearButton.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            gearButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            separator.topAnchor.constraint(equalTo: gearButton.bottomAnchor, constant: 8),
            separator.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hintBar.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 8),
            hintBar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            hintBar.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            grid.scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            grid.scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            grid.scrollView.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -6),
            statusLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -14),
            statusLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8),
            emptyLabel.centerXAnchor.constraint(equalTo: grid.scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: grid.scrollView.centerYAnchor),
            emptyLabel.widthAnchor.constraint(lessThanOrEqualTo: grid.scrollView.widthAnchor, constant: -40),
        ])

        gridBelowSeparator = grid.scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor)
        gridBelowHint = grid.scrollView.topAnchor.constraint(equalTo: hintBar.bottomAnchor, constant: 2)
        gridBelowSeparator.isActive = true
        hintBar.isHidden = true
        hintBar.onAction = { [weak self] in self?.hintAction() }
        hintBar.onClose = { [weak self] in
            Settings.shared.dismissedHint = self?.currentHint?.id
        }

        grid.onChange = { [weak self] in self?.updateHeader() }
        grid.onDragEnded = { [weak self] in
            // A drop that brought another app to the front counts as clicking elsewhere.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.hideIfClickedAway() }
        }
        installLocalShortcuts()
    }

    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    func updateHeader() {
        guard folderButton != nil else { return }
        let folder = Settings.shared.folder
        folderButton.title = folder.abbreviatedPath
        let count = grid.shots.count
        let selected = grid.selectedShots.count
        var status = count == 1 ? String(localized: "1 item") : String(localized: "\(count) items")
        if selected > 0 { status = String(localized: "\(selected) of \(count) selected") }
        if grid.hiddenCount > 0 { status += "  ·  " + String(localized: "\(grid.hiddenCount) other files hidden") }
        statusLabel.stringValue = status + "  ·  " + String(localized: "Space Quick Look · drag to share · ⌘C copy · ⌘⌫ Trash")
        if !grid.folderExists {
            emptyLabel.stringValue = String(localized: "The folder \(folder.abbreviatedPath) doesn't exist.\nChoose another one in Settings (⌘,).")
        } else {
            emptyLabel.stringValue = grid.hiddenCount > 0
                ? String(localized: "No screenshots here.\nOther pictures are hidden: turn off “Show screenshots only” in Settings (⌘,) to see them.")
                : String(localized: "No screenshots yet.\nPress ⌘⇧4 to take one: it shows up here.")
        }
        emptyLabel.isHidden = count > 0
    }

    // MARK: - Show / hide

    @objc func toggleOverlay() {
        // Visible but behind another app's window: bring it back instead of hiding it.
        if panel.isVisible && NSApp.isActive {
            hideOverlay()
        } else {
            showOverlay()
        }
    }

    func showOverlay() {
        let wasVisible = panel.isVisible
        if !wasVisible { positionPanelForShow() }
        applyFolder()
        grid.reload()
        if !wasVisible, grid.selectedShots.isEmpty || grid.shots.first?.url != newestAtHide {
            grid.selectNewest()
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(grid.collectionView)
        grid.refreshSelectionLook()
    }

    func hideOverlay() {
        guard panel.isVisible else { return }
        if settingsPopover.isShown { settingsPopover.close() }
        grid.closePreview()
        newestAtHide = grid.shots.first?.url
        panel.orderOut(nil)
    }

    /// Hides the panel when the user went to another app, unless a drag out of the grid, the
    /// Quick Look panel or Settings is in progress.
    func hideIfClickedAway() {
        guard Settings.shared.hideOnFocusLoss, panel.isVisible, !grid.isDragging,
              !settingsPopover.isShown, !HotKeyRecorder.isRecording else { return }
        if NSApp.isActive && (NSApp.keyWindow != nil || grid.isPreviewVisible) { return }
        hideOverlay()
    }

    func windowDidResignKey(_ notification: Notification) {
        grid.refreshSelectionLook()
        // Deferred: Quick Look or the settings popover taking key status must not count as "clicked away".
        DispatchQueue.main.async { [weak self] in self?.hideIfClickedAway() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        grid.refreshSelectionLook()
    }

    func windowDidResize(_ notification: Notification) { rememberFrame() }
    func windowDidMove(_ notification: Notification) { rememberFrame() }

    func rememberFrame() {
        guard panel.isVisible else { return }
        Settings.shared.lastFrame = panel.frame
    }

    /// The last size and place, if that's still on a screen; otherwise centered near the top of
    /// the screen with the mouse.
    func positionPanelForShow() {
        if let saved = Settings.shared.lastFrame {
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(saved) }) {
                panel.setFrame(saved, display: false)
                return
            }
            panel.setContentSize(saved.size)
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let frame = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.maxY - panel.frame.height - 100))
    }

    // MARK: - Settings popover

    @objc func toggleSettings() {
        if settingsPopover.isShown {
            settingsPopover.performClose(nil)
        } else {
            grid.closePreview()
            settingsPopover.show(relativeTo: gearButton.bounds, of: gearButton, preferredEdge: .minY)
        }
    }

    @objc func openSettings() {
        if !panel.isVisible { showOverlay() }
        if !settingsPopover.isShown { toggleSettings() }
    }

    func popoverDidClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isVisible else { return }
            if !NSApp.isActive && Settings.shared.hideOnFocusLoss {
                self.hideOverlay()
            } else {
                self.panel.makeKey()
                self.panel.makeFirstResponder(self.grid.collectionView)
            }
        }
    }

    // MARK: - Panel shortcuts

    func installLocalShortcuts() {
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            let key = Int(event.keyCode)
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
            if key == kVK_Escape && flags.isEmpty {
                self.hideOverlay()
                return nil
            }
            if flags == .command {
                switch key {
                case kVK_ANSI_Comma: self.toggleSettings(); return nil
                case kVK_ANSI_W: self.hideOverlay(); return nil
                case kVK_ANSI_Q: self.quit(); return nil
                default: break
                }
            }
            // Grid keys work even if focus wandered to a header button.
            if self.panel.firstResponder !== self.grid.collectionView, self.grid.handleKey(event) { return nil }
            return event
        }
    }
}
