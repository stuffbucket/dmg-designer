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
}
