import AppKit
import CoreGraphics
import XCTest
@testable import DMGDesigner

@MainActor
final class CanvasInteractionControllerTests: XCTestCase {
    func testResizeUsesPreviewScaleAndHalfPixelSnapping() {
        let origin = CanvasItemFrame(x: 100, y: 80, width: 60, height: 40)

        let result = CanvasInteractionController.resizedFrame(
            origin: origin,
            handle: .bottomRight,
            translation: CGSize(width: 21, height: 11),
            scale: 2
        )

        XCTAssertEqual(result.width, 70.5)
        XCTAssertEqual(result.height, 45.5)
        XCTAssertEqual(result.x, 105.5)
        XCTAssertEqual(result.y, 83)
    }

    func testResizeEnforcesMinimumSizeFromDraggedEdge() {
        let origin = CanvasItemFrame(x: 100, y: 80, width: 60, height: 40)

        let result = CanvasInteractionController.resizedFrame(
            origin: origin,
            handle: .topLeft,
            translation: CGSize(width: 100, height: 100),
            scale: 1
        )

        XCTAssertEqual(result.width, 24)
        XCTAssertEqual(result.height, 24)
        XCTAssertEqual(result.x, 118)
        XCTAssertEqual(result.y, 88)
    }

    func testLockedSideResizePreservesRatioAndOppositeAnchor() {
        let origin = CanvasItemFrame(x: 100, y: 80, width: 60, height: 40)

        let result = CanvasInteractionController.resizedFrame(
            origin: origin,
            handle: .right,
            translation: CGSize(width: 20, height: 0),
            scale: 1,
            locksAspectRatio: true
        )

        XCTAssertEqual(result.width / result.height, 1.5, accuracy: 0.0001)
        XCTAssertEqual(result.x, 110)
        XCTAssertEqual(result.y, 80)
        XCTAssertEqual(result.x - result.width / 2, 70, accuracy: 0.0001)
    }

    func testLockedCornerResizeUsesDominantAxisAndPreservesOppositeCorner() {
        let origin = CanvasItemFrame(x: 100, y: 80, width: 60, height: 40)

        let result = CanvasInteractionController.resizedFrame(
            origin: origin,
            handle: .bottomRight,
            translation: CGSize(width: 30, height: 5),
            scale: 1,
            locksAspectRatio: true
        )

        XCTAssertEqual(result.width, 90)
        XCTAssertEqual(result.height, 60)
        XCTAssertEqual(result.x, 115)
        XCTAssertEqual(result.y, 90)
        XCTAssertEqual(result.x - result.width / 2, 70)
        XCTAssertEqual(result.y - result.height / 2, 60)
    }

    func testLockedResizeMinimumPreservesRatio() {
        let origin = CanvasItemFrame(x: 100, y: 80, width: 60, height: 40)

        let result = CanvasInteractionController.resizedFrame(
            origin: origin,
            handle: .topLeft,
            translation: CGSize(width: 100, height: 100),
            scale: 1,
            locksAspectRatio: true
        )

        XCTAssertEqual(result.width, 36)
        XCTAssertEqual(result.height, 24)
        XCTAssertEqual(result.width / result.height, 1.5)
    }

    func testSnapRoundsToHalfPixel() {
        XCTAssertEqual(CanvasInteractionController.snap(12.24), 12)
        XCTAssertEqual(CanvasInteractionController.snap(12.26), 12.5)
    }

    func testArrowKeysNudgeOnePixelAndFiveWithShift() {
        XCTAssertEqual(CanvasNudge.offset(keyCode: 123, modifierFlags: []), CGVector(dx: -1, dy: 0))
        XCTAssertEqual(CanvasNudge.offset(keyCode: 124, modifierFlags: [.numericPad, .function]), CGVector(dx: 1, dy: 0))
        XCTAssertEqual(CanvasNudge.offset(keyCode: 125, modifierFlags: .shift), CGVector(dx: 0, dy: 5))
        XCTAssertEqual(CanvasNudge.offset(keyCode: 126, modifierFlags: [.shift, .function]), CGVector(dx: 0, dy: -5))
        XCTAssertNil(CanvasNudge.offset(keyCode: 123, modifierFlags: .command), "Command-arrows keep their meaning")
        XCTAssertNil(CanvasNudge.offset(keyCode: 124, modifierFlags: [.shift, .option]))
        XCTAssertNil(CanvasNudge.offset(keyCode: 0, modifierFlags: []))
    }

    func testNudgeMovesSelectedItemsAndUndoesAHeldKeyAsOneStep() throws {
        let document = DesignDocument(template: try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "minimal" }))
        let mutations = DocumentMutationCoordinator(document: document)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        mutations.undoManager = undoManager
        let controller = CanvasInteractionController(document: document, mutations: mutations)
        let app = try XCTUnwrap(document.items.first { $0.kind == .application })
        let arrow = try XCTUnwrap(document.items.first { $0.templateRole == .installArrow })
        document.selectedItemIDs = [app.id, arrow.id]

        undoManager.beginUndoGrouping()
        XCTAssertTrue(controller.nudgeSelection(by: CGVector(dx: 5, dy: 0)))
        XCTAssertTrue(controller.nudgeSelection(by: CGVector(dx: 5, dy: 0), isRepeat: true))
        XCTAssertTrue(controller.nudgeSelection(by: CGVector(dx: 0, dy: -1), isRepeat: true))
        undoManager.endUndoGrouping()

        let movedApp = try XCTUnwrap(document.items.first { $0.id == app.id })
        let movedArrow = try XCTUnwrap(document.items.first { $0.id == arrow.id })
        XCTAssertEqual(movedApp.x, app.x + 10)
        XCTAssertEqual(movedApp.y, app.y - 1)
        XCTAssertEqual(movedArrow.x, arrow.x + 10)
        let untouched = try XCTUnwrap(document.items.first { $0.kind == .applicationsLink })
        XCTAssertEqual(untouched.x, TemplateCatalog.templates.last?.items.first { $0.kind == .applicationsLink }?.x)

        undoManager.undo()
        XCTAssertEqual(document.items.first { $0.id == app.id }?.x, app.x, "one undo returns the whole hold")
        XCTAssertEqual(document.items.first { $0.id == app.id }?.y, app.y)
    }

    func testNudgeIgnoresAnEmptySelection() throws {
        let document = DesignDocument(template: try XCTUnwrap(TemplateCatalog.templates.first))
        let controller = CanvasInteractionController(document: document, mutations: DocumentMutationCoordinator(document: document))
        document.selectedLayerIDs = [LayerTree.finderBackgroundID]
        XCTAssertFalse(controller.nudgeSelection(by: CGVector(dx: 1, dy: 0)), "the Finder Background doesn't move")
    }

    func testNudgeStaysWithinDragBoundsButCanReturnFromOutside() {
        let bounds = 20.0...640.0
        XCTAssertEqual(CanvasInteractionController.nudged(638, by: 5, within: bounds), 640)
        XCTAssertEqual(CanvasInteractionController.nudged(640, by: 1, within: bounds), 640)
        XCTAssertEqual(CanvasInteractionController.nudged(700, by: 5, within: bounds), 700, "no further out")
        XCTAssertEqual(CanvasInteractionController.nudged(700, by: -5, within: bounds), 695, "but back inward")
        XCTAssertEqual(CanvasInteractionController.nudged(21, by: -5, within: bounds), 20)
    }
}
