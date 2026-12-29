import AppKit
import WayfinderCore

struct SidebarPlace {
    var title: String
    var symbol: String
    var url: URL
    var accessibilityIdentifier: String
}

final class SidebarViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    var onSelect: ((URL) -> Void)?
    var onDrop: (([URL], URL, Bool) -> Void)?

    private let outline = NSOutlineView()
    private let homeButton = NSButton()
    private var homePlace: SidebarPlace?
    private var sections: [SidebarSection] = []
    private var suppressSelection = false
    private var homeSelected = false

    override func loadView() {
        let root = NSView()
        homeButton.bezelStyle = .recessed
        homeButton.isBordered = false
        homeButton.imagePosition = .imageLeading
        homeButton.imageHugsTitle = true
        homeButton.alignment = .left
        homeButton.font = .systemFont(ofSize: 13, weight: .semibold)
        homeButton.target = self
        homeButton.action = #selector(homeClicked)
        homeButton.setAccessibilityIdentifier("sidebar.Home")
        homeButton.setAccessibilityLabel("Home")
        homeButton.identifier = NSUserInterfaceItemIdentifier("sidebar.Home")
        homeButton.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        outline.setAccessibilityIdentifier("sidebar")
        outline.identifier = NSUserInterfaceItemIdentifier("sidebar")
        outline.dataSource = self
        outline.delegate = self
        outline.headerView = nil
        outline.selectionHighlightStyle = .sourceList
        outline.style = .sourceList
        outline.rowSizeStyle = .default
        outline.floatsGroupRows = false
        outline.registerForDraggedTypes([.fileURL])
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sidebar.column"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(homeButton)
        root.addSubview(scroll)
        NSLayoutConstraint.activate([
            homeButton.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            homeButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            homeButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            homeButton.heightAnchor.constraint(equalToConstant: 28),
            scroll.topAnchor.constraint(equalTo: homeButton.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        view = root
    }

    func setPlaces(_ places: [SidebarPlace], volumes: [(name: String, url: URL)]) {
        homePlace = places.first(where: { $0.accessibilityIdentifier == "sidebar.Home" })
        if let homePlace {
            homeButton.title = homePlace.title
            homeButton.image = NSImage(systemSymbolName: homePlace.symbol, accessibilityDescription: homePlace.title)
            homeButton.isHidden = false
        } else {
            homeButton.isHidden = true
        }
        let remaining = places.filter { $0.accessibilityIdentifier != "sidebar.Home" }
        let placeSection = SidebarSection(title: "Places")
        placeSection.rows = remaining.map {
            SidebarRow(title: $0.title, symbol: $0.symbol, url: $0.url, accessibilityIdentifier: $0.accessibilityIdentifier)
        }
        sections = [placeSection]
        if !volumes.isEmpty {
            let volumeSection = SidebarSection(title: "Volumes")
            volumeSection.rows = volumes.map {
                SidebarRow(title: $0.name, symbol: "externaldrive", url: $0.url, accessibilityIdentifier: "sidebar.volume.\($0.name)")
            }
            sections.append(volumeSection)
        }
        outline.reloadData()
        for section in sections {
            outline.expandItem(section)
        }
        refreshHomeAppearance()
    }

    func select(url: URL?) {
        suppressSelection = true
        defer { suppressSelection = false }
        guard let url else {
            homeSelected = false
            refreshHomeAppearance()
            outline.deselectAll(nil)
            return
        }
        if let homePlace, homePlace.url.representsSameLocation(as: url) {
            homeSelected = true
            refreshHomeAppearance()
            outline.deselectAll(nil)
            return
        }
        homeSelected = false
        refreshHomeAppearance()
        for section in sections {
            for row in section.rows where row.url.representsSameLocation(as: url) {
                let index = outline.row(forItem: row)
                if index >= 0 {
                    outline.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                    return
                }
            }
        }
        outline.deselectAll(nil)
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item == nil { return sections.count }
        return (item as? SidebarSection)?.rows.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if item == nil { return sections[index] }
        return (item as! SidebarSection).rows[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        item is SidebarSection
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        item is SidebarSection
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        item is SidebarRow
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let section = item as? SidebarSection {
            let text = NSTextField(labelWithString: section.title.uppercased())
            text.font = .systemFont(ofSize: 11, weight: .semibold)
            text.textColor = .secondaryLabelColor
            return text
        }
        guard let row = item as? SidebarRow else { return nil }
        let cell = outlineView.makeView(withIdentifier: NSUserInterfaceItemIdentifier("sidebar.cell"), owner: self) as? NSTableCellView
            ?? makeRowCell()
        cell.textField?.stringValue = row.title
        cell.imageView?.image = NSImage(systemSymbolName: row.symbol, accessibilityDescription: row.title)
        cell.imageView?.contentTintColor = .secondaryLabelColor
        cell.setAccessibilityIdentifier(row.accessibilityIdentifier)
        cell.setAccessibilityLabel(row.title)
        cell.textField?.setAccessibilityIdentifier(row.accessibilityIdentifier)
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let identifier = NSUserInterfaceItemIdentifier("sidebar.row")
        let rowView = outlineView.makeView(withIdentifier: identifier, owner: self) as? NSTableRowView ?? NSTableRowView()
        rowView.identifier = identifier
        if let row = item as? SidebarRow {
            rowView.setAccessibilityIdentifier(row.accessibilityIdentifier)
            rowView.setAccessibilityLabel(row.title)
        }
        return rowView
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !suppressSelection else { return }
        let index = outline.selectedRow
        guard index >= 0, let row = outline.item(atRow: index) as? SidebarRow else { return }
        homeSelected = false
        refreshHomeAppearance()
        onSelect?(row.url)
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        validateDrop info: NSDraggingInfo,
        proposedItem item: Any?,
        proposedChildIndex index: Int
    ) -> NSDragOperation {
        guard item is SidebarRow else { return [] }
        return DragPasteboard.wantsCopy(info) ? .copy : .move
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        acceptDrop info: NSDraggingInfo,
        item: Any?,
        childIndex index: Int
    ) -> Bool {
        guard let row = item as? SidebarRow else { return false }
        let urls = DragPasteboard.fileURLs(from: info.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        onDrop?(urls, row.url, DragPasteboard.wantsCopy(info))
        return true
    }

    @objc private func homeClicked() {
        guard let homePlace else { return }
        homeSelected = true
        refreshHomeAppearance()
        outline.deselectAll(nil)
        onSelect?(homePlace.url)
    }

    private func refreshHomeAppearance() {
        homeButton.contentTintColor = homeSelected ? .controlAccentColor : .labelColor
        homeButton.state = homeSelected ? .on : .off
    }

    private func makeRowCell() -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = NSUserInterfaceItemIdentifier("sidebar.cell")
        let image = NSImageView()
        let text = NSTextField(labelWithString: "")
        text.font = .systemFont(ofSize: 13)
        text.lineBreakMode = .byTruncatingTail
        image.translatesAutoresizingMaskIntoConstraints = false
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(image)
        cell.addSubview(text)
        cell.imageView = image
        cell.textField = text
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            image.heightAnchor.constraint(equalToConstant: 16),
            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }
}

private final class SidebarSection: NSObject {
    let title: String
    var rows: [SidebarRow] = []
    init(title: String) { self.title = title }
}

private final class SidebarRow: NSObject {
    let title: String
    let symbol: String
    let url: URL
    let accessibilityIdentifier: String
    init(title: String, symbol: String, url: URL, accessibilityIdentifier: String) {
        self.title = title
        self.symbol = symbol
        self.url = url
        self.accessibilityIdentifier = accessibilityIdentifier
    }
}
