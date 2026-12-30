import AppKit
import WayfinderCore

final class SegmentButton: NSButton {
    var url: URL?
    var onDrop: (([URL], URL, Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        url == nil ? [] : (DragPasteboard.wantsCopy(sender) ? .copy : .move)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        url != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url else { return false }
        let urls = DragPasteboard.fileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        onDrop?(urls, url, DragPasteboard.wantsCopy(sender))
        return true
    }
}

final class BreadcrumbBar: NSView, NSTextFieldDelegate {
    var onSelect: ((URL) -> Void)?
    var onSubmit: ((String) -> Void)?
    var onCancel: (() -> Void)?
    var onDrop: (([URL], URL, Bool) -> Void)?
    var folderNames: ((URL) async -> [String])?

    private var resolver: PathResolver?
    private var currentURL: URL?
    private var segmentViews: [NSView] = []
    private let textField = NSTextField()
    private var editing = false

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 36)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        textField.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textField.placeholderString = "Folder path"
        textField.isBezeled = true
        textField.bezelStyle = .roundedBezel
        textField.delegate = self
        textField.isHidden = true
        textField.identifier = NSUserInterfaceItemIdentifier("path.field")
        textField.setAccessibilityIdentifier("path.field")
        textField.setAccessibilityLabel("Path")
        addSubview(textField)
        setAccessibilityIdentifier("breadcrumb.bar")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var isEditing: Bool { editing }

    /// Leave the text field and let the controller redraw the segments.
    /// `show` ignores a same-folder update while editing, so this clears that flag first.
    func cancelEditing() {
        guard editing else { return }
        editing = false
        textField.isHidden = true
        onCancel?()
    }

    func show(segments: [PathSegment], currentURL: URL, resolver: PathResolver) {
        let sameFolder = self.currentURL?.representsSameLocation(as: currentURL) ?? false
        self.currentURL = currentURL
        self.resolver = resolver
        if editing, sameFolder { return }
        editing = false
        textField.isHidden = true
        segmentViews.forEach { $0.removeFromSuperview() }
        segmentViews = []
        for (index, segment) in segments.enumerated() {
            if index > 0 {
                let chevron = NSImageView()
                chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
                chevron.contentTintColor = .tertiaryLabelColor
                chevron.imageScaling = .scaleProportionallyDown
                addSubview(chevron)
                segmentViews.append(chevron)
            }
            let button = SegmentButton()
            button.isBordered = false
            button.setButtonType(.momentaryChange)
            button.title = segment.title
            button.font = .systemFont(ofSize: 13, weight: index == segments.count - 1 ? .semibold : .regular)
            button.contentTintColor = index == segments.count - 1 ? .labelColor : .secondaryLabelColor
            button.url = segment.url
            button.onDrop = { [weak self] urls, url, copy in
                self?.onDrop?(urls, url, copy)
            }
            button.target = self
            button.action = #selector(segmentClicked(_:))
            button.setAccessibilityIdentifier("breadcrumb.\(segment.title)")
            button.setAccessibilityLabel(segment.title)
            button.sizeToFit()
            addSubview(button)
            segmentViews.append(button)
        }
        needsLayout = true
    }

    func beginEditing(path: String) {
        guard let currentURL, let resolver else { return }
        editing = true
        segmentViews.forEach { $0.isHidden = true }
        textField.isHidden = false
        textField.stringValue = path.isEmpty ? resolver.editablePath(for: currentURL) : path
        needsLayout = true
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(textField)
        textField.currentEditor()?.selectAll(nil)
    }

    func setEditingText(_ text: String) {
        guard editing else { return }
        textField.stringValue = text
    }

    func completeEditingTab() async {
        await completeTab()
    }

    override func layout() {
        super.layout()
        if editing {
            textField.frame = bounds.insetBy(dx: 8, dy: 6)
            return
        }
        textField.frame = .zero
        var widths: [CGFloat] = []
        var total: CGFloat = 8
        for view in segmentViews {
            view.isHidden = false
            let width: CGFloat
            if view is NSImageView {
                width = 10
            } else {
                width = max(view.fittingSize.width, 24)
            }
            widths.append(width)
            total += width + 4
        }
        var x = CGFloat(8)
        if total > bounds.width {
            x -= total - bounds.width
        }
        for (view, width) in zip(segmentViews, widths) {
            let height: CGFloat = view is NSImageView ? 10 : 22
            let y = (bounds.height - height) / 2
            view.frame = NSRect(x: x, y: y, width: width, height: height)
            x += width + 4
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        if editing { return textField }
        for case let button as NSButton in segmentViews where button.frame.contains(local) {
            return button
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        if !editing {
            beginEditing(path: "")
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSubmit?(textField.stringValue)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelEditing()
            return true
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)) {
            Task { await self.completeTab() }
            return true
        }
        return false
    }

    @objc private func segmentClicked(_ sender: SegmentButton) {
        guard let url = sender.url else { return }
        onSelect?(url)
    }

    private func completeTab() async {
        guard let resolver, let currentURL else { return }
        let query = resolver.completionQuery(textField.stringValue, relativeTo: currentURL)
        let names = await folderNames?(query.directory) ?? []
        let result = resolver.complete(
            partial: query.partial,
            preservedPrefix: query.preservedPrefix,
            candidateNames: names
        )
        textField.stringValue = result.text
        if let editor = textField.currentEditor() as? NSTextView {
            let end = (textField.stringValue as NSString).length
            editor.setSelectedRange(NSRange(location: end, length: 0))
        }
        guard result.matches.count > 1 else { return }
        let menu = NSMenu()
        for name in result.matches {
            let item = menu.addItem(withTitle: name, action: #selector(pickCompletion(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = query.preservedPrefix + name + "/"
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: textField.bounds.height), in: textField)
    }

    @objc private func pickCompletion(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        textField.stringValue = text
        window?.makeFirstResponder(textField)
    }
}
