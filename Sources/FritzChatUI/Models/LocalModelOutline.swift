import AppKit
import SwiftUI

enum LocalModelOutlineRow {
    case heading(LocalModelResults.Group.ID, String, Int)
    case model(LocalModelRow)
    case details(String)
}

/// AppKit owns navigation, disclosure and scrolling. Each model has one
/// nonselectable child for the host's SwiftUI setup controls.
struct LocalModelOutline<Content: View>: NSViewRepresentable {
    let groups: [LocalModelResults.Group]
    @Binding var selection: String?
    @Binding var lineInsets: EdgeInsets
    let detailHeight: CGFloat?
    let setCollapsed: (LocalModelResults.Group.ID, Bool) -> Void
    @ViewBuilder let content: (LocalModelOutlineRow) -> Content

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        let outline = ModelOutlineView()
        outline.setAccessibilityLabel("Local Models")
        outline.style = .inset
        outline.indentationMarkerFollowsCell = true
        outline.headerView = nil
        outline.floatsGroupRows = true
        outline.autoresizingMask = [.width]
        outline.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outline.autoresizesOutlineColumn = false
        outline.usesAutomaticRowHeights = false
        outline.rowHeight = 26
        let column = NSTableColumn(identifier: .init("model"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.delegate = context.coordinator
        outline.dataSource = context.coordinator
        scroll.documentView = outline
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let outline = scroll.documentView as? ModelOutlineView else { return }
        outline.lineInsets = $lineInsets
        context.coordinator.update(outline, parent: self, environment: context.environment)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        guard let outline = scroll.documentView as? ModelOutlineView else { return }
        outline.delegate = nil
        outline.dataSource = nil
        outline.lineInsets = nil
    }

    @MainActor final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        private var parent: LocalModelOutline
        private var environment = EnvironmentValues()
        private var roots: [Item] = []
        private var models: [String: Item] = [:]
        private var expanded: Item?
        private var updating = false

        init(_ parent: LocalModelOutline) { self.parent = parent }

        func update(_ outline: NSOutlineView, parent: LocalModelOutline, environment: EnvironmentValues) {
            updating = true
            defer { updating = false }
            let previousHeight = self.parent.detailHeight
            self.parent = parent
            self.environment = environment

            // Preserve the live SwiftUI controls and scroll position during
            // progress updates. Only a different set or order needs a reload.
            let rebuilding = !rootsMatch(parent.groups)
            if rebuilding {
                models.removeAll(keepingCapacity: true)
                roots = parent.groups.flatMap { items(for: $0) }
                expanded = nil
                let showsTree = roots.first?.branchID != nil
                outline.indentationPerLevel = showsTree ? 18 : 16
                outline.usesAlternatingRowBackgroundColors = !roots.isEmpty && !showsTree
                outline.reloadData()
            } else {
                for group in parent.groups {
                    for row in group.rows { models[row.id]?.row = .model(row) }
                }
                outline.enumerateAvailableRowViews { view, index in
                    guard index >= 0, index < outline.numberOfRows, let item = outline.item(atRow: index) as? Item,
                          let cell = view.view(atColumn: 0) as? HostedCell else { return }
                    cell.update(self.parent.content(item.row), environment: environment)
                }
            }

            // Restore parent branches before their children after filtering or sorting.
            restoreDisclosure(roots, groups: parent.groups, in: outline, rebuilding: rebuilding)
            let selected = parent.selection.flatMap { models[$0] }
            let visible = selected.flatMap { outline.row(forItem: $0) >= 0 ? $0 : nil }
            applySelection(visible, in: outline, previousHeight: previousHeight)
        }

        private func items(for group: LocalModelResults.Group) -> [Item] {
            let children: [Item]
            if group.versions.isEmpty {
                children = group.rows.map { row in
                    let model = Item(.model(row), children: [Item(.details(row.id))])
                    models[row.id] = model
                    return model
                }
            } else {
                children = group.versions.flatMap { items(for: $0) }
            }
            guard let title = group.title else { return children }
            return [Item(.heading(group.id, title, group.rows.count), children: children)]
        }

        private func restoreDisclosure(_ items: [Item], groups: [LocalModelResults.Group],
                                       in outline: NSOutlineView, rebuilding: Bool) {
            for (item, group) in zip(items, groups) where item.isHeading {
                // AppKit retains the expansion of hidden descendants, but only
                // after they have been inserted. Seed each new family's versions
                // before folding it so a later disclosure restores the same tree.
                if !group.collapsed || (rebuilding && !group.versions.isEmpty) {
                    if !outline.isItemExpanded(item) { outline.expandItem(item) }
                    restoreDisclosure(item.children, groups: group.versions, in: outline, rebuilding: rebuilding)
                }
                if group.collapsed && outline.isItemExpanded(item) { outline.collapseItem(item) }
            }
        }

        private func applySelection(_ selected: Item?, in outline: NSOutlineView, previousHeight: CGFloat?) {
            let reveal = selected !== expanded
            if reveal, let expanded { outline.collapseItem(expanded) }
            expanded = selected
            guard let selected else {
                if outline.selectedRow >= 0 { outline.deselectAll(nil) }
                return
            }
            let row = outline.row(forItem: selected)
            guard row >= 0 else { return }
            if outline.selectedRow != row {
                outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
            if !outline.isItemExpanded(selected) { outline.expandItem(selected) }
            // A disclosure click can insert the child at the default height before
            // selection updates. Reapply a cached measurement even if it hasn't changed.
            if let height = parent.detailHeight, reveal || height != previousHeight {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0
                    outline.noteHeightOfRows(withIndexesChanged: IndexSet(integer: row + 1))
                }
            }
            // Scroll again when the first measurement replaces the estimated height.
            guard reveal || (previousHeight == nil && parent.detailHeight != nil) else { return }

            // Bring an offscreen child into the view hierarchy before measuring
            // its SwiftUI height. Keep the summary below any pinned heading.
            outline.scrollRowToVisible(row + 1)
            DispatchQueue.main.async { [weak outline, weak selected] in
                guard let outline, let selected, outline.isItemExpanded(selected),
                      outline.row(forItem: selected) == outline.selectedRow else { return }
                outline.layoutSubtreeIfNeeded()
                let row = outline.selectedRow
                var rect = outline.rect(ofRow: row).union(outline.rect(ofRow: row + 1))
                if let heading = outline.parent(forItem: selected) as? Item, heading.branchID == nil {
                    let height = outline.rect(ofRow: outline.row(forItem: heading)).height
                    rect.origin.y -= height
                    rect.size.height += height
                }
                rect.size.height = min(rect.height, outline.visibleRect.height)
                outline.scrollToVisible(rect)
            }
        }

        private func rootsMatch(_ groups: [LocalModelResults.Group]) -> Bool {
            if groups.count == 1, let group = groups.first, group.title == nil {
                return roots.elementsEqual(group.rows) { $0.modelID == $1.id }
            }
            return headingsMatch(roots, groups)
        }

        private func headingsMatch(_ items: [Item], _ groups: [LocalModelResults.Group]) -> Bool {
            items.elementsEqual(groups) { item, group in
                guard case let .heading(id, title, _) = item.row, id == group.id, title == group.title else { return false }
                if !group.versions.isEmpty { return headingsMatch(item.children, group.versions) }
                return item.children.elementsEqual(group.rows) { $0.modelID == $1.id }
            }
        }

        private func children(of item: Any?) -> [Item] {
            (item as? Item)?.children ?? roots
        }

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            children(of: item).count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            children(of: item)[index]
        }

