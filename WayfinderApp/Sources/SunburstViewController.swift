import AppKit
import WayfinderCore

enum SunburstTransition: Equatable {
    case instant
    case progressive
    case jump
    case ascend
    case drill(URL)
    case rescan
}

/// Disk-space sunburst plus the hover strip, scan controls, and skipped-folder badge.
final class SunburstViewController: NSViewController {
    var onOpenFolder: ((URL) -> Void)?
    var onGoUp: (() -> Void)?
    var onReveal: ((URL, Bool) -> Void)?
    var onQuickLook: ((URL) -> Void)?
    var onCopyPath: ((URL) -> Void)?
    var onTrash: ((URL) -> Void)?
    var onCancel: (() -> Void)?
    var onRescan: (() -> Void)?
    var onGrant: (() -> Void)?
    var onLeaveLocation: (() -> Void)?

    private let canvas = SunburstView()
    private let grantView = GrantAccessView()
    private let locationStatus = LocationStatusView()
    private let failureLabel = NSTextField(wrappingLabelWithString: "")
    private let retryButton = NSButton(title: "Try Again", target: nil, action: nil)
    private let hudTitle = NSTextField(labelWithString: "")
    private let hudPath = NSTextField(labelWithString: "")
    private let badge = NSButton(title: "", target: nil, action: nil)
    private let progress = NSProgressIndicator()
    private let progressLabel = NSTextField(labelWithString: "")
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let rescanButton = NSButton(title: "Rescan", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private var popover: NSPopover?
    private var unreadablePaths: [URL] = []
    private var rootURL: URL?
    private var scanning = false
    var homeURL: URL? {
        didSet { canvas.homeURL = homeURL }
    }

    var canvasView: NSView { canvas }
    var hasChart: Bool { canvas.hasChart }

    override func loadView() {
        let root = SunburstContainerView()
        root.setAccessibilityIdentifier("sunburst.view")
        root.setAccessibilityLabel("Disk space")
        view = root
        canvas.translatesAutoresizingMaskIntoConstraints = false
        canvas.onOpenFolder = { [weak self] url in self?.onOpenFolder?(url) }
        canvas.onGoUp = { [weak self] in self?.onGoUp?() }
        canvas.onReveal = { [weak self] url, select in self?.onReveal?(url, select) }
        canvas.onQuickLook = { [weak self] url in self?.onQuickLook?(url) }
        canvas.onCopyPath = { [weak self] url in self?.copyPath(url) }
        canvas.onTrash = { [weak self] url in self?.onTrash?(url) }
        canvas.onHover = { [weak self] node in self?.showHover(node) }

        hudTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        hudTitle.lineBreakMode = .byTruncatingTail
        hudTitle.setAccessibilityIdentifier("sunburst.hud")
        hudPath.font = .systemFont(ofSize: 12)
        hudPath.textColor = .secondaryLabelColor
        hudPath.lineBreakMode = .byTruncatingMiddle
        hudPath.setAccessibilityIdentifier("sunburst.path")

        badge.bezelStyle = .recessed
        badge.controlSize = .small
        badge.font = .systemFont(ofSize: 11)
        badge.target = self
        badge.action = #selector(showSkippedFolders)
        badge.setAccessibilityIdentifier("sunburst.unreadable")
        badge.isHidden = true

        progress.style = .bar
        progress.isIndeterminate = true
        progress.controlSize = .small
        progress.setAccessibilityIdentifier("sunburst.progress")
        progressLabel.font = .systemFont(ofSize: 11)
        progressLabel.textColor = .secondaryLabelColor
        progressLabel.stringValue = "Scanning…"

        cancelButton.bezelStyle = .rounded
        cancelButton.controlSize = .small
        cancelButton.target = self
        cancelButton.action = #selector(cancelScan)
        cancelButton.setAccessibilityIdentifier("sunburst.cancel")
        rescanButton.bezelStyle = .rounded
        rescanButton.controlSize = .small
        rescanButton.target = self
        rescanButton.action = #selector(rescan)
        rescanButton.setAccessibilityIdentifier("sunburst.rescan")
        rescanButton.toolTip = "Rescan (⌘R)"

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        grantView.translatesAutoresizingMaskIntoConstraints = false
        grantView.isHidden = true
        grantView.onGrant = { [weak self] in self?.onGrant?() }
        locationStatus.translatesAutoresizingMaskIntoConstraints = false
        locationStatus.isHidden = true
        locationStatus.onRetry = { [weak self] in self?.onRescan?() }
        locationStatus.onLeave = { [weak self] in self?.onLeaveLocation?() }
        failureLabel.font = .systemFont(ofSize: 13)
        failureLabel.alignment = .center
        failureLabel.isHidden = true
        failureLabel.translatesAutoresizingMaskIntoConstraints = false
        retryButton.bezelStyle = .rounded
        retryButton.target = self
        retryButton.action = #selector(rescan)
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.isHidden = true

        let hud = NSView()
        hud.translatesAutoresizingMaskIntoConstraints = false
        let controls = NSView()
        controls.translatesAutoresizingMaskIntoConstraints = false
        for item in [hudTitle, hudPath, badge, progress, progressLabel, cancelButton, rescanButton, statusLabel] {
            item.translatesAutoresizingMaskIntoConstraints = false
        }
        view.addSubview(canvas)
        view.addSubview(hud)
        view.addSubview(controls)
        view.addSubview(grantView)
        view.addSubview(locationStatus)
        view.addSubview(failureLabel)
        view.addSubview(retryButton)
        hud.addSubview(hudTitle)
        hud.addSubview(hudPath)
        controls.addSubview(progress)
        controls.addSubview(progressLabel)
        controls.addSubview(cancelButton)
        controls.addSubview(rescanButton)
        controls.addSubview(badge)
        controls.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            canvas.topAnchor.constraint(equalTo: view.topAnchor),
            canvas.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: hud.topAnchor),

            hud.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hud.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hud.bottomAnchor.constraint(equalTo: controls.topAnchor),
            hud.heightAnchor.constraint(equalToConstant: 40),
            hudTitle.leadingAnchor.constraint(equalTo: hud.leadingAnchor, constant: 12),
            hudTitle.trailingAnchor.constraint(equalTo: hud.trailingAnchor, constant: -12),
            hudTitle.topAnchor.constraint(equalTo: hud.topAnchor, constant: 4),
            hudPath.leadingAnchor.constraint(equalTo: hudTitle.leadingAnchor),
            hudPath.trailingAnchor.constraint(equalTo: hudTitle.trailingAnchor),
            hudPath.topAnchor.constraint(equalTo: hudTitle.bottomAnchor, constant: 1),

            controls.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controls.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controls.heightAnchor.constraint(equalToConstant: 28),
            progress.leadingAnchor.constraint(equalTo: controls.leadingAnchor, constant: 12),
            progress.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            progress.widthAnchor.constraint(equalToConstant: 120),
            progressLabel.leadingAnchor.constraint(equalTo: progress.trailingAnchor, constant: 8),
            progressLabel.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            cancelButton.leadingAnchor.constraint(equalTo: progressLabel.trailingAnchor, constant: 8),
            cancelButton.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            rescanButton.leadingAnchor.constraint(equalTo: controls.leadingAnchor, constant: 12),
            rescanButton.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            badge.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            badge.trailingAnchor.constraint(equalTo: controls.trailingAnchor, constant: -12),
            statusLabel.leadingAnchor.constraint(equalTo: rescanButton.trailingAnchor, constant: 8),
            statusLabel.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -8),

