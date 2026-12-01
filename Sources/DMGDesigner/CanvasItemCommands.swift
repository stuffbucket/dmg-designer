import AppKit
import Foundation

/// Undoable commands that mutate canvas items and their matching layer-tree nodes together.
@MainActor
final class CanvasItemCommands {
    private static let pasteboardType = NSPasteboard.PasteboardType("com.stuffbucket.dmg-studio.canvas-items")

    private let document: DesignDocument
    private let mutations: DocumentMutationCoordinator
    private let assets: DesignerAssetStore

    init(
        document: DesignDocument,
        mutations: DocumentMutationCoordinator,
        assets: DesignerAssetStore
    ) {
        self.document = document
        self.mutations = mutations
        self.assets = assets
    }

    var canPaste: Bool {
        NSPasteboard.general.data(forType: Self.pasteboardType) != nil
    }

    func insert(
        _ newItem: CanvasItem,
        relativeTo selection: Set<UUID>? = nil,
        selectInsertedItem: Bool = true
    ) {
        var item = newItem
        item.initializeDefaultFillsIfNeeded()

        var tree = validLayerTree
        let insertion = tree.insertionPointForNewLayer(
            role: item.kind.layerRole,
            selection: selection ?? document.selectedLayerIDs,
            roles: document.layerRoles
        )
        document.items.append(item)
        do {
            try tree.insert([.layer(item.id)], at: insertion, roles: document.layerRoles)
            document.layerTree = tree
        } catch {
            document.normalizeLayerTree()
        }
        if selectInsertedItem {
            document.selectedLayerIDs = [item.id]
        }
    }

    func addShape(_ option: ShapeToolOption, at point: CGPoint) {
        mutations.perform("Add \(option.title)") {
            let geometry: VectorGeometry = option == .ellipse ? .ellipse : .rectangle(cornerRadius: 0)
            var item = CanvasItem(
                kind: .shape,
                label: option.title,
                x: Double(point.x),
                y: Double(point.y),
                width: 180,
                height: 100,
                geometry: geometry,
                fills: PaintStack.solid(hex: document.accentHex)
            )
            item.initializeDefaultFillsIfNeeded()
            insert(item)
        }
    }

    func addPath(_ option: PathToolOption, at point: CGPoint) {
        guard let preset = VectorPathPreset(rawValue: option.rawValue) else { return }
        mutations.perform("Add \(option.title)") {
            let size = CGSize(width: 180, height: 84)
            let color = document.style == .glass || document.style == .aurora ? "FFFFFF" : "1F2024"
            let stroke = preset.defaultStroke(colorHex: color, weight: 2.5)
            let item = CanvasItem(
                kind: .path,
                label: option.title,
                x: Double(point.x),
                y: Double(point.y),
                width: size.width,
                height: size.height,
                geometry: .path(preset.path(size: size, weight: stroke.weight)),
                fills: .empty,
                stroke: stroke
            )
            insert(item)
        }
    }

    func addItem(_ kind: CanvasItemKind, at position: CGPoint? = nil) {
        if kind == .applicationsLink,
           let existing = document.items.first(where: { $0.kind == .applicationsLink }) {
            document.selectedItemID = existing.id
            return
        }

        mutations.perform("Add Item") {
            let count = document.items.count
            let label: String
            switch kind {
            case .application: label = "Your App"
            case .applicationsLink: label = "Applications"
            case .file: label = "Read Me"
            case .folder: label = "Folder"
            case .symlink: label = "Link"
            case .image: label = "Image"
            case .text: label = "New Text"
            case .symbol: label = "Symbol"
            case .shape: label = "Shape"
            case .path: label = "Path"
            }

            var item = CanvasItem(
                kind: kind,
                label: label,
                x: position.map { Double($0.x) } ?? (kind.isArtwork ? 330 : 130 + Double((count % 4) * 130)),
                y: position.map { Double($0.y) } ?? (kind.isArtwork ? 110 : 280)
            )
            if kind == .text {
                item.width = 280
                item.height = 54
                item.labelTextHex = document.style == .glass || document.style == .aurora ? "FFFFFF" : "1F2024"
            } else if kind == .symbol {
                item.width = 80
                item.height = 80
                item.labelTextHex = document.accentHex
            } else if kind == .shape {
                item.width = 180
                item.height = 100
                item.labelBackdropHex = document.accentHex
            }
            item.initializeDefaultFillsIfNeeded()
            insert(item)
        }
    }

    func copy(_ item: CanvasItem) {
        _ = copyItems(withIDs: contextItemIDs(for: item))
    }