        func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
            if case .family = (item as? Item)?.branchID { return 30 }
            guard let item = item as? Item, case .details(let id) = item.row,
                  id == parent.selection, let height = parent.detailHeight else { return outlineView.rowHeight }
            return height
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            !children(of: item).isEmpty
        }

        func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
            // AppKit adds section gaps and a floating separator to group rows.
            // Reserve those for Picks and More Models in the flat list.
            guard let item = item as? Item else { return false }
            return item.isHeading && item.branchID == nil
        }

        func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool {
            (item as? Item)?.allowsDisclosure == true
        }

        func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
            (item as? Item)?.allowsDisclosure == true
        }

        func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
            (item as? Item)?.modelID != nil
        }

        func outlineView(_ outlineView: NSOutlineView, typeSelectStringFor tableColumn: NSTableColumn?,
                         item: Any) -> String? {
            guard let item = item as? Item, case .model(let row) = item.row else { return nil }
            return row.name
        }

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard !updating, let outline = notification.object as? NSOutlineView else { return }
            let row = outline.selectedRow
            let id = row >= 0 ? (outline.item(atRow: row) as? Item)?.modelID : nil
            if parent.selection != id { parent.selection = id }
        }

        func outlineViewItemDidExpand(_ notification: Notification) {
            guard !updating, let item = notification.userInfo?["NSObject"] as? Item else { return }
            if let id = item.branchID {
                parent.setCollapsed(id, false)
            } else if let id = item.modelID, parent.selection != id {
                parent.selection = id
            }
        }

        func outlineViewItemDidCollapse(_ notification: Notification) {
            guard !updating, let item = notification.userInfo?["NSObject"] as? Item else { return }
            if let id = item.branchID {
                // A parent's collapse can also notify us about its hidden children.
                if case .version = id, let outline = notification.object as? ModelOutlineView,
                   outline.collapsingFamily { return }
                if let selected = parent.selection, item.containsModel(selected) {
                    parent.selection = nil
                }
                parent.setCollapsed(id, true)
            } else if let id = item.modelID, parent.selection == id {
                parent.selection = nil
            }
        }

        // Each host is a separate SwiftUI root. Forward the scene environment
        // for actions such as opening the Model Storage preference.
        private struct Cell: View {
            let content: Content
            let environment: EnvironmentValues
            var body: some View { content.environment(\.self, environment) }
        }

        private final class HostedCell: NSTableCellView {
            private let host: NSHostingView<Cell>

            init(_ content: Content, environment: EnvironmentValues) {
                host = NSHostingView(rootView: Cell(content: content, environment: environment))
                super.init(frame: .zero)
                host.sceneBridgingOptions = []
                host.sizingOptions = .intrinsicContentSize
                host.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                host.translatesAutoresizingMaskIntoConstraints = false
                addSubview(host)
                NSLayoutConstraint.activate([
                    host.topAnchor.constraint(equalTo: topAnchor),
                    host.bottomAnchor.constraint(equalTo: bottomAnchor),
                    host.leadingAnchor.constraint(equalTo: leadingAnchor),
                    host.trailingAnchor.constraint(equalTo: trailingAnchor),
                ])
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) { fatalError() }

            // AppKit updates this when focus moves between the list and search.
            override var backgroundStyle: NSView.BackgroundStyle {
                didSet {
                    if oldValue != backgroundStyle {
                        update(host.rootView.content, environment: host.rootView.environment)
                    }
                }
            }

            func update(_ content: Content, environment: EnvironmentValues) {
                var environment = environment
                environment.backgroundProminence = backgroundStyle == .emphasized ? .increased : .standard
                host.rootView = Cell(content: content, environment: environment)
            }
        }

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let item = item as? Item else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("LocalModelCell")
            let content = parent.content(item.row)
            if let cell = outlineView.makeView(withIdentifier: identifier, owner: nil) as? HostedCell {
                cell.update(content, environment: environment)
                return cell
            }
            let cell = HostedCell(content, environment: environment)
            cell.identifier = identifier
            return cell
        }
    }
}

