import AppKit
import SwiftUI

// MARK: - Document selection state

extension DesignDocument {
    /// Selected groups (including pinned Finder Contents) in tree order, frontmost first.
    var selectedGroupIDs: [UUID] {
        layerTree.nodeIDsInOrder.filter { id in
            selectedLayerIDs.contains(id) && layerTree.node(withID: id)?.isGroup == true
        }
    }

    /// The group a new artwork layer would be inserted into: the frontmost selected group.
    var selectedInsertionGroupID: UUID? { selectedGroupIDs.first }

    /// Where a newly created layer of `role` belongs given the current selection: inside a selected
    /// group, in front of a selected leaf, or at the front of its legal range in Finder Contents.
    func insertionPointForNewLayer(role: LayerRole) -> InsertionPoint {
        layerTree.insertionPointForNewLayer(role: role, selection: selectedLayerIDs, roles: layerRoles)
    }
}

// MARK: - Row content

/// Everything a row displays. The tree owns structure; this owns presentation.
struct LayerRowContent: Equatable {
    var title: String
    var symbolName: String
    /// A resolved icon or thumbnail. When `nil` the SF Symbol is shown.
    var image: NSImage?
    var symbolTint: NSColor?
    var isVisible: Bool
    /// True when an ancestor group is hidden, so the row is not painted regardless of its own flag.
    var isDimmed: Bool = false
}

/// A context-menu command. An empty title is a separator.
struct LayerMenuEntry {
    var title: String
    var isEnabled: Bool = true
    var handler: () -> Void = {}
}

// MARK: - Representable

/// The hierarchical Layers sidebar: a source-list `NSOutlineView` over a `LayerTree`.
///
/// Row order top-to-bottom is front-to-back. The view is a pure projection: selection, visibility,
/// and structural moves are reported through callbacks, and group expansion is UI-only state.
struct LayerOutlineView: NSViewRepresentable {
    var tree: LayerTree
    var roles: LayerRoleMap
    var rows: [UUID: LayerRowContent]
    var selection: Set<UUID>
    @Binding var collapsedGroupIDs: Set<UUID>
    var onSelectionChange: (Set<UUID>) -> Void
    var onToggleVisibility: (UUID) -> Void
    var onMove: ([UUID], InsertionPoint) -> Void
    var contextMenu: (UUID) -> [LayerMenuEntry]

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = LayerOutlineNSView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("layer"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .sourceList
        outline.backgroundColor = .clear
        outline.allowsMultipleSelection = true
        outline.allowsEmptySelection = true
        outline.floatsGroupRows = false
        outline.autoresizesOutlineColumn = false
        outline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outline.rowHeight = 28
        outline.indentationPerLevel = 14
        outline.registerForDraggedTypes([Coordinator.dragType])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.setAccessibilityLabel("Layers")

        outline.dataSource = context.coordinator
        outline.delegate = context.coordinator
        outline.menuProvider = { [weak coordinator = context.coordinator] id in coordinator?.menu(for: id) }
        context.coordinator.outline = outline

        let scrollView = NSScrollView()
        scrollView.documentView = outline
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.apply()
    }

    // MARK: Coordinator

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        static let dragType = NSPasteboard.PasteboardType("com.stuffbucket.dmg-studio.layer-node-ids")

        var parent: LayerOutlineView
        weak var outline: LayerOutlineNSView?

        private var nodes: [UUID: LayerRowNode] = [:]
        private var rootNodes: [LayerRowNode] = []
        private var groupNodesInOrder: [LayerRowNode] = []
        private var renderedTree: LayerTree?
        private var renderedRows: [UUID: LayerRowContent] = [:]
        /// Suppresses delegate callbacks for changes this coordinator makes itself.
        private var isApplying = false

        init(_ parent: LayerOutlineView) {
            self.parent = parent
        }

        // MARK: Applying SwiftUI state

