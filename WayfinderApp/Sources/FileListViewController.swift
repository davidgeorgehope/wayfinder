import AppKit
import WayfinderCore

final class FileListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSSearchFieldDelegate {
    var onOpen: ((DirectoryItem) -> Void)?
    var onSortChange: ((SortKey, Bool) -> Void)?
    var onGrant: (() -> Void)?
    var onRetry: (() -> Void)?
    var onCancelLoad: (() -> Void)?
    var onLeaveLocation: (() -> Void)?
    var onCancelFileOperation: (() -> Void)?
    var onSelectionChange: (([DirectoryItem]) -> Void)?
    var onQuickLook: (() -> Void)?
    var onTrash: (() -> Void)?
    var onRenameCommit: ((DirectoryItem, String) -> Void)?
    var onRenameEnded: (() -> Void)?
    var onContextMenu: ((DirectoryItem?) -> NSMenu?)?
    var onDrop: (([URL], URL, Bool) -> Void)?
    var onSpringOpen: ((DirectoryItem) -> Void)?
    var currentFolderURL: URL?
    var quickLook: QuickLookController?
    var returnKeyBehavior: ReturnKeyBehavior = .open {
        didSet { tableView.returnKeyBehavior = returnKeyBehavior }
    }

    private let tableView = FileListTableView()
    private let scrollView = NSScrollView()
    private let grantView = GrantAccessView()
    private let locationStatus = LocationStatusView()
    private let operationProgress = FileOperationProgressView()
    private let failureLabel = NSTextField(wrappingLabelWithString: "")
    private let retryButton = NSButton(title: "Try Again", target: nil, action: nil)
    private let cancelLoadButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let emptyLabel = NSTextField(labelWithString: "This folder is empty")
    private let spinner = NSProgressIndicator()
    private var iconCancellation = IOCancellation()
    private var iconGeneration = 0
    private let statusLabel = NSTextField(labelWithString: "")
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
    private let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private var items: [DirectoryItem] = []
    private var unfilteredItems: [DirectoryItem] = []
    private var filterQuery = ""
    private let filterBar = NSView()
    private let filterField = NSSearchField()
    private var filterBarHeight: NSLayoutConstraint?
    var onFilterChange: (() -> Void)?
    private var pendingCutURLs: [URL] = []
    private var renamingURL: URL?
    private var renameCancelled = false
    private var spinnerToken = 0
    private var suppressSort = false
    private var fittedVisibleWidth: CGFloat = -1
    private var fittingColumns = false
    private let layoutProbe: NSView = {
        let probe = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        probe.setAccessibilityElement(true)
        probe.setAccessibilityIdentifier("fileList.layout")
        probe.setAccessibilityLabel("Column layout")
        return probe
    }()
    /// Publishes pending-cut names so UI tests can assert the dimmed state
    /// without reading row opacity.
    private let cutProbe: NSView = {
        let probe = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        probe.setAccessibilityElement(true)
        probe.setAccessibilityIdentifier("fileList.cut")
        probe.setAccessibilityLabel("Cut items")
        probe.setAccessibilityValue("")
        return probe
    }()
    /// Visible names in list order, so UI tests can assert folders-on-top
    /// without depending on row frames.
    private let orderProbe: NSView = {
        let probe = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        probe.setAccessibilityElement(true)
        probe.setAccessibilityIdentifier("fileList.order")
        probe.setAccessibilityLabel("List order")
        probe.setAccessibilityValue("")
        return probe
    }()
    /// Publishes the inline-rename selection so UI tests can assert the stem
    /// without reading the field editor.
    private let renameProbe: NSView = {
        let probe = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        probe.setAccessibilityElement(true)
        probe.setAccessibilityIdentifier("fileList.renameSelection")
        probe.setAccessibilityLabel("Rename selection")
        probe.setAccessibilityValue("")
        return probe
    }()
    /// Selected names, so Back/Forward restore can be asserted without relying
    /// on row highlight accessibility.
    private let selectionProbe: NSView = {
        let probe = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        probe.setAccessibilityElement(true)
        probe.setAccessibilityIdentifier("fileList.selection")
        probe.setAccessibilityLabel("Selection")
        probe.setAccessibilityValue("")
        return probe
    }()
    /// Scroll offset in points from the top of the list.
    private let scrollProbe: NSView = {
        let probe = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        probe.setAccessibilityElement(true)
        probe.setAccessibilityIdentifier("fileList.scrollOffset")
        probe.setAccessibilityLabel("Scroll offset")
        probe.setAccessibilityValue("0")
        return probe
    }()
    private enum ContentState {
        case loading
        case browsing
        case grant
        case failure
        case locationIssue
    }
    private var state: ContentState = .loading