private final class Item: NSObject {
    var row: LocalModelOutlineRow
    let children: [Item]

    init(_ row: LocalModelOutlineRow, children: [Item] = []) {
        self.row = row
        self.children = children
    }

    var isHeading: Bool {
        if case .heading = row { return true }
        return false
    }

    var branchID: LocalModelResults.Group.ID? {
        guard case .heading(let id, _, _) = row else { return nil }
        switch id {
        case .family, .version: return id
        case .picks, .models: return nil
        }
    }

    func containsModel(_ id: String) -> Bool {
        children.contains { $0.modelID == id || ($0.isHeading && $0.containsModel(id)) }
    }

    var allowsDisclosure: Bool { modelID != nil || branchID != nil }

    var modelID: String? {
        if case .model(let model) = row { return model.id }
        return nil
    }
}

private final class ModelOutlineView: NSOutlineView {
    var lineInsets: Binding<EdgeInsets>?
    private var lastInsets: EdgeInsets?

    // Match the SwiftUI sort buttons to the actual summary column, including
    // the disclosure gutter and the user's scrollbar preference.
    override func layout() {
        super.layout()
        guard let scroll = enclosingScrollView, numberOfRows > 0 else { return }
        guard let first = (0..<numberOfRows).first(where: { (item(atRow: $0) as? Item)?.modelID != nil }) else { return }
        let frame = convert(frameOfCell(atColumn: 0, row: first), to: scroll)
        guard frame.width > 0, frame.maxX <= scroll.bounds.width else { return }
        let left = frame.minX
        let right = scroll.bounds.width - frame.maxX
        let rtl = userInterfaceLayoutDirection == .rightToLeft
        let insets = EdgeInsets(top: 0, leading: rtl ? right : left, bottom: 0, trailing: rtl ? left : right)
        guard lastInsets != insets else { return }
        lastInsets = insets
        DispatchQueue.main.async { [weak self] in
            guard let self, lastInsets == insets else { return }
            lineInsets?.wrappedValue = insets
        }
    }

    private(set) var collapsingFamily = false

    override func collapseItem(_ item: Any?, collapseChildren: Bool) {
        // Close the selected detail before hiding it. Recursively collapsing
        // the family would also discard the user's individual version choices.
        if let branch = item as? Item, branch.branchID != nil, selectedRow >= 0,
           let selected = self.item(atRow: selectedRow) as? Item,
           let id = selected.modelID, branch.containsModel(id) {
            deselectAll(nil)
            super.collapseItem(selected, collapseChildren: false)
        }
        let previous = collapsingFamily
        if case .family = (item as? Item)?.branchID { collapsingFamily = true }
        defer { collapsingFamily = previous }
        super.collapseItem(item, collapseChildren: collapseChildren)
    }

    override func cancelOperation(_ sender: Any?) {
        guard selectedRow >= 0 else { return super.cancelOperation(sender) }
        deselectAll(sender)
    }
}