        func apply() {
            guard let outline else { return }
            isApplying = true
            defer { isApplying = false }

            if renderedTree != parent.tree {
                rebuildNodes()
                renderedTree = parent.tree
                renderedRows = parent.rows
                outline.reloadData()
            } else if renderedRows != parent.rows {
                for (id, content) in parent.rows where renderedRows[id] != content {
                    guard let node = nodes[id] else { continue }
                    let row = outline.row(forItem: node)
                    if row >= 0, let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? LayerCellView {
                        cell.configure(content: content, node: node)
                    }
                }
                renderedRows = parent.rows
            }

            // Preorder, so a nested group is expanded after the group that contains it.
            for node in groupNodesInOrder {
                let shouldExpand = !parent.collapsedGroupIDs.contains(node.id)
                if outline.isItemExpanded(node) != shouldExpand {
                    if shouldExpand {
                        outline.expandItem(node)
                    } else {
                        outline.collapseItem(node)
                    }
                }
            }
            syncSelection()
        }

        private func rebuildNodes() {
            var fresh: [UUID: LayerRowNode] = [:]
            var groups: [LayerRowNode] = []

            func build(_ source: LayerTreeNode) -> LayerRowNode {
                // Reusing instances keeps NSOutlineView's item identity stable across reloads.
                let node = nodes[source.id] ?? LayerRowNode(id: source.id)
                switch source {
                case .layer: node.kind = .layer
                case .group: node.kind = .group
                case .finderBackground: node.kind = .finderBackground
                }
                node.isPinned = source.isPinned
                if source.isGroup { groups.append(node) }
                node.children = source.group?.children.map(build) ?? []
                fresh[source.id] = node
                return node
            }

            rootNodes = parent.tree.roots.map(build)
            nodes = fresh
            groupNodesInOrder = groups
        }

        private func syncSelection() {
            guard let outline else { return }
            var target = IndexSet()
            for id in parent.selection {
                guard let node = nodes[id] else { continue }
                let row = outline.row(forItem: node)
                if row >= 0 { target.insert(row) }
            }
            if outline.selectedRowIndexes != target {
                outline.selectRowIndexes(target, byExtendingSelection: false)
            }
        }

        private func selectedIDs() -> Set<UUID> {
            guard let outline else { return [] }
            return Set(outline.selectedRowIndexes.compactMap { (outline.item(atRow: $0) as? LayerRowNode)?.id })
        }

