import XCTest
@testable import DMGDesigner

final class InspectorDesignSystemTests: XCTestCase {
    func testRightInspectorMetricsMatchDesignSpecification() {
        XCTAssertEqual(DesignerTokens.inspectorPadding, 12)
        XCTAssertEqual(DesignerTokens.inspectorSectionTitleSize, 11)
        XCTAssertEqual(DesignerTokens.inspectorFieldLabelSize, 9)
        XCTAssertEqual(DesignerTokens.inspectorSectionBoundarySpacing, 16)
        XCTAssertEqual(DesignerTokens.inspectorSectionDividerWidth, 1)
        XCTAssertEqual(DesignerTokens.inspectorFieldValueSize, 11)
        XCTAssertEqual(DesignerTokens.inspectorCompactFieldWidth, 96)
        XCTAssertEqual(DesignerTokens.compactNumericContentMinimumWidth, 8)
        XCTAssertEqual(DesignerTokens.inspectorActionSize, 24)
        XCTAssertEqual(DesignerTokens.inspectorPairSpacing, 12)
    }

    func testBlendCatalogFiltersModesWithoutChangingSharedOrder() {
        let layerSections = BlendModeCatalog.sections(for: LayerBlendMode.self)
        let paintSections = BlendModeCatalog.sections(for: PaintBlendMode.self)

        XCTAssertEqual(layerSections.first, [.normal])
        XCTAssertEqual(paintSections.first, [.normal])
        XCTAssertFalse(layerSections.contains(where: \.isEmpty))
        XCTAssertFalse(paintSections.contains(where: \.isEmpty))
        XCTAssertEqual(
            layerSections.flatMap { $0 }.map(\.rawValue),
            paintSections.flatMap { $0 }.filter { LayerBlendMode(rawValue: $0.rawValue) != nil }.map(\.rawValue)
        )
        XCTAssertEqual(paintSections.last, [.hue, .saturation, .color, .luminosity])
    }

    func testSharedBlendNamesComeFromCanonicalCatalog() {
        for mode in LayerBlendMode.allCases {
            XCTAssertEqual(mode.displayName, BlendModeCatalog.displayName(for: mode.rawValue))
        }
        for mode in PaintBlendMode.allCases {
            XCTAssertEqual(mode.displayName, BlendModeCatalog.displayName(for: mode.rawValue))
        }
    }
}
