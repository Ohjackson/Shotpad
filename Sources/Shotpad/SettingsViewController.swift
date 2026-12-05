import Cocoa
import Carbon.HIToolbox

/// A button that shows the global shortcut; click it and press a new one.
@MainActor
final class HotKeyRecorder: NSButton {
    static private(set) var isRecording = false
    var onChange: ((HotKey) -> Void)?
    private var monitor: Any?

    var hotKey: HotKey = .standard {
        didSet { updateTitle() }
    }

    init() {
        super.init(frame: .zero)
        bezelStyle = .rounded
        controlSize = .small
        font = .systemFont(ofSize: 12)
        target = self
        action = #selector(clicked)
        widthAnchor.constraint(equalToConstant: 130).isActive = true
        updateTitle()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func updateTitle() {
        title = Self.isRecording && monitor != nil ? String(localized: "Press keys…") : hotKey.displayString
    }

    @objc private func clicked() {
        monitor == nil ? start() : stop()
    }

    private func start() {
        Self.isRecording = true
        HotKeyCenter.shared.unregister() // so pressing the current shortcut is recorded, not run
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if Int(event.keyCode) == kVK_Escape { self.stop(); return nil }
            if let hotKey = HotKey(event: event) {
                self.hotKey = hotKey
                self.stop()
                self.onChange?(hotKey)
            } else {
                NSSound.beep()
            }
            return nil
        }
        updateTitle()
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        Self.isRecording = false
        updateTitle()
        // Put a shortcut back even if nothing new was recorded.
        if HotKeyCenter.shared.current == nil { HotKeyCenter.shared.register(Settings.shared.hotKey) }
    }
}

final class SettingsViewController: NSViewController {
    private let settings = Settings.shared