        // MARK: Data source

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            guard let node = item as? LayerRowNode else { return rootNodes.count }
            return node.children.count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            guard let node = item as? LayerRowNode else { return rootNodes[index] }
            return node.children[index]
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            (item as? LayerRowNode)?.kind == .group
        }

        // MARK: Delegate

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let node = item as? LayerRowNode else { return nil }
            let cell = outlineView.makeView(withIdentifier: LayerCellView.identifier, owner: nil) as? LayerCellView
                ?? LayerCellView()
            cell.identifier = LayerCellView.identifier
            cell.onToggleVisibility = { [weak self] in self?.parent.onToggleVisibility(node.id) }
            cell.configure(content: renderedRows[node.id] ?? Self.fallbackContent(for: node), node: node)
            return cell
        }

        func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
            outlineView.makeView(withIdentifier: LayerRowView.identifier, owner: nil) as? LayerRowView
                ?? {
                    let row = LayerRowView()
                    row.identifier = LayerRowView.identifier
                    return row
                }()
        }

        func outlineView(_ outlineView: NSOutlineView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
            // Pinned rows (Finder Contents, Finder Background) are only ever selected on their own.
            guard proposed.count > 1 else { return proposed }
            let unpinned = proposed.filter { (outlineView.item(atRow: $0) as? LayerRowNode)?.isPinned != true }
            return unpinned.count == proposed.count ? proposed : IndexSet(unpinned)
        }

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard !isApplying else { return }
            parent.onSelectionChange(selectedIDs())
        }

        func outlineViewItemDidExpand(_ notification: Notification) {
            groupExpansionChanged(notification, isExpanded: true)
        }

        func outlineViewItemDidCollapse(_ notification: Notification) {
            groupExpansionChanged(notification, isExpanded: false)
        }

        private func groupExpansionChanged(_ notification: Notification, isExpanded: Bool) {
            guard !isApplying, let node = notification.userInfo?["NSObject"] as? LayerRowNode else { return }
            if isExpanded {
                parent.collapsedGroupIDs.remove(node.id)
            } else {
                parent.collapsedGroupIDs.insert(node.id)
            }
        }

        private static func fallbackContent(for node: LayerRowNode) -> LayerRowContent {
            LayerRowContent(
                title: node.kind == .group ? "Group" : "Layer",
                symbolName: node.kind == .group ? "folder" : "square",
                isVisible: true
            )
        }

        // MARK: Drag and drop

        func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
            guard let node = item as? LayerRowNode, !node.isPinned else { return nil }
            let pasteboardItem = NSPasteboardItem()
            pasteboardItem.setString(node.id.uuidString, forType: Self.dragType)
            return pasteboardItem
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            validateDrop info: NSDraggingInfo,
            proposedItem item: Any?,
            proposedChildIndex index: Int
        ) -> NSDragOperation {
            guard let drop = resolvedDrop(info, outlineView: outlineView, item: item, index: index) else { return [] }
            outlineView.setDropItem(drop.targetItem, dropChildIndex: drop.childIndex)
            return .move
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            acceptDrop info: NSDraggingInfo,
            item: Any?,
            childIndex index: Int
        ) -> Bool {
            guard let drop = resolvedDrop(info, outlineView: outlineView, item: item, index: index) else { return false }
            if let parentID = drop.point.parentID { parent.collapsedGroupIDs.remove(parentID) }
            parent.onMove(drop.ids, drop.point)
            return true
        }

        private struct ResolvedDrop {
            var ids: [UUID]
            var point: InsertionPoint
            var targetItem: LayerRowNode?
            var childIndex: Int
        }

        private func resolvedDrop(
            _ info: NSDraggingInfo,
            outlineView: NSOutlineView,
            item: Any?,
            index: Int
        ) -> ResolvedDrop? {
            let ids = (info.draggingPasteboard.pasteboardItems ?? []).compactMap {
                $0.string(forType: Self.dragType).flatMap(UUID.init(uuidString:))
            }
            guard !ids.isEmpty, let tree = renderedTree else { return nil }

            let proposed: InsertionPoint
            if let node = item as? LayerRowNode {
                if node.kind == .group, index != NSOutlineViewDropOnItemIndex {
                    proposed = InsertionPoint(
                        parentID: node.id,
                        beforeSiblingID: index < node.children.count ? node.children[index].id : nil
                    )
                } else {
                    switch node.kind {
                    case .group:
                        proposed = InsertionPoint(parentID: node.id, beforeSiblingID: node.children.first?.id)
                    case .finderBackground:
                        proposed = InsertionPoint(parentID: LayerTree.finderBackgroundID)
                    case .layer:
                        let container = outlineView.parent(forItem: node) as? LayerRowNode
                        proposed = InsertionPoint(parentID: container?.id, beforeSiblingID: node.id)
                    }
                }
            } else {
                proposed = InsertionPoint(
                    parentID: nil,
                    beforeSiblingID: index >= 0 && index < rootNodes.count ? rootNodes[index].id : nil
                )
            }

            guard let point = tree.resolveDrop(of: ids, proposed: proposed, roles: parent.roles) else { return nil }
            let target = point.parentID.flatMap { nodes[$0] }
            let siblings = target?.children ?? rootNodes
            let childIndex = point.beforeSiblingID.flatMap { id in siblings.firstIndex(where: { $0.id == id }) }
                ?? siblings.count
            return ResolvedDrop(ids: ids, point: point, targetItem: target, childIndex: childIndex)
        }

        // MARK: Context menu

        func menu(for id: UUID) -> NSMenu? {
            let entries = parent.contextMenu(id)
            guard !entries.isEmpty else { return nil }
            let menu = NSMenu()
            menu.autoenablesItems = false
            for entry in entries {
                if entry.title.isEmpty {
                    menu.addItem(.separator())
                } else {
                    menu.addItem(ClosureMenuItem(entry: entry))
                }
            }
            return menu
        }
    }
}