    func cut(_ item: CanvasItem) {
        let ids = contextItemIDs(for: item)
        guard copyItems(withIDs: ids) else { return }
        deleteItems(withIDs: ids, actionName: ids.count == 1 ? "Cut Item" : "Cut Items")
    }

    func copySelected() {
        _ = copyItems(withIDs: document.selectedItemIDs)
    }

    func cutSelected() {
        let ids = document.selectedItemIDs
        guard copyItems(withIDs: ids) else { return }
        deleteItems(withIDs: ids, actionName: ids.count == 1 ? "Cut Item" : "Cut Items")
    }

    func paste() {
        guard let data = NSPasteboard.general.data(forType: Self.pasteboardType),
              let decodedItems = try? JSONDecoder().decode([CanvasItem].self, from: data) else { return }
        let copiedItems = decodedItems.filter { $0.kind != .application }
        guard !copiedItems.isEmpty else { return }

        mutations.perform(copiedItems.count == 1 ? "Paste Item" : "Paste Items") {
            let insertionSelection = document.selectedLayerIDs
            var pastedIDs: Set<UUID> = []
            for copiedItem in copiedItems {
                var item = copiedItem
                item.id = UUID()
                item.x = min(document.canvasWidth - 20, item.x + 20)
                item.y = min(document.canvasHeight - 20, item.y + 20)
                insert(item, relativeTo: insertionSelection, selectInsertedItem: false)
                assets.restore(item: item, document: document)
                pastedIDs.insert(item.id)
            }
            document.selectedItemIDs = pastedIDs
            document.refreshEstimatedImageSize()
        }
    }

    func duplicate(_ item: CanvasItem) {
        let ids = contextItemIDs(for: item)
        let items = document.items.filter { ids.contains($0.id) }
        guard !items.isEmpty else { return }

        mutations.perform(items.count == 1 ? "Duplicate Item" : "Duplicate Items") {
            let insertionSelection = document.selectedLayerIDs
            var duplicatedIDs: Set<UUID> = []
            for original in items {
                var copy = original
                copy.id = UUID()
                copy.x += 24
                copy.y += 24
                copy.label += " Copy"
                insert(copy, relativeTo: insertionSelection, selectInsertedItem: false)
                assets.copyIcon(from: original.id, to: copy.id)
                duplicatedIDs.insert(copy.id)
            }
            document.selectedItemIDs = duplicatedIDs
            document.refreshEstimatedImageSize()
        }
    }

    func delete(_ item: CanvasItem) {
        guard item.kind != .application else { return }
        deleteItems(withIDs: [item.id], actionName: "Delete Item", selectFallback: true)
    }

    func deleteContextItems(_ item: CanvasItem) {
        let ids = contextItemIDs(for: item)
        deleteItems(withIDs: ids, actionName: ids.count == 1 ? "Delete Item" : "Delete Items")
    }

    func deleteSelected() {
        let ids = document.selectedItemIDs
        guard !ids.isEmpty else { return }
        deleteItems(withIDs: ids, actionName: ids.count == 1 ? "Delete Item" : "Delete Items")
    }

    private var validLayerTree: LayerTree {
        let tree = document.layerTree
        if tree.isValid(roles: document.layerRoles) { return tree }
        return tree.normalized(layers: document.items.map { ($0.id, $0.kind.layerRole) })
    }

    private func contextItemIDs(for item: CanvasItem) -> Set<UUID> {
        document.selectedItemIDs.contains(item.id) ? document.selectedItemIDs : [item.id]
    }

    @discardableResult
    private func copyItems(withIDs ids: Set<UUID>) -> Bool {
        let items = document.items.filter { ids.contains($0.id) }
        guard !items.isEmpty, let data = try? JSONEncoder().encode(items) else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setData(data, forType: Self.pasteboardType)
    }

    private func deleteItems(
        withIDs ids: Set<UUID>,
        actionName: String,
        selectFallback: Bool = false
    ) {
        let removableIDs = Set(document.items.lazy.filter {
            ids.contains($0.id) && $0.kind != .application
        }.map(\.id))
        guard !removableIDs.isEmpty else { return }

        mutations.perform(actionName) {
            var tree = validLayerTree
            let removedTreeNodes = try? tree.remove(removableIDs)
            document.items.removeAll { removableIDs.contains($0.id) }
            if removedTreeNodes == nil {
                tree = tree.normalized(layers: document.items.map { ($0.id, $0.kind.layerRole) })
            }
            document.layerTree = tree
            for id in removableIDs { assets.remove(itemID: id) }
            document.selectedItemIDs.subtract(removableIDs)
            if selectFallback, document.selectedItemIDs.isEmpty, let first = document.items.first?.id {
                document.selectedItemIDs = [first]
            }
            document.refreshEstimatedImageSize()
        }
    }
}
