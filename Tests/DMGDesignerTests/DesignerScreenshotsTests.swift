import XCTest
@testable import DMGDesigner

@MainActor
final class DesignerScreenshotsTests: XCTestCase {
    func testScreenshotFilenamesSanitizeProjectName() {
        XCTAssertEqual(
            DesignerScreenshots.filename(for: .finderWindow, projectName: " Release/1: Beta "),
            "Release-1- Beta-finder-window.png"
        )
        XCTAssertEqual(
            DesignerScreenshots.filename(for: .overallScene, projectName: " Release/1: Beta "),
            "Release-1- Beta-scene-1920x1080.png"
        )
    }

    func testScreenshotFilenameUsesFallbackForBlankProjectName() {
        XCTAssertEqual(
            DesignerScreenshots.filename(for: .finderWindow, projectName: "  \n "),
            "DMG Studio-finder-window.png"
        )
    }
}
