import XCTest
@testable import DMGDesigner

@MainActor
final class EditorSelectionStateTests: XCTestCase {
    private func makeState() throws -> (DesignDocument, EditorSelectionState, CanvasItem, UndoManager) {
        let document = DesignDocument(template: TemplateCatalog.templates[1])
        let item = try XCTUnwrap(document.items.first(where: { $0.kind == .text }))
        let undoManager = UndoManager()
        let mutations = DocumentMutationCoordinator(document: document, undoManager: undoManager)
        return (document, EditorSelectionState(document: document, mutations: mutations), item, undoManager)
    }

    func testOnlyTextItemsBeginInlineEditing() throws {
        let (document, selection, text, _) = try makeState()
        let application = try XCTUnwrap(document.items.first(where: { $0.kind == .application }))

        selection.beginTextEditing(application.id)
        XCTAssertNil(selection.textEditingSession)

        selection.beginTextEditing(text.id)
        XCTAssertEqual(selection.editingTextItemID, text.id)
        XCTAssertEqual(selection.editingTextDraft, text.label)
        XCTAssertEqual(document.selectedItemIDs, [text.id])
        XCTAssertNil(selection.resizeHandleItemID)
        XCTAssertEqual(selection.activeTool, .select)
    }

    func testTextDraftCommitsAsOneUndoableMutation() throws {
        let (document, selection, text, undoManager) = try makeState()
        selection.beginTextEditing(text.id)
        selection.updateTextDraft("Edited once")
        selection.updateTextDraft("Edited twice")

        selection.finishTextEditing()

        XCTAssertEqual(document.items.first(where: { $0.id == text.id })?.label, "Edited twice")
        XCTAssertTrue(undoManager.canUndo)
        undoManager.undo()
        XCTAssertEqual(document.items.first(where: { $0.id == text.id })?.label, text.label)
    }

    func testSelectionTransitionFinishesEditingFirst() throws {
        let (document, selection, text, _) = try makeState()
        let other = try XCTUnwrap(document.items.first(where: { $0.id != text.id }))
        selection.beginTextEditing(text.id)
        selection.updateTextDraft("Committed")

        selection.selectLayer(other.id)

        XCTAssertNil(selection.textEditingSession)
        XCTAssertEqual(document.items.first(where: { $0.id == text.id })?.label, "Committed")
        XCTAssertEqual(document.selectedLayerIDs, [other.id])
    }

    func testUnchangedAndRepeatedFinishAreNoOps() throws {
        let (_, selection, text, undoManager) = try makeState()
        selection.beginTextEditing(text.id)

        selection.finishTextEditing()
        selection.finishTextEditing()

        XCTAssertFalse(undoManager.canUndo)
        XCTAssertNil(selection.textEditingSession)
    }
}