// MARK: - AppKit pieces

/// Identity-stable outline item. `LayerTree` stays the source of truth; nodes mirror it for AppKit.
@MainActor
final class LayerRowNode: NSObject {
    enum Kind { case layer, group, finderBackground }

    let id: UUID
    var kind: Kind = .layer
    var isPinned = false
    var children: [LayerRowNode] = []

    init(id: UUID) {
        self.id = id
    }
}

final class LayerOutlineNSView: NSOutlineView {
    var menuProvider: ((UUID) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0, let node = item(atRow: row) as? LayerRowNode else { return nil }
        return menuProvider?(node.id)
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(entry: LayerMenuEntry) {
        handler = entry.handler
        super.init(title: entry.title, action: #selector(run), keyEquivalent: "")
        target = self
        isEnabled = entry.isEnabled
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func run() { handler() }
}

/// Draws the hover tint behind unselected rows; selection keeps the native source-list highlight.
final class LayerRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("LayerRow")

    private var isHovered = false {
        didSet { if oldValue != isHovered { needsDisplay = true } }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func prepareForReuse() {
        super.prepareForReuse()
        isHovered = false
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        guard isHovered, !isSelected else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.10).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 1), xRadius: 6, yRadius: 6).fill()
    }
}

final class LayerCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("LayerCell")

    var onToggleVisibility: (() -> Void)?

    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let visibilityButton = NSButton()
    private var content: LayerRowContent?
    private var usesSymbol = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        imageView = iconView

        titleField.lineBreakMode = .byTruncatingTail
        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField = titleField

        visibilityButton.isBordered = false
        visibilityButton.imagePosition = .imageOnly
        visibilityButton.target = self
        visibilityButton.action = #selector(toggleVisibility)
        visibilityButton.translatesAutoresizingMaskIntoConstraints = false
        visibilityButton.setContentHuggingPriority(.required, for: .horizontal)

        addSubview(iconView)
        addSubview(titleField)
        addSubview(visibilityButton)
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),
            titleField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleField.trailingAnchor.constraint(lessThanOrEqualTo: visibilityButton.leadingAnchor, constant: -4),
            visibilityButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            visibilityButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            visibilityButton.widthAnchor.constraint(equalToConstant: 20),
            visibilityButton.heightAnchor.constraint(equalToConstant: 20)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { updateColors() }
    }

    @objc private func toggleVisibility() { onToggleVisibility?() }

    func configure(content: LayerRowContent, node: LayerRowNode) {
        self.content = content
        let isStructural = node.kind != .layer

        titleField.stringValue = content.title
        titleField.font = .systemFont(ofSize: 13, weight: isStructural ? .medium : .regular)

        if let image = content.image {
            usesSymbol = false
            iconView.image = image
        } else {
            usesSymbol = true
            let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            iconView.image = NSImage(systemSymbolName: content.symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
        }

        let symbol = content.isVisible ? "eye" : "eye.slash"
        let action = content.isVisible ? "Hide \(content.title)" : "Show \(content.title)"
        visibilityButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: action)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular))
        visibilityButton.toolTip = action
        visibilityButton.setAccessibilityLabel(action)
        setAccessibilityLabel(content.title)
        updateColors()
    }

    private func updateColors() {
        guard let content else { return }
        let emphasized = backgroundStyle == .emphasized
        let isMuted = !content.isVisible || content.isDimmed

        titleField.textColor = emphasized
            ? .alternateSelectedControlTextColor
            : (isMuted ? .secondaryLabelColor : .labelColor)
        iconView.alphaValue = isMuted ? 0.55 : 1
        iconView.contentTintColor = usesSymbol
            ? (emphasized ? .alternateSelectedControlTextColor : (content.symbolTint ?? .secondaryLabelColor))
            : nil
        visibilityButton.contentTintColor = emphasized
            ? .alternateSelectedControlTextColor
            : (content.isVisible ? .secondaryLabelColor : .tertiaryLabelColor)
    }
}
