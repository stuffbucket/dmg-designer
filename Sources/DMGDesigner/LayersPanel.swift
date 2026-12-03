import AppKit
import SwiftUI

/// Layer-tree outline: projects the document into rows and routes selection, visibility,
/// structural moves and context-menu commands.
struct LayersPanel: View {
    let document: DesignDocument
    let mutations: DocumentMutationCoordinator
    let selection: EditorSelectionState
    let tree: LayerTree
    let resolvedIcons: [UUID: NSImage]
    let applicationDisplayName: String
    @Binding var collapsedGroupIDs: Set<UUID>
    let canPasteItems: () -> Bool
    let onCut: (CanvasItem) -> Void
    let onCopy: (CanvasItem) -> Void
    let onPaste: () -> Void
    let onDuplicate: (CanvasItem) -> Void
    let onDelete: (CanvasItem) -> Void

    var body: some View {
        LayerOutlineView(
            tree: tree,
            roles: document.layerRoles,
            rows: rowContents(),
            selection: document.selectedLayerIDs,
            collapsedGroupIDs: $collapsedGroupIDs,
            onSelectionChange: selection.setOutlineSelection,
            onToggleVisibility: toggleVisibility,
            onMove: moveLayers,
            contextMenu: contextMenu
        )
    }

    private func rowContents() -> [UUID: LayerRowContent] {
        let itemsByID = Dictionary(document.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var rows: [UUID: LayerRowContent] = [:]

        func visit(_ nodes: [LayerTreeNode], ancestorsVisible: Bool) {
            for node in nodes {
                switch node {
                case .layer(let id):
                    guard let item = itemsByID[id] else { continue }
                    rows[id] = rowContent(for: item, dimmed: !ancestorsVisible)
                case .group(let group):
                    rows[group.id] = LayerRowContent(
                        title: group.name,
                        symbolName: group.isPinned ? "shippingbox" : "folder",
                        isVisible: group.isVisible,
                        isDimmed: !ancestorsVisible
                    )
                    visit(group.children, ancestorsVisible: ancestorsVisible && group.isVisible)
                case .finderBackground:
                    rows[node.id] = LayerRowContent(
                        title: "Finder Background \u{00B7} \(finderBackgroundLayerName)",
                        symbolName: "photo.on.rectangle.angled",
                        isVisible: document.finderBackgroundVisible,
                        isDimmed: !ancestorsVisible
                    )
                }
            }
        }
        visit(tree.roots, ancestorsVisible: true)
        return rows
    }

    private func rowContent(for item: CanvasItem, dimmed: Bool) -> LayerRowContent {
        var content = LayerRowContent(
            title: title(for: item),
            symbolName: item.systemImage,
            symbolTint: item.kind == .applicationsLink ? .systemBlue : nil,
            isVisible: item.isVisible,
            isDimmed: dimmed
        )
        if item.kind == .application && document.sourceAppPath == nil {
            content.symbolName = "app.dashed"
        } else if let image = resolvedIcons[item.id] {
            content.image = image
        }
        return content
    }

    private func title(for item: CanvasItem) -> String {
        guard item.kind == .application else { return item.label }
        return document.sourceAppPath == nil ? "Choose App" : applicationDisplayName
    }

    private func toggleVisibility(_ id: UUID) {
        mutations.perform("Toggle Layer Visibility") {
            if id == LayerTree.finderBackgroundID {
                document.finderBackgroundVisible.toggle()
            } else if let index = document.items.firstIndex(where: { $0.id == id }) {
                document.items[index].isVisible.toggle()
            } else {
                try? document.layerTree.updateGroup(id) { $0.isVisible.toggle() }
            }
        }
    }

    /// Applies a resolved drop as one undoable structural change.
    private func moveLayers(_ ids: [UUID], to point: InsertionPoint) {
        var tree = document.layerTree
        do {
            try tree.move(ids, to: point, roles: document.layerRoles)
        } catch {
            NSSound.beep()
            return
        }
        mutations.perform(ids.count == 1 ? "Move Layer" : "Move Layers") {
            document.layerTree = tree
        }
    }

    private func contextMenu(for id: UUID) -> [LayerMenuEntry] {
        guard let item = document.items.first(where: { $0.id == id }) else { return [] }
        return [
            LayerMenuEntry(title: "Cut", isEnabled: item.kind != .application) { onCut(item) },
            LayerMenuEntry(title: "Copy") { onCopy(item) },
            LayerMenuEntry(title: "Paste", isEnabled: canPasteItems()) { onPaste() },
            LayerMenuEntry(title: ""),
            LayerMenuEntry(title: "Duplicate", isEnabled: item.kind != .application) { onDuplicate(item) },
            LayerMenuEntry(title: "Delete", isEnabled: item.kind != .application) { onDelete(item) }
        ]
    }

    /// What the background layer shows, for its row in the layers list.
    private var finderBackgroundLayerName: String {
        guard let paint = document.finderBackgroundFills.renderablePaints.last else { return "Empty" }
        switch paint.content {
        case .solid: return "Color"
        case .gradient: return "Gradient"
        case .image: return "Image"
        case .generated(let generated):
            switch generated.generator {
            case .finderTemplate: return (generated.templateStyle ?? document.style).displayName
            case .gradientPreset:
                return ArtboardGradient.preset(id: generated.gradientPresetID ?? ArtboardGradient.defaultID).name
            case .webPage: return "Web"
            default: return "Generated"
            }
        default: return "Custom"
        }
    }
}