            grantView.topAnchor.constraint(equalTo: view.topAnchor),
            grantView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grantView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grantView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            locationStatus.topAnchor.constraint(equalTo: view.topAnchor),
            locationStatus.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            locationStatus.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            locationStatus.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            failureLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            failureLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            failureLabel.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48),
            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            retryButton.topAnchor.constraint(equalTo: failureLabel.bottomAnchor, constant: 12)
        ])
        setScanning(false)
        root.accessibilityItems = { [weak self] in self?.accessibilityItems() ?? [] }
    }

    func focus() {
        view.window?.makeFirstResponder(canvas)
    }

    func isShowing(_ url: URL) -> Bool {
        guard let rootURL else { return false }
        return rootURL.representsSameLocation(as: url)
    }

    func showGrant(title: String, message: String, buttonTitle: String = "Grant Folder Access…") {
        grantView.configure(title: title, message: message, buttonTitle: buttonTitle)
        grantView.isHidden = false
        locationStatus.isHidden = true
        failureLabel.isHidden = true
        retryButton.isHidden = true
        canvas.isHidden = true
    }

    func showFailure(_ message: String) {
        failureLabel.stringValue = message
        failureLabel.isHidden = false
        retryButton.isHidden = false
        grantView.isHidden = true
        locationStatus.isHidden = true
        canvas.isHidden = true
        setScanning(false)
    }

    func showLocationIssue(_ kind: LocationStatusKind, locationName: String) {
        locationStatus.configure(kind: kind, locationName: locationName)
        locationStatus.isHidden = false
        grantView.isHidden = true
        failureLabel.isHidden = true
        retryButton.isHidden = true
        canvas.isHidden = true
        setScanning(false)
    }

    func show(snapshot: DiskUsageSnapshot, transition: SunburstTransition) {
        grantView.isHidden = true
        locationStatus.isHidden = true
        failureLabel.isHidden = true
        retryButton.isHidden = true
        canvas.isHidden = false
        rootURL = snapshot.root.url
        unreadablePaths = snapshot.unreadablePaths
        updateBadge()
        let effective = effectiveTransition(for: snapshot, requested: transition)
        canvas.show(snapshot: snapshot, transition: effective)
        if canvas.hoveredNode == nil {
            showHover(nil)
        }
        if let container = view as? SunburstContainerView {
            container.noteChildrenChanged()
        }
    }

    func setScanning(_ scanning: Bool) {
        self.scanning = scanning
        progress.isHidden = !scanning
        progressLabel.isHidden = !scanning
        cancelButton.isHidden = !scanning
        rescanButton.isHidden = scanning
        if scanning {
            progress.startAnimation(nil)
            progressLabel.stringValue = "Scanning…"
        } else {
            progress.stopAnimation(nil)
        }
    }

    func noteScanProgress(_ count: Int) {
        guard scanning else { return }
        progressLabel.stringValue = "Scanning… \(count.formatted())"
    }

    func showStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    func quickLookTarget() -> URL? {
        canvas.quickLookTarget()
    }

    func prepareQuickLook(_ url: URL) {
        canvas.prepareQuickLook(url)
    }

    private func effectiveTransition(for snapshot: DiskUsageSnapshot, requested: SunburstTransition) -> SunburstTransition {
        if requested == .rescan { return snapshot.isComplete ? .rescan : .progressive }
        if canvas.isShowing(snapshot.root.url) {
            return .progressive
        }
        if !snapshot.isComplete {
            return canvas.hasChart ? .jump : .instant
        }
        return requested
    }

    private func showHover(_ node: SunburstNode?) {
        let shown = node ?? canvas.rootNode
        guard let shown else {
            hudTitle.stringValue = ""
            hudPath.stringValue = ""
            return
        }
        let size = DiskUsageFormatting.size(shown.allocatedSize)
        let percent = DiskUsageFormatting.percent(shown.fractionOfRoot)
        let items = DiskUsageFormatting.items(shown.itemCount)
        hudTitle.stringValue = "\(displayName(for: shown)) — \(size) · \(percent) · \(items)"
        if shown.isOther, !shown.groupedNames.isEmpty {
            let preview = shown.groupedNames.prefix(6).joined(separator: ", ")
            let extra = shown.groupedNames.count > 6 ? "…" : ""
            hudPath.stringValue = "Grouped: \(preview)\(extra)"
        } else {
            hudPath.stringValue = displayPath(for: shown.url)
        }
    }

    private func updateBadge() {
        let count = unreadablePaths.count
        badge.isHidden = count == 0
        if count == 1 {
            badge.title = "1 folder skipped (no access)"
        } else {
            badge.title = "\(count) folders skipped (no access)"
        }
    }

    private func displayName(for node: SunburstNode) -> String {
        if let homeURL, node.url.representsSameLocation(as: homeURL) {
            return "Home"
        }
        return node.name
    }

    private func displayPath(for url: URL) -> String {
        #if DEBUG
        if ScreenshotDemo.isActive {
            return ScreenshotDemo.displayPath(for: url)
        }
        #endif
        return url.path
    }

    private func copyPath(_ url: URL) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(displayPath(for: url), forType: .string)
        showStatus("Copied path")
    }

    private func accessibilityItems() -> [NSView] {
        var items: [NSView] = [hudTitle, hudPath, canvas.centerTitleForAccessibility]
        items.append(contentsOf: canvas.segmentControls)
        if !badge.isHidden { items.append(badge) }
        return items
    }

    @objc private func cancelScan() { onCancel?() }
    @objc private func rescan() { onRescan?() }

    @objc private func showSkippedFolders() {
        let controller = UnreadableFoldersController(paths: unreadablePaths) { [weak self] in
            self?.popover?.performClose(nil)
            self?.onGrant?()
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 440, height: 240)
        popover.contentViewController = controller
        popover.show(relativeTo: badge.bounds, of: badge, preferredEdge: .maxY)
        self.popover = popover
    }
}

