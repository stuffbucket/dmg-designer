import Foundation
import SwiftUI

/// Shared selection/tool state used by Layers, Canvas and Inspector.
@MainActor
@Observable
final class EditorSelectionState {
    let document: DesignDocument

    var activeTool: CanvasEditorTool = .select
    var resizeHandleItemID: UUID?

    init(document: DesignDocument) {
        self.document = document
    }

    var selectedLayerIDs: Set<UUID> {
        get { document.selectedLayerIDs }
        set { document.selectedLayerIDs = newValue }
    }

    var selectedItemIDs: Set<UUID> { document.selectedItemIDs }
    var selectedItemID: UUID? { document.selectedItemID }
    var isFinderBackgroundSelected: Bool {
        document.selectedLayerIDs == [LayerTree.finderBackgroundID]
    }

    var selectionCount: Int {
        document.selectedLayerIDs.filter { id in
            id != LayerTree.finderBackgroundID && document.items.contains(where: { $0.id == id })
        }.count
    }

    func selectLayer(_ id: UUID, extending: Bool = false) {
        activeTool = .select
        resizeHandleItemID = nil

        if id == LayerTree.finderBackgroundID {
            document.selectedLayerIDs = [id]
            return
        }

        if extending {
            if document.selectedLayerIDs.contains(id) {
                document.selectedLayerIDs.remove(id)
            } else {
                document.selectedLayerIDs.insert(id)
            }
        } else {
            document.selectedLayerIDs = [id]
        }
    }

    /// A second click on a sole canvas item arms resize handles.
    func selectCanvasItem(_ id: UUID, extending: Bool) {
        let wasSoleSelection = document.selectedItemIDs == [id]
        selectLayer(id, extending: extending)
        resizeHandleItemID = !extending && wasSoleSelection ? id : nil
    }

    func setOutlineSelection(_ ids: Set<UUID>) {
        activeTool = .select
        resizeHandleItemID = nil
        if ids.contains(LayerTree.finderBackgroundID) {
            document.selectedLayerIDs = [LayerTree.finderBackgroundID]
        } else {
            document.selectedLayerIDs = ids
        }
    }

    func activate(_ tool: CanvasEditorTool) {
        activeTool = tool
        resizeHandleItemID = nil
    }

    func clear() {
        activeTool = .select
        resizeHandleItemID = nil
        document.selectedLayerIDs.removeAll()
        NSApp.keyWindow?.makeFirstResponder(nil)
    }
}
