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

    private let folderModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let folderLabel = NSTextField(labelWithString: "")
    private lazy var chooseButton = smallButton(String(localized: "Choose…"), #selector(chooseFolder))
    private let screenshotStatus = NSTextField(wrappingLabelWithString: "")
    private lazy var locationButton = smallButton("", #selector(fixLocation))
    /// The grid row holding `locationButton`: hidden whole, so no gap is left.
    private var locationRow: NSGridRow?
    private let screenshotsOnlyCheckbox = NSButton(checkboxWithTitle: String(localized: "Show screenshots only (taken with ⌘⇧3/4/5)"), target: nil, action: nil)
    private let hotKeyRecorder = HotKeyRecorder()
    private let sizeSlider = NSSlider(value: 128, minValue: Settings.thumbnailSizeRange.lowerBound,
                                      maxValue: Settings.thumbnailSizeRange.upperBound, target: nil, action: nil)
    private let hideCheckbox = NSButton(checkboxWithTitle: String(localized: "Hide when clicking elsewhere"), target: nil, action: nil)
    private let loginCheckbox = NSButton(checkboxWithTitle: String(localized: "Open at Login"), target: nil, action: nil)
    private let menuBarIconCheckbox = NSButton(checkboxWithTitle: String(localized: "Show icon in the menu bar"), target: nil, action: nil)
    private let menuBarIconNote = NSTextField(wrappingLabelWithString: "")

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
        row(String(localized: "Show"), folderModePopup)
        row(hStack([folderLabel, chooseButton], spacing: 8))
        row(screenshotStatus)
        let locationRowIndex = rows.count
        row(locationButton)
        row(screenshotsOnlyCheckbox)
        header(String(localized: "Shortcut"))
        row(String(localized: "Show/hide"), hStack([hotKeyRecorder, smallButton(String(localized: "Default"), #selector(resetHotKey))], spacing: 6))
        header(String(localized: "Grid"))
        row(String(localized: "Thumbnail size"), sizeSlider)
        header(String(localized: "Behavior"))
        row(hideCheckbox)
        row(loginCheckbox)
        row(menuBarIconCheckbox)
        row(menuBarIconNote)

        let grid = NSGridView(views: rows)
        grid.rowSpacing = 9
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        for index in 0..<grid.numberOfRows {
            grid.row(at: index).yPlacement = .center
        }
        locationRow = grid.row(at: locationRowIndex)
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
        shortcuts.preferredMaxLayoutWidth = 400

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
        folderModePopup.addItems(withTitles: [String(localized: "Where macOS saves screenshots"), String(localized: "A folder I choose")])
        folderModePopup.target = self
        folderModePopup.action = #selector(folderModeChanged)
        screenshotsOnlyCheckbox.target = self
        screenshotsOnlyCheckbox.action = #selector(screenshotsOnlyChanged)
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
        menuBarIconCheckbox.target = self
        menuBarIconCheckbox.action = #selector(menuBarIconChanged)
        menuBarIconNote.font = .systemFont(ofSize: 11)
        menuBarIconNote.textColor = .secondaryLabelColor
        menuBarIconNote.preferredMaxLayoutWidth = 260
    }

    private func reloadControls() {
        let folder = settings.folder
        let follows = settings.followsScreenshotLocation
        let saving = ScreenCaptureLocation.current ?? Settings.desktop
        folderModePopup.selectItem(at: follows ? 0 : 1)
        folderLabel.stringValue = folder.abbreviatedPath
        folderLabel.toolTip = folder.path
        chooseButton.isHidden = follows
        let hint = LocationHint.current(folder: folder, follows: follows, screenshotLocation: ScreenCaptureLocation.current)
        switch hint {
        case .savingToDesktop:
            screenshotStatus.stringValue = String(localized: "macOS saves screenshots to the Desktop, mixed in with everything else. Give them a folder of their own:")
            locationButton.title = String(localized: "Save Screenshots to \(Settings.suggestedFolder.abbreviatedPath)")
        case .savingElsewhere:
            screenshotStatus.stringValue = String(localized: "macOS saves screenshots to \(saving.abbreviatedPath), so new ones won't show up here.")
            locationButton.title = String(localized: "Save macOS Screenshots Here")
        case nil:
            screenshotStatus.stringValue = follows
                ? String(localized: "Shows the folder macOS saves screenshots to, and follows it if that changes.")
                : String(localized: "✓ macOS saves screenshots to this folder.")
        }
        locationRow?.isHidden = hint == nil
        screenshotsOnlyCheckbox.state = settings.screenshotsOnly ? .on : .off
        hotKeyRecorder.hotKey = settings.hotKey
        sizeSlider.doubleValue = settings.thumbnailSize
        hideCheckbox.state = settings.hideOnFocusLoss ? .on : .off
        menuBarIconCheckbox.state = settings.showMenuBarIcon ? .on : .off
        menuBarIconNote.stringValue = String(localized: "Hidden, open Shotpad with \(settings.hotKey.displayString) or by opening the app again.")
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
            settings.customFolder = url
        }
        reloadControls()
    }

    @objc private func folderModeChanged() {
        if folderModePopup.indexOfSelectedItem == 0 {
            settings.customFolder = nil
            reloadControls()
        } else {
            chooseFolder()
        }
    }

    @objc private func screenshotsOnlyChanged() {
        settings.screenshotsOnly = screenshotsOnlyCheckbox.state == .on
    }

    /// Points macOS screenshots at the shown folder, or at a folder of their own if they land on the Desktop.
    @objc private func fixLocation() {
        let folder = settings.folder
        let target = settings.followsScreenshotLocation && Settings.isDesktop(folder) ? Settings.suggestedFolder : folder
        askToSaveScreenshots(to: target)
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

    @objc private func menuBarIconChanged() {
        settings.showMenuBarIcon = menuBarIconCheckbox.state == .on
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