    override func loadView() {
        let root = NSView()
        view = root
        configureTable()
        configureOverlays()
        layoutContents()
        locationStatus.onRetry = { [weak self] in self?.onRetry?() }
        locationStatus.onLeave = { [weak self] in self?.onLeaveLocation?() }
        operationProgress.onCancel = { [weak self] in self?.onCancelFileOperation?() }
    }

    func showFileOperationProgress(_ snapshot: FileOperationProgress) {
        operationProgress.show(snapshot)
    }

    func hideFileOperationProgress() {
        operationProgress.hide()
    }

    func beginLoading() {
        state = .loading
        renamingURL = nil
        publishRenameSelection("")
        items = []
        unfilteredItems = []
        resetIconLoads()
        tableView.reloadData()
        publishListOrder()
        scrollView.isHidden = false
        grantView.isHidden = true
        locationStatus.isHidden = true
        failureLabel.isHidden = true
        retryButton.isHidden = true
        cancelLoadButton.isHidden = false
        emptyLabel.isHidden = true
        scheduleSpinner()
        updateStatus()
    }

    func setPendingCutURLs(_ urls: [URL]) {
        let unchanged = pendingCutURLs.count == urls.count && zip(pendingCutURLs, urls).allSatisfy {
            $0.representsSameLocation(as: $1)
        }
        pendingCutURLs = urls
        publishCutState()
        guard state == .browsing, !unchanged else { return }
        // Reloading while the name field is open ends inline rename.
        guard !isRenaming else { return }
        tableView.reloadData()
    }

    func display(items: [DirectoryItem], sortKey: SortKey, ascending: Bool) {
        state = .browsing
        stopSpinner()
        unfilteredItems = items
        self.items = FolderNameFilter.filter(items, query: filterQuery)
        suppressSort = true
        tableView.sortDescriptors = [NSSortDescriptor(key: sortKey.rawValue, ascending: ascending)]
        suppressSort = false
        resetIconLoads()
        tableView.reloadData()
        publishCutState()
        publishListOrder()
        publishSelectionAndScroll()
        scrollView.isHidden = false
        grantView.isHidden = true
        locationStatus.isHidden = true
        failureLabel.isHidden = true
        retryButton.isHidden = true
        cancelLoadButton.isHidden = true
        emptyLabel.stringValue = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "This folder is empty"
            : "No items match this filter"
        emptyLabel.isHidden = !items.isEmpty
        updateStatus()
        revealFirstRowBelowHeader(force: true)
    }

    var isFilterVisible: Bool { !filterBar.isHidden }

    var currentFilterQuery: String { filterQuery }

    func beginFilter() {
        filterBar.isHidden = false
        filterBarHeight?.constant = 32
        view.layoutSubtreeIfNeeded()
        view.window?.makeFirstResponder(filterField)
        filterField.currentEditor()?.selectAll(nil)
    }

    func clearFilter(focusList shouldFocus: Bool = true) {
        filterQuery = ""
        filterField.stringValue = ""
        filterBar.isHidden = true
        filterBarHeight?.constant = 0
        applyCurrentFilter()
        if shouldFocus {
            focusList()
        }
    }

    func applyFilterQuery(_ query: String) {
        filterQuery = query
        applyCurrentFilter()
    }

    private func applyCurrentFilter() {
        guard state == .browsing else { return }
        items = FolderNameFilter.filter(unfilteredItems, query: filterQuery)
        tableView.reloadData()
        publishCutState()
        publishListOrder()
        emptyLabel.stringValue = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "This folder is empty"
            : "No items match this filter"
        emptyLabel.isHidden = !items.isEmpty
        updateStatus()
        onFilterChange?()
    }

