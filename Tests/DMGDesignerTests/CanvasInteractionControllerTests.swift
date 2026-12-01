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

    func testSnapRoundsToHalfPixel() {
        XCTAssertEqual(CanvasInteractionController.snap(12.24), 12)
        XCTAssertEqual(CanvasInteractionController.snap(12.26), 12.5)
    }
}