    private let folderLabel = NSTextField(labelWithString: "")
    private let screenshotStatus = NSTextField(wrappingLabelWithString: "")
    private lazy var useForScreenshotsButton = smallButton(String(localized: "Save macOS Screenshots Here"), #selector(useForScreenshots))
    private let hotKeyRecorder = HotKeyRecorder()
    private let sizeSlider = NSSlider(value: 128, minValue: Settings.thumbnailSizeRange.lowerBound,
                                      maxValue: Settings.thumbnailSizeRange.upperBound, target: nil, action: nil)
    private let hideCheckbox = NSButton(checkboxWithTitle: String(localized: "Hide when clicking elsewhere"), target: nil, action: nil)
    private let loginCheckbox = NSButton(checkboxWithTitle: String(localized: "Open at Login"), target: nil, action: nil)

    override func loadView() {
        wireControls()

        var rows: [[NSView]] = []
        var headerRows: [Int] = []
        func header(_ title: String) {
            headerRows.append(rows.count)
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            rows.append([label, NSGridCell.emptyContentView])
        }
        func row(_ title: String, _ control: NSView) { rows.append([fieldLabel(title), control]) }
        func row(_ control: NSView) { rows.append([NSGridCell.emptyContentView, control]) }

        header(String(localized: "Folder"))
        row(String(localized: "Watch"), hStack([folderLabel, smallButton(String(localized: "Choose…"), #selector(chooseFolder))], spacing: 8))
        row(useForScreenshotsButton)
        row(screenshotStatus)
        header(String(localized: "Shortcut"))
        row(String(localized: "Show/hide"), hStack([hotKeyRecorder, smallButton(String(localized: "Default"), #selector(resetHotKey))], spacing: 6))
        header(String(localized: "Grid"))
        row(String(localized: "Thumbnail size"), sizeSlider)
        header(String(localized: "Behavior"))
        row(hideCheckbox)
        row(loginCheckbox)

        let grid = NSGridView(views: rows)
        grid.rowSpacing = 9
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        for index in 0..<grid.numberOfRows {
            grid.row(at: index).yPlacement = .center
        }
        for index in headerRows {
            let headerRow = grid.row(at: index)
            headerRow.mergeCells(in: NSRange(location: 0, length: 2))
            headerRow.cell(at: 0).xPlacement = .leading
            if index > 0 { headerRow.topPadding = 8 }
        }

        let shortcuts = NSTextField(wrappingLabelWithString: String(localized: """
            Space Quick Look · ↩ or double-click open · ⌘C copy files · ⇧⌘C copy paths
            ⌘⌫ move to Trash · ⌘A select all · ⇧⌘R show in Finder · drag out to share · Esc hide
            """))
        shortcuts.font = .systemFont(ofSize: 11)
        shortcuts.textColor = .tertiaryLabelColor
        shortcuts.preferredMaxLayoutWidth = 380

        let divider = NSBox()
        divider.boxType = .separator

        let stack = NSStackView(views: [grid, divider, shortcuts])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        divider.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true

        stack.layoutSubtreeIfNeeded()
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        view = stack
        preferredContentSize = stack.fittingSize
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        reloadControls()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        hotKeyRecorder.stop()
    }

    private func wireControls() {
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 200).isActive = true
        screenshotStatus.font = .systemFont(ofSize: 11)
        screenshotStatus.textColor = .secondaryLabelColor
        screenshotStatus.preferredMaxLayoutWidth = 260
        hotKeyRecorder.onChange = { hotKey in Settings.shared.hotKey = hotKey }
        sizeSlider.target = self
        sizeSlider.action = #selector(sizeChanged)
        sizeSlider.isContinuous = true
        sizeSlider.widthAnchor.constraint(equalToConstant: 160).isActive = true
        hideCheckbox.target = self
        hideCheckbox.action = #selector(hideChanged)
        loginCheckbox.target = self
        loginCheckbox.action = #selector(loginChanged)
    }

    private func reloadControls() {
        let folder = settings.folder
        folderLabel.stringValue = folder.abbreviatedPath
        folderLabel.toolTip = folder.path
        if ScreenCaptureLocation.isSet(to: folder) {
            screenshotStatus.stringValue = String(localized: "✓ macOS already saves screenshots to this folder.")
            useForScreenshotsButton.isEnabled = false
        } else {
            let current = ScreenCaptureLocation.current?.abbreviatedPath ?? String(localized: "the Desktop")
            screenshotStatus.stringValue = String(localized: "macOS now saves screenshots to \(current).")
            useForScreenshotsButton.isEnabled = true
        }
        hotKeyRecorder.hotKey = settings.hotKey
        sizeSlider.doubleValue = settings.thumbnailSize
        hideCheckbox.state = settings.hideOnFocusLoss ? .on : .off
        loginCheckbox.isEnabled = LoginItem.isAvailable
        loginCheckbox.state = LoginItem.isEnabled ? .on : .off
        loginCheckbox.toolTip = LoginItem.isAvailable ? nil : String(localized: "Available only when installed as an .app")
        if let stack = view as? NSStackView {
            stack.layoutSubtreeIfNeeded()
            preferredContentSize = stack.fittingSize
        }
    }

    @objc private func chooseFolder() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseDirectories = true
        openPanel.canChooseFiles = false
        openPanel.canCreateDirectories = true
        openPanel.allowsMultipleSelection = false
        openPanel.directoryURL = settings.folder
        openPanel.prompt = String(localized: "Choose")
        openPanel.message = String(localized: "Choose the folder Shotpad shows.")
        openPanel.level = .modalPanel // above the floating grid panel
        NSApp.activate(ignoringOtherApps: true)
        if openPanel.runModal() == .OK, let url = openPanel.url {
            settings.folder = url
        }
        reloadControls()
    }

    @objc private func useForScreenshots() {
        let folder = settings.folder
        let alert = NSAlert()
        alert.messageText = String(localized: "Save screenshots to \(folder.abbreviatedPath)?")
        alert.informativeText = String(localized: "Shotpad sets the screenshot location with `defaults write com.apple.screencapture` and restarts the menu bar (SystemUIServer). ⌘⇧3, ⌘⇧4 and ⌘⇧5 then save here.")
        alert.addButton(withTitle: String(localized: "Change"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.level = .modalPanel
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if let message = ScreenCaptureLocation.set(to: folder) {
            showAlert(String(localized: "Couldn't change the screenshot location"), message)
        }
        reloadControls()
    }

    @objc private func resetHotKey() {
        hotKeyRecorder.stop()
        settings.resetHotKey()
        reloadControls()
    }

    @objc private func sizeChanged() {
        settings.thumbnailSize = sizeSlider.doubleValue.rounded()
    }

    @objc private func hideChanged() {
        settings.hideOnFocusLoss = hideCheckbox.state == .on
    }

    @objc private func loginChanged() {
        if let message = LoginItem.setEnabled(loginCheckbox.state == .on) {
            showAlert(String(localized: "Couldn't change the login item"), message)
        }
        reloadControls()
    }

    private func fieldLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12)
        return label
    }

    private func smallButton(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.controlSize = .small
        button.font = .systemFont(ofSize: 11)
        return button
    }

    private func hStack(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = spacing
        return stack
    }
}