    @objc private func filterChanged(_ sender: NSSearchField) {
        applyFilterQuery(sender.stringValue)
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSSearchField) === filterField {
            applyFilterQuery(filterField.stringValue)
        }
    }

    func showGrant(title: String, message: String, buttonTitle: String = "Grant Folder Access…") {
        state = .grant
        stopSpinner()
        items = []
        unfilteredItems = []
        tableView.reloadData()
        publishListOrder()
        grantView.configure(title: title, message: message, buttonTitle: buttonTitle)
        grantView.isHidden = false
        locationStatus.isHidden = true
        scrollView.isHidden = true
        failureLabel.isHidden = true
        retryButton.isHidden = true
        cancelLoadButton.isHidden = true
        emptyLabel.isHidden = true
        statusLabel.stringValue = ""
    }

    func showFailure(_ message: String) {
        state = .failure
        stopSpinner()
        items = []
        unfilteredItems = []
        resetIconLoads()
        publishListOrder()
        failureLabel.stringValue = message
        failureLabel.isHidden = false
        retryButton.isHidden = false
        grantView.isHidden = true
        locationStatus.isHidden = true
        scrollView.isHidden = true
        cancelLoadButton.isHidden = true
        emptyLabel.isHidden = true
        statusLabel.stringValue = ""
    }

    func showLocationIssue(_ kind: LocationStatusKind, locationName: String) {
        state = .locationIssue
        stopSpinner()
        items = []
        unfilteredItems = []
        resetIconLoads()
        tableView.reloadData()
        publishListOrder()
        locationStatus.configure(kind: kind, locationName: locationName)
        locationStatus.isHidden = false
        grantView.isHidden = true
        failureLabel.isHidden = true
        retryButton.isHidden = true
        cancelLoadButton.isHidden = true
        scrollView.isHidden = true
        emptyLabel.isHidden = true
        statusLabel.stringValue = ""
    }

    func cancelIconLoads() {
        resetIconLoads()
    }

    func presentation() -> (selected: [URL], scroll: Double) {
        let selected = tableView.selectedRowIndexes.compactMap { row -> URL? in
            guard items.indices.contains(row) else { return nil }
            return items[row].url
        }
        return (selected, Double(max(0, scrollView.contentView.bounds.origin.y - topScrollY())))
    }

    func restore(selected: [URL], scroll: Double, scrollSelectionIntoView: Bool) {
        guard state == .browsing else { return }
        tableView.deselectAll(nil)
        var firstSelected: Int?
        for (index, item) in items.enumerated() where selected.contains(where: { $0.representsSameLocation(as: item.url) }) {
            if firstSelected == nil { firstSelected = index }
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: true)
        }
        if scrollSelectionIntoView, let firstSelected {
            tableView.scrollRowToVisible(firstSelected)
        } else {
            applyScroll(scroll)
            DispatchQueue.main.async { [weak self] in
                self?.applyScroll(scroll)
            }
        }
        updateStatus()
        publishSelectionAndScroll()
    }

    func focusList() {
        view.window?.makeFirstResponder(tableView)
    }

    var isBrowsing: Bool { state == .browsing }

    var isLoading: Bool { state == .loading }

    var isRenaming: Bool { renamingURL != nil }

    /// Updates the visible row as soon as the file on disk has been renamed.
    /// The folder reload is async, and leaving the old accessibility name in
    /// place makes the previous filename still look present.
    func applyCommittedRename(from oldURL: URL, to newURL: URL) {
        guard let index = items.firstIndex(where: { $0.url.representsSameLocation(as: oldURL) }) else { return }
        items[index].url = newURL
        items[index].name = newURL.lastPathComponent
        if let source = unfilteredItems.firstIndex(where: { $0.url.representsSameLocation(as: oldURL) }) {
            unfilteredItems[source].url = newURL
            unfilteredItems[source].name = newURL.lastPathComponent
        }
        renamingURL = nil
        publishRenameSelection("")
        tableView.reloadData()
    }

    var primarySelectedItem: DirectoryItem? {
        let row = tableView.selectedRow
        guard items.indices.contains(row) else { return nil }
        return items[row]
    }

    var selectedItems: [DirectoryItem] {
        tableView.selectedRowIndexes.compactMap { row in
            items.indices.contains(row) ? items[row] : nil
        }
    }

    func beginRenameSelected() {
        guard let item = primarySelectedItem else { return }
        beginRename(item.url)
    }

    @discardableResult
    func beginRename(_ url: URL) -> Bool {
        guard state == .browsing, let row = rowIndex(matching: url) else { return false }
        renamingURL = items[row].url
        renameCancelled = false
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
        tableView.layoutSubtreeIfNeeded()
        tableView.editColumn(0, row: row, with: nil, select: false)
        DispatchQueue.main.async { [weak self] in
            self?.selectRenameStem()
        }
        return true
    }

    private func rowIndex(matching url: URL) -> Int? {
        if let row = items.firstIndex(where: { $0.url.representsSameLocation(as: url) }) {
            return row
        }
        return items.firstIndex(where: { $0.name == url.lastPathComponent })
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard items.indices.contains(row), let tableColumn else { return nil }
        let item = items[row]
        let reuse = tableColumn.identifier
        let cell = tableView.makeView(withIdentifier: reuse, owner: self) as? NSTableCellView ?? makeCell(for: tableColumn)
        cell.identifier = reuse
        switch tableColumn.identifier.rawValue {
        case "name":
            cell.textField?.stringValue = item.name
            cell.textField?.delegate = self
            cell.textField?.isEditable = renamingURL?.representsSameLocation(as: item.url) == true
            cell.textField?.isBordered = cell.textField?.isEditable == true
            cell.textField?.drawsBackground = cell.textField?.isEditable == true
            if cell.textField?.isEditable == true {
                cell.textField?.setAccessibilityIdentifier("fileList.rename")
                cell.textField?.setAccessibilityLabel(item.name)
            } else {
                // A reused rename field keeps its previous accessibility label
                // unless the label is set again for the current name.
                cell.textField?.setAccessibilityIdentifier(item.name)
                cell.textField?.setAccessibilityLabel(item.name)
                cell.textField?.setAccessibilityValue(item.name)
            }
            let placeholder = FileIconLoader.shared.cachedIcon(for: item.url)
                ?? FileIconLoader.shared.placeholder(isDirectory: item.isDirectory)
            cell.imageView?.image = placeholder
            if FileIconLoader.shared.cachedIcon(for: item.url) == nil {
                requestIcon(for: item, generation: iconGeneration)
            }
            cell.setAccessibilityLabel(item.name)
            cell.setAccessibilityIdentifier(item.name)
            applyCutAppearance(to: cell, item: item)
        case "date":
            if let date = item.modificationDate {
                cell.textField?.stringValue = dateFormatter.string(from: date)
            } else {
                cell.textField?.stringValue = "—"
            }
        case "size":
            if let size = item.size {
                cell.textField?.stringValue = byteFormatter.string(fromByteCount: size)
            } else {
                cell.textField?.stringValue = "—"
            }
        default:
            cell.textField?.stringValue = item.kind
        }
        applyCutAppearance(to: cell, item: item)
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let identifier = NSUserInterfaceItemIdentifier("file.row")
        let rowView = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableRowView ?? NSTableRowView()
        rowView.identifier = identifier
        if items.indices.contains(row) {
            let item = items[row]
            rowView.setAccessibilityLabel(item.name)
            let cut = isPendingCut(item.url)
            rowView.alphaValue = cut ? 0.42 : 1
            rowView.setAccessibilityValue(cut ? "cut" : "")
        } else {
            rowView.alphaValue = 1
            rowView.setAccessibilityValue("")
        }
        return rowView
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard !suppressSort, let descriptor = tableView.sortDescriptors.first, let keyName = descriptor.key, let key = SortKey(rawValue: keyName) else {
            return
        }
        onSortChange?(key, descriptor.ascending)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateStatus()
        publishSelectionAndScroll()
        onSelectionChange?(selectedItems)
        quickLook?.updateIfVisible(selectedItems.map(\.url))
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard items.indices.contains(row) else { return nil }
        return FileDragWriter(url: items[row].url)
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard state == .browsing, currentFolderURL != nil else { return [] }
        let destination = dropDestination(row: row, operation: dropOperation)
        guard destination != nil else { return [] }
        tableView.setDropRow(dropOperation == .on ? row : -1, dropOperation: dropOperation == .on ? .on : .above)
        return DragPasteboard.wantsCopy(info) ? .copy : .move
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> Bool {
        guard let destination = dropDestination(row: row, operation: dropOperation) else { return false }
        let urls = draggedURLs(from: info)
        guard !urls.isEmpty else { return false }
        onDrop?(urls, destination, DragPasteboard.wantsCopy(info))
        return true
    }

    private func configureTable() {
        tableView.setAccessibilityIdentifier("fileList")
        tableView.identifier = NSUserInterfaceItemIdentifier("fileList")
        tableView.dataSource = self
        tableView.delegate = self
        tableView.headerView = NSTableHeaderView()
        tableView.rowHeight = 28
        tableView.intercellSpacing = NSSize(width: 8, height: 4)
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.style = .inset
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.doubleAction = #selector(doubleClicked)
        tableView.target = self
        tableView.quickLook = quickLook
        tableView.returnKeyBehavior = returnKeyBehavior
        tableView.isRenaming = { [weak self] in
            self?.isRenaming == true
        }
        tableView.onOpenSelection = { [weak self] in
            guard let self, let item = self.primarySelectedItem else { return }
            self.onOpen?(item)
        }
        tableView.onRenameSelection = { [weak self] in
            self?.beginRenameSelected()
        }
        tableView.onQuickLook = { [weak self] in
            self?.onQuickLook?()
        }
        tableView.onTrashSelection = { [weak self] in
            self?.onTrash?()
        }
        tableView.onContextMenu = { [weak self] row in
            guard let self else { return nil }
            if row >= 0, self.items.indices.contains(row) {
                return self.onContextMenu?(self.items[row])
            }
            return self.onContextMenu?(nil)
        }
        tableView.onSpringOpen = { [weak self] row in
            guard let self, self.items.indices.contains(row), self.items[row].sortsAsFolder else { return }
            self.onSpringOpen?(self.items[row])
        }
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: false)
        tableView.setAccessibilityIdentifier("fileList")

        tableView.addTableColumn(column(id: "name", title: "Name", width: 280, min: 100, ascending: true, flexible: true))
        tableView.addTableColumn(column(id: "date", title: "Date Modified", width: 176, min: 160, ascending: SortKey.dateModified.preferredInitialAscending, flexible: false))
        tableView.addTableColumn(column(id: "size", title: "Size", width: 116, min: 100, ascending: SortKey.size.preferredInitialAscending, flexible: false))
        tableView.addTableColumn(column(id: "kind", title: "Kind", width: 132, min: 108, ascending: true, flexible: false))

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.setAccessibilityIdentifier("fileList.scroll")
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollBoundsChanged),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
    }

    @objc private func scrollBoundsChanged() {
        publishSelectionAndScroll()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        fitColumnsToVisibleWidth()
        if state == .browsing, scrollView.contentView.bounds.origin.y <= topScrollY() + 0.5 {
            revealFirstRowBelowHeader(force: false)
        }
    }

    /// Name absorbs extra width so Date Modified, Size, and Kind stay fully
    /// inside the clip view instead of running off the right edge.
    /// Column frames include intercell spacing and the inset style's margin, so
    /// the adjustment uses the measured right edge rather than the raw widths.
    private func fitColumnsToVisibleWidth() {
        guard !fittingColumns else { return }
        guard let name = tableView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("name")) else { return }
        let clip = scrollView.contentView.bounds
        let visible = clip.width
        guard visible > 1 else { return }

        fittingColumns = true
        tableView.tile()
        let limit = clip.maxX - 4
        if abs(visible - fittedVisibleWidth) > 0.5 || columnEdge() > clip.maxX + 0.5 {
            for _ in 0..<4 {
                let overflow = columnEdge() - limit
                if overflow <= 0.5 { break }
                let target = min(name.maxWidth, max(name.minWidth, name.width - overflow))
                if abs(name.width - target) <= 0.5 { break }
                name.width = target
                tableView.tile()
            }
            fittedVisibleWidth = visible
        }
        fittingColumns = false
        publishColumnLayout(visibleWidth: visible, visibleMaxX: clip.maxX)
    }

    private func columnEdge() -> CGFloat {
        var edge: CGFloat = 0
        for column in tableView.tableColumns {
            let index = tableView.column(withIdentifier: column.identifier)
            guard index >= 0 else { continue }
            edge = max(edge, tableView.rect(ofColumn: index).maxX)
        }
        return edge
    }

    /// `fits=1;visible=…;name=…;date=…;size=…;kind=…;edge=…` for the launch layout test.
    private func publishColumnLayout(visibleWidth: CGFloat, visibleMaxX: CGFloat) {
        var edge: CGFloat = 0
        var parts = ["visible=\(Int(visibleWidth.rounded(.up)))"]
        for column in tableView.tableColumns {
            let index = tableView.column(withIdentifier: column.identifier)
            guard index >= 0 else { continue }
            let rect = tableView.rect(ofColumn: index)
            edge = max(edge, rect.maxX)
            parts.append("\(column.identifier.rawValue)=\(Int(rect.width.rounded()))")
        }
        let fits = parts.count == 5 && edge <= visibleMaxX + 0.5
        parts.insert("fits=\(fits ? 1 : 0)", at: 0)
        parts.append("edge=\(Int(edge.rounded(.down)))")
        layoutProbe.setAccessibilityValue(parts.joined(separator: ";"))
    }

    private func column(id: String, title: String, width: CGFloat, min: CGFloat, ascending: Bool, flexible: Bool) -> NSTableColumn {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        column.title = title
        column.width = width
        column.minWidth = min
        column.maxWidth = flexible ? 4000 : max(width + 80, min + 40)
        column.sortDescriptorPrototype = NSSortDescriptor(key: sortKeyName(for: id), ascending: ascending)
        column.resizingMask = flexible ? [.autoresizingMask, .userResizingMask] : .userResizingMask
        column.headerCell.alignment = id == "size" ? .right : .left
        column.headerCell.setAccessibilityIdentifier("column.\(id)")
        column.headerCell.setAccessibilityLabel(title)
        return column
    }

    private func sortKeyName(for columnID: String) -> String {
        switch columnID {
        case "date": return SortKey.dateModified.rawValue
        case "size": return SortKey.size.rawValue
        case "kind": return SortKey.kind.rawValue
        default: return SortKey.name.rawValue
        }
    }

    private func makeCell(for column: NSTableColumn) -> NSTableCellView {
        let cell = NSTableCellView()
        let text = NSTextField(labelWithString: "")
        text.font = .systemFont(ofSize: 13)
        text.lineBreakMode = .byTruncatingTail
        text.isEditable = false
        text.isBordered = false
        text.drawsBackground = false
        text.isSelectable = false
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        if column.identifier.rawValue == "name" {
            let image = NSImageView()
            image.translatesAutoresizingMaskIntoConstraints = false
            image.imageScaling = .scaleProportionallyDown
            cell.addSubview(image)
            cell.imageView = image
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 20),
                image.heightAnchor.constraint(equalToConstant: 20),
                text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        } else {
            if column.identifier.rawValue == "size" {
                text.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
                text.alignment = .right
            } else if column.identifier.rawValue == "date" {
                text.alignment = .right
            }
            NSLayoutConstraint.activate([
                text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }
        return cell
    }

    private func configureOverlays() {
        grantView.translatesAutoresizingMaskIntoConstraints = false
        grantView.isHidden = true
        grantView.onGrant = { [weak self] in self?.onGrant?() }

        locationStatus.translatesAutoresizingMaskIntoConstraints = false
        locationStatus.isHidden = true

        operationProgress.translatesAutoresizingMaskIntoConstraints = false

        failureLabel.font = .systemFont(ofSize: 13)
        failureLabel.alignment = .center
        failureLabel.textColor = .secondaryLabelColor
        failureLabel.translatesAutoresizingMaskIntoConstraints = false
        failureLabel.isHidden = true

        retryButton.bezelStyle = .rounded
        retryButton.target = self
        retryButton.action = #selector(retryClicked)
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.isHidden = true
        retryButton.setAccessibilityIdentifier("retry.load")

        cancelLoadButton.bezelStyle = .rounded
        cancelLoadButton.target = self
        cancelLoadButton.action = #selector(cancelLoadClicked)
        cancelLoadButton.translatesAutoresizingMaskIntoConstraints = false
        cancelLoadButton.isHidden = true
        cancelLoadButton.setAccessibilityIdentifier("cancel.load")

        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.isHidden = true

        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.isHidden = true

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        filterBar.translatesAutoresizingMaskIntoConstraints = false
        filterBar.isHidden = true
        filterField.translatesAutoresizingMaskIntoConstraints = false
        filterField.placeholderString = "Filter this folder"
        filterField.target = self
        filterField.action = #selector(filterChanged(_:))
        filterField.delegate = self
        filterField.sendsSearchStringImmediately = true
        filterField.setAccessibilityIdentifier("fileList.filter")
        filterField.setAccessibilityLabel("Filter this folder")
        filterBar.addSubview(filterField)
        NSLayoutConstraint.activate([
            filterField.leadingAnchor.constraint(equalTo: filterBar.leadingAnchor, constant: 10),
            filterField.trailingAnchor.constraint(equalTo: filterBar.trailingAnchor, constant: -10),
            filterField.centerYAnchor.constraint(equalTo: filterBar.centerYAnchor)
        ])
    }

    private func layoutContents() {
        let statusBar = NSView()
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(filterBar)
        view.addSubview(scrollView)
        view.addSubview(grantView)
        view.addSubview(locationStatus)
        view.addSubview(failureLabel)
        view.addSubview(retryButton)
        view.addSubview(cancelLoadButton)
        view.addSubview(emptyLabel)
        view.addSubview(spinner)
        view.addSubview(operationProgress)
        view.addSubview(statusBar)
        statusBar.addSubview(statusLabel)
        layoutProbe.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(layoutProbe)
        cutProbe.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(cutProbe)
        orderProbe.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(orderProbe)
        renameProbe.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(renameProbe)
        selectionProbe.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(selectionProbe)
        scrollProbe.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(scrollProbe)

        let filterHeight = filterBar.heightAnchor.constraint(equalToConstant: 0)
        filterBarHeight = filterHeight
        NSLayoutConstraint.activate([
            filterBar.topAnchor.constraint(equalTo: view.topAnchor),
            filterBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            filterBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            filterHeight,

            scrollView.topAnchor.constraint(equalTo: filterBar.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            grantView.topAnchor.constraint(equalTo: view.topAnchor),
            grantView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grantView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grantView.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            locationStatus.topAnchor.constraint(equalTo: view.topAnchor),
            locationStatus.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            locationStatus.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            locationStatus.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            failureLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            failureLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -16),
            failureLabel.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48),
            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            retryButton.topAnchor.constraint(equalTo: failureLabel.bottomAnchor, constant: 12),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            cancelLoadButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cancelLoadButton.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 12),

            operationProgress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            operationProgress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            operationProgress.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            operationProgress.heightAnchor.constraint(equalToConstant: 32),

            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 22),
            statusLabel.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 12),
            statusLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            layoutProbe.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -8),
            layoutProbe.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            layoutProbe.widthAnchor.constraint(equalToConstant: 4),
            layoutProbe.heightAnchor.constraint(equalToConstant: 4),
            cutProbe.trailingAnchor.constraint(equalTo: layoutProbe.leadingAnchor, constant: -4),
            cutProbe.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            cutProbe.widthAnchor.constraint(equalToConstant: 4),
            cutProbe.heightAnchor.constraint(equalToConstant: 4),
            orderProbe.trailingAnchor.constraint(equalTo: cutProbe.leadingAnchor, constant: -4),
            orderProbe.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            orderProbe.widthAnchor.constraint(equalToConstant: 4),
            orderProbe.heightAnchor.constraint(equalToConstant: 4),
            renameProbe.trailingAnchor.constraint(equalTo: cutProbe.leadingAnchor, constant: -4),
            renameProbe.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            renameProbe.widthAnchor.constraint(equalToConstant: 4),
            renameProbe.heightAnchor.constraint(equalToConstant: 4),
            selectionProbe.trailingAnchor.constraint(equalTo: orderProbe.leadingAnchor, constant: -4),
            selectionProbe.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            selectionProbe.widthAnchor.constraint(equalToConstant: 4),
            selectionProbe.heightAnchor.constraint(equalToConstant: 4),
            scrollProbe.trailingAnchor.constraint(equalTo: selectionProbe.leadingAnchor, constant: -4),
            scrollProbe.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            scrollProbe.widthAnchor.constraint(equalToConstant: 4),
            scrollProbe.heightAnchor.constraint(equalToConstant: 4)
        ])
    }

    private func scheduleSpinner() {
        spinnerToken += 1
        let token = spinnerToken
        spinner.isHidden = true
        spinner.stopAnimation(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, token == self.spinnerToken, self.state == .loading else { return }
            self.spinner.isHidden = false
            self.spinner.startAnimation(nil)
        }
    }

    private func stopSpinner() {
        spinnerToken += 1
        spinner.stopAnimation(nil)
        spinner.isHidden = true
    }

    private func applyScroll(_ scroll: Double) {
        guard state == .browsing else { return }
        let clip = scrollView.contentView
        var origin = clip.bounds.origin
        origin.y = topScrollY() + max(0, CGFloat(scroll))
        origin = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
        if scroll <= 0.5 {
            revealFirstRowBelowHeader(force: true)
        }
        publishSelectionAndScroll()
    }

    /// Floating headers and automatic content insets rest at a negative clip
    /// origin. Scrolling to y = 0 tucks row 0 under the column titles.
    private func topScrollY() -> CGFloat {
        let clip = scrollView.contentView
        let proposed = NSRect(
            x: clip.bounds.origin.x,
            y: -scrollView.contentInsets.top,
            width: max(clip.bounds.width, 1),
            height: max(clip.bounds.height, 1)
        )
        return clip.constrainBoundsRect(proposed).origin.y
    }

    private func revealFirstRowBelowHeader(force: Bool) {
        guard state == .browsing, tableView.numberOfRows > 0 else { return }
        tableView.layoutSubtreeIfNeeded()
        if !force, !firstRowOverlapsHeader() { return }
        let clip = scrollView.contentView
        var origin = clip.bounds.origin
        origin.y = topScrollY()
        origin = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
        if firstRowOverlapsHeader() {
            tableView.scrollRowToVisible(0)
            origin = clip.bounds.origin
            origin.y = min(origin.y, topScrollY())
            clip.scroll(to: origin)
            scrollView.reflectScrolledClipView(clip)
        }
    }

    private func firstRowOverlapsHeader() -> Bool {
        guard let header = tableView.headerView, tableView.numberOfRows > 0 else { return false }
        let headerFrame = header.convert(header.bounds, to: scrollView)
        let rowFrame = tableView.convert(tableView.rect(ofRow: 0), to: scrollView)
        return rowFrame.intersects(headerFrame.insetBy(dx: 0, dy: 0.5))
    }

    private func updateStatus() {
        switch state {
        case .loading:
            statusLabel.stringValue = "Loading…"
        case .grant, .failure, .locationIssue:
            statusLabel.stringValue = ""
        case .browsing:
            let count = items.count
            let selected = tableView.selectedRowIndexes.count
            if !filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                statusLabel.stringValue = "\(count) of \(unfilteredItems.count) items"
            } else if selected > 0 {
                statusLabel.stringValue = "\(selected) of \(count) selected"
            } else if count == 1 {
                statusLabel.stringValue = "1 item"
            } else {
                statusLabel.stringValue = "\(count) items"
            }
            let cutCount = pendingCutURLs.count
            if cutCount == 1 {
                statusLabel.stringValue += " · 1 item cut"
            } else if cutCount > 1 {
                statusLabel.stringValue += " · \(cutCount) items cut"
            }
        }
    }

    private func isPendingCut(_ url: URL) -> Bool {
        pendingCutURLs.contains { $0.representsSameLocation(as: url) }
    }

    private func applyCutAppearance(to cell: NSTableCellView, item: DirectoryItem) {
        let cut = isPendingCut(item.url)
        cell.alphaValue = cut ? 0.42 : 1
        cell.textField?.textColor = cut ? .secondaryLabelColor : .labelColor
        cell.imageView?.alphaValue = cut ? 0.42 : 1
        cell.setAccessibilityValue(cut ? "cut" : "")
    }

    private func publishCutState() {
        let names = items.filter { isPendingCut($0.url) }.map(\.name)
        cutProbe.setAccessibilityValue(names.joined(separator: ","))
        updateStatus()
    }

    private func publishListOrder() {
        orderProbe.setAccessibilityValue(items.map(\.name).joined(separator: ","))
        publishSelectionAndScroll()
    }

    private func publishSelectionAndScroll() {
        selectionProbe.setAccessibilityValue(selectedItems.map(\.name).joined(separator: ","))
        let offset = Int(max(0, scrollView.contentView.bounds.origin.y - topScrollY()).rounded())
        scrollProbe.setAccessibilityValue(String(offset))
    }

    @objc private func doubleClicked() {
        let row = tableView.clickedRow
        guard items.indices.contains(row) else { return }
        onOpen?(items[row])
    }

    @objc private func retryClicked() {
        onRetry?()
    }

    @objc private func cancelLoadClicked() {
        onCancelLoad?()
    }

    private func resetIconLoads() {
        iconCancellation.cancel()
        iconCancellation = IOCancellation()
        iconGeneration += 1
    }

    private func requestIcon(for item: DirectoryItem, generation: Int) {
        let url = item.url
        let cancellation = iconCancellation
        Task { [weak self] in
            guard let image = await FileIconLoader.shared.load(url: url, cancellation: cancellation) else { return }
            DispatchQueue.main.async {
                guard let self, generation == self.iconGeneration, self.state == .browsing else { return }
                guard let row = self.items.firstIndex(where: { $0.url.representsSameLocation(as: url) }) else { return }
                let column = self.tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("name"))
                guard column >= 0,
                      let cell = self.tableView.view(atColumn: column, row: row, makeIfNecessary: false) as? NSTableCellView else {
                    return
                }
                cell.imageView?.image = image
            }
        }
    }

    func attachQuickLook(_ controller: QuickLookController) {
        quickLook = controller
        tableView.quickLook = controller
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            return !finishRename(control.stringValue, commit: true)
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            renameCancelled = true
            renamingURL = nil
            publishRenameSelection("")
            tableView.reloadData()
            focusList()
            onRenameEnded?()
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard renamingURL != nil, !renameCancelled else {
            renameCancelled = false
            return
        }
        guard let field = notification.object as? NSTextField else { return }
        if !finishRename(field.stringValue, commit: true) {
            if let url = renamingURL {
                beginRename(url)
            }
        }
    }

    /// Returns true when the rename ended (committed, cancelled, or unchanged).
    @discardableResult
    private func finishRename(_ raw: String, commit: Bool) -> Bool {
        guard let url = renamingURL, let item = items.first(where: { $0.url.representsSameLocation(as: url) }) else {
            renamingURL = nil
            publishRenameSelection("")
            return true
        }
        if !commit {
            renamingURL = nil
            tableView.reloadData()
            return true
        }
        if raw == item.name {
            renamingURL = nil
            publishRenameSelection("")
            tableView.reloadData()
            focusList()
            onRenameEnded?()
            return true
        }
        // End the edit before the commit reloads the folder. A reload that
        // starts while `renamingURL` is still set is deferred and can leave
        // the old row name on screen.
        renamingURL = nil
        publishRenameSelection("")
        onRenameCommit?(item, raw)
        focusList()
        onRenameEnded?()
        return true
    }

    private func selectRenameStem() {
        guard let url = renamingURL,
              let row = items.firstIndex(where: { $0.url.representsSameLocation(as: url) }),
              let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView,
              let field = cell.textField else { return }
        let item = items[row]
        field.isEditable = true
        field.isBordered = true
        field.drawsBackground = true
        field.setAccessibilityIdentifier("fileList.rename")
        field.setAccessibilityLabel(item.name)
        view.window?.makeFirstResponder(field)
        let range = FileNameRules.renameSelection(for: item.name, isDirectory: item.sortsAsFolder)
        field.currentEditor()?.selectedRange = range
        let selected = (field.stringValue as NSString).substring(with: range)
        field.setAccessibilityValue(selected)
        publishRenameSelection(selected)
    }

    private func publishRenameSelection(_ selected: String) {
        renameProbe.setAccessibilityValue(selected)
    }

    private func dropDestination(row: Int, operation: NSTableView.DropOperation) -> URL? {
        if operation == .on, items.indices.contains(row), items[row].sortsAsFolder {
            return items[row].url
        }
        return currentFolderURL
    }

    private func draggedURLs(from info: NSDraggingInfo) -> [URL] {
        DragPasteboard.fileURLs(from: info.draggingPasteboard)
    }
}
