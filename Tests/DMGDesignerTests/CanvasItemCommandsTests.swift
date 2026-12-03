import Foundation
import XCTest
@testable import DMGDesigner

@MainActor
final class CanvasItemCommandsTests: XCTestCase {
    func testAddShapeInsertsAndSelectsNilStrokeShape() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let undoManager = UndoManager()
        let mutations = DocumentMutationCoordinator(document: document)
        mutations.updateUndoManager(undoManager)
        let commands = CanvasItemCommands(
            document: document,
            mutations: mutations,
            assets: DesignerAssetStore()
        )
        let originalIDs = Set(document.items.map(\.id))
        let originalCount = document.items.count

        commands.addShape(.rectangle, at: CGPoint(x: 240, y: 160))

        let item = try XCTUnwrap(document.items.first { !originalIDs.contains($0.id) })
        XCTAssertEqual(document.items.count, originalCount + 1)
        XCTAssertEqual(item.kind, .shape)
        XCTAssertEqual(item.geometry, .rectangle(cornerRadius: 0))
        XCTAssertEqual(item.x, 240)
        XCTAssertEqual(item.y, 160)
        XCTAssertEqual(item.width, 180)
        XCTAssertEqual(item.height, 100)
        XCTAssertNil(item.stroke)
        XCTAssertEqual(document.selectedItemIDs, [item.id])
        XCTAssertEqual(document.selectedLayerIDs, [item.id])
        XCTAssertTrue(document.layerTree.contains(item.id))
        XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles))
        let firstFallback = item.defaultStroke
        let secondFallback = item.defaultStroke
        XCTAssertEqual(firstFallback, secondFallback)

        undoManager.undo()

        XCTAssertEqual(document.items.count, originalCount)
        XCTAssertFalse(document.layerTree.contains(item.id))
        XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles))
    }

    func testDuplicateAddsMatchingLayerTreeNodeAndUndoRestoresBoth() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let undoManager = UndoManager()
        let mutations = DocumentMutationCoordinator(document: document)
        mutations.updateUndoManager(undoManager)
        let commands = CanvasItemCommands(
            document: document,
            mutations: mutations,
            assets: DesignerAssetStore()
        )
        let original = try XCTUnwrap(document.items.first(where: { $0.kind == .path }))
        document.selectedItemIDs = [original.id]
        let originalCount = document.items.count

        commands.duplicate(original)

        let duplicateID = try XCTUnwrap(document.selectedItemIDs.first)
        XCTAssertNotEqual(duplicateID, original.id)
        XCTAssertEqual(document.items.count, originalCount + 1)
        XCTAssertTrue(document.layerTree.contains(duplicateID))
        XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles))

        undoManager.undo()

        XCTAssertEqual(document.items.count, originalCount)
        XCTAssertFalse(document.layerTree.contains(duplicateID))
        XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles))
    }

    func testContextDuplicateUsesClickedItemAsInsertionAnchor() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let mutations = DocumentMutationCoordinator(document: document)
        let commands = CanvasItemCommands(
            document: document,
            mutations: mutations,
            assets: DesignerAssetStore()
        )
        let itemsByID = Dictionary(uniqueKeysWithValues: document.items.map { ($0.id, $0) })
        let artworkItems = document.layerTree.nodeIDsInOrder.compactMap { id -> CanvasItem? in
            guard let item = itemsByID[id], item.kind.layerRole == .artwork else { return nil }
            return item
        }
        let selectedItem = try XCTUnwrap(artworkItems.first)
        let clickedItem = try XCTUnwrap(artworkItems.last)
        XCTAssertNotEqual(selectedItem.id, clickedItem.id)
        document.selectedItemIDs = [selectedItem.id]

        commands.duplicate(clickedItem)

        let duplicateID = try XCTUnwrap(document.selectedItemIDs.first)
        let order = document.layerTree.nodeIDsInOrder
        let duplicateIndex = try XCTUnwrap(order.firstIndex(of: duplicateID))
        let clickedIndex = try XCTUnwrap(order.firstIndex(of: clickedItem.id))
        XCTAssertEqual(duplicateIndex + 1, clickedIndex)
        XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles))
    }

    func testDeleteRemovesMatchingLayerTreeNodeAndUndoRestoresBoth() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let undoManager = UndoManager()
        let mutations = DocumentMutationCoordinator(document: document)
        mutations.updateUndoManager(undoManager)
        let commands = CanvasItemCommands(
            document: document,
            mutations: mutations,
            assets: DesignerAssetStore()
        )
        let item = try XCTUnwrap(document.items.first(where: { $0.kind == .path }))

        commands.delete(item)

        XCTAssertFalse(document.items.contains(where: { $0.id == item.id }))
        XCTAssertFalse(document.layerTree.contains(item.id))
        XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles))

        undoManager.undo()

        XCTAssertTrue(document.items.contains(where: { $0.id == item.id }))
        XCTAssertTrue(document.layerTree.contains(item.id))
        XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles))
    }
}
