import Foundation
import SwiftUI

/// Shared selection/tool state used by Layers, Canvas and Inspector.
@MainActor
@Observable
final class EditorSelectionState {
    struct TextEditingSession: Equatable {
        let itemID: UUID
        let original: String
        var draft: String
    }

    let document: DesignDocument
    private let mutations: DocumentMutationCoordinator

    var activeTool: CanvasEditorTool = .select
    var resizeHandleItemID: UUID?
    var textEditingSession: TextEditingSession?

    init(document: DesignDocument, mutations: DocumentMutationCoordinator) {
        self.document = document
        self.mutations = mutations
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

    var editingTextItemID: UUID? { textEditingSession?.itemID }
    var editingTextDraft: String { textEditingSession?.draft ?? "" }

    func beginTextEditing(_ id: UUID) {
        guard let item = document.items.first(where: { $0.id == id }), item.kind == .text else { return }
        finishTextEditing()
        activeTool = .select
        resizeHandleItemID = nil
        document.selectedLayerIDs = [id]
        textEditingSession = TextEditingSession(itemID: id, original: item.label, draft: item.label)
    }

    func updateTextDraft(_ draft: String) {
        guard textEditingSession != nil else { return }
        textEditingSession?.draft = draft
    }

    func finishTextEditing() {
        guard let session = textEditingSession else { return }
        textEditingSession = nil
        guard session.draft != session.original,
              let index = document.items.firstIndex(where: { $0.id == session.itemID }) else { return }
        mutations.perform("Edit Text") {
            document.items[index].label = session.draft
        }
    }

    func handleEscape() {
        if textEditingSession != nil {
            finishTextEditing()
            NSApp.keyWindow?.makeFirstResponder(nil)
        } else {
            clear()
        }
    }

    func selectLayer(_ id: UUID, extending: Bool = false) {
        finishTextEditing()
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
        finishTextEditing()
        activeTool = .select
        resizeHandleItemID = nil
        if ids.contains(LayerTree.finderBackgroundID) {
            document.selectedLayerIDs = [LayerTree.finderBackgroundID]
        } else {
            document.selectedLayerIDs = ids
        }
    }

    func activate(_ tool: CanvasEditorTool) {
        finishTextEditing()
        activeTool = tool
        resizeHandleItemID = nil
    }

    func clear() {
        finishTextEditing()
        activeTool = .select
        resizeHandleItemID = nil
        document.selectedLayerIDs.removeAll()
        NSApp.keyWindow?.makeFirstResponder(nil)
    }
}