final class SunburstContainerView: NSView {
    var accessibilityItems: (() -> [NSView])?

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityChildren() -> [Any]? {
        accessibilityItems?() ?? []
    }

    func noteChildrenChanged() {
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }
}

private final class UnreadableFoldersController: NSViewController {
    private let paths: [URL]
    private let onGrant: () -> Void

    init(paths: [URL], onGrant: @escaping () -> Void) {
        self.paths = paths
        self.onGrant = onGrant
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 240))
        view = root
        let title = NSTextField(labelWithString: "Folders Wayfinder couldn't read")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        let text = NSTextView()
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.font = .systemFont(ofSize: 12)
        text.string = paths.map { url in
            #if DEBUG
            if ScreenshotDemo.isActive {
                return ScreenshotDemo.displayPath(for: url)
            }
            #endif
            return url.path
        }.joined(separator: "\n")
        text.textContainerInset = NSSize(width: 4, height: 4)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = text
        let button = NSButton(title: "Grant Access…", target: self, action: #selector(grant))
        button.bezelStyle = .rounded
        for item in [title, scroll, button] {
            item.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(item)
        }
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            title.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            title.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            button.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            button.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            button.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)
        ])
    }

    @objc private func grant() { onGrant() }
}

enum DiskUsageFormatting {
    private static let bytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    static func size(_ value: Int64) -> String {
        bytes.string(fromByteCount: value)
    }

    static func items(_ count: Int) -> String {
        count == 1 ? "1 item" : "\(count.formatted()) items"
    }

    static func percent(_ fraction: Double) -> String {
        guard fraction.isFinite, fraction > 0 else { return "0%" }
        if fraction >= 0.995 { return "100%" }
        if fraction < 0.001 { return "<0.1%" }
        return String(format: "%.1f%%", fraction * 100)
    }
}
