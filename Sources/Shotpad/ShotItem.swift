import Cocoa

/// The cell's root view: tells the item when light/dark changes, since layer colors don't follow on their own.
final class ShotItemView: NSView {
    var onAppearanceChange: (() -> Void)?
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }
}

/// One cell: the thumbnail with the file name under it, Finder style.
final class ShotItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("ShotItem")
    static let labelHeight: CGFloat = 18

    private let backdrop = NSView()
    private let thumbnail = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let labelBackground = NSView()
    private(set) var shot: Shot?

    override func loadView() {
        let root = ShotItemView()
        root.onAppearanceChange = { [weak self] in self?.updateSelection() }
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = 8
        thumbnail.imageScaling = .scaleProportionallyUpOrDown
        thumbnail.wantsLayer = true
        thumbnail.layer?.shadowOpacity = 0.18
        thumbnail.layer?.shadowRadius = 2
        thumbnail.layer?.shadowOffset = CGSize(width: 0, height: -1)
        // An image view would start its own drag of the picture; the collection view drags the file.
        thumbnail.unregisterDraggedTypes()

        label.font = .systemFont(ofSize: 11)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 1
        labelBackground.wantsLayer = true
        labelBackground.layer?.cornerRadius = 4

        for view in [backdrop, thumbnail, labelBackground, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            backdrop.topAnchor.constraint(equalTo: root.topAnchor),
            backdrop.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            backdrop.bottomAnchor.constraint(equalTo: label.topAnchor, constant: -4),
            thumbnail.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: 6),
            thumbnail.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 6),
            thumbnail.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -6),
            thumbnail.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor, constant: -6),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 5),
            label.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -5),
            labelBackground.leadingAnchor.constraint(equalTo: label.leadingAnchor, constant: -5),
            labelBackground.trailingAnchor.constraint(equalTo: label.trailingAnchor, constant: 5),
            labelBackground.topAnchor.constraint(equalTo: label.topAnchor, constant: -1),
            labelBackground.bottomAnchor.constraint(equalTo: label.bottomAnchor, constant: 1),
            label.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            label.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor),
            label.topAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.labelHeight),
        ])
        view = root
        imageView = thumbnail
        textField = label
    }

    func configure(_ shot: Shot, thumbnailSize: CGFloat) {
        self.shot = shot
        label.stringValue = shot.name
        label.toolTip = shot.name
        if let image = Thumbnails.shared.cached(shot, size: thumbnailSize) {
            thumbnail.image = image
            return
        }
        thumbnail.image = nil
        Thumbnails.shared.load(shot, size: thumbnailSize) { [weak self] image in
            guard let self, self.shot == shot else { return } // the cell was reused meanwhile
            self.thumbnail.image = image
        }
    }

    /// Where the picture actually is inside the cell (scaled to fit), for Quick Look's zoom.
    var imageRectInWindow: NSRect? {
        guard let image = thumbnail.image, image.size.width > 0, image.size.height > 0 else { return nil }
        let bounds = thumbnail.bounds
        let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let rect = NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
        return thumbnail.convert(rect, to: nil)
    }

    override var isSelected: Bool {
        didSet { updateSelection() }
    }

    override var highlightState: NSCollectionViewItem.HighlightState {
        didSet { updateSelection() }
    }

    /// Called when the grid gains or loses focus: selection is blue only while it has focus.
    func updateSelection() {
        guard isViewLoaded else { return }
        let selected = isSelected || highlightState == .forSelection
        let focused = collectionView?.window?.isKeyWindow == true && collectionView?.window?.firstResponder === collectionView
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            backdrop.layer?.backgroundColor = selected ? NSColor.labelColor.withAlphaComponent(0.1).cgColor : NSColor.clear.cgColor
            let fill: NSColor = focused ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor
            labelBackground.layer?.backgroundColor = selected ? fill.cgColor : NSColor.clear.cgColor
        }
        label.textColor = selected && focused ? .alternateSelectedControlTextColor : .labelColor
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        updateSelection()
    }
}
