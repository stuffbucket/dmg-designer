import CoreGraphics
import XCTest
@testable import DMGDesigner

final class LayerTreeTests: XCTestCase {
    private let app = UUID()
    private let applications = UUID()
    private let panel = UUID()
    private let text = UUID()
    private var arrow: UUID { LegacyDesignMigration.installArrowLayerID }
    private var contents: UUID { LayerTree.finderContentsID }

    private var items: [CanvasItem] {
        [
            CanvasItem(id: panel, kind: .shape, label: "Panel", x: 0, y: 0, zIndex: -10),
            CanvasItem(id: app, kind: .application, label: "App", x: 0, y: 0),
            CanvasItem(id: applications, kind: .applicationsLink, label: "Applications", x: 0, y: 0),
            CanvasItem(id: text, kind: .text, label: "Text", x: 0, y: 0, zIndex: 10)
        ]
    }

    private func migrated() -> (LayerTree, LayerRoleMap) {
        (LegacyDesignMigration.layerTree(items: items), LegacyDesignMigration.layerRoles(items: items))
    }

    func testLegacyOrderHoistsFinderItemsAndHonorsZIndex() throws {
        let (tree, roles) = migrated()
        XCTAssertEqual(tree.layerIDsFrontToBack, [applications, app, text, arrow, panel])
        XCTAssertEqual(tree.validationIssues(roles: roles), [])
        XCTAssertEqual(tree, LegacyDesignMigration.layerTree(items: items))
        XCTAssertEqual(tree.leavesBackToFront.first, .finderBackground)
        let decoded = try JSONDecoder().decode(LayerTree.self, from: JSONEncoder().encode(tree))
        XCTAssertEqual(decoded, tree)
    }

    func testGroupMoveAndPrune() throws {
        var (tree, roles) = migrated()
        let group = UUID()
        try tree.group([arrow, text], groupID: group, name: "Group", roles: roles)
        XCTAssertEqual(tree.finderContents.children.map(\.id), [applications, app, group, panel])
        XCTAssertEqual(tree.node(withID: group)?.group?.children.map(\.id), [text, arrow])
        XCTAssertEqual(tree.ancestorIDs(of: arrow), [group, contents])
        XCTAssertThrowsError(try tree.group([app], name: "Bad", roles: roles))

        try tree.move([panel], to: InsertionPoint(parentID: group, beforeSiblingID: text), roles: roles)
        XCTAssertEqual(tree.node(withID: group)?.group?.children.map(\.id), [panel, text, arrow])

        try tree.move([panel, text, arrow], to: InsertionPoint(parentID: contents), roles: roles)
        XCTAssertFalse(tree.contains(group))
        XCTAssertEqual(tree.layerIDsFrontToBack, [applications, app, panel, text, arrow])
        XCTAssertThrowsError(try tree.remove([contents]))
    }

    func testDropResolutionRedirectsToLegalDestinations() throws {
        var (tree, roles) = migrated()
        let group = UUID()
        try tree.group([arrow, text], groupID: group, name: "Group", roles: roles)

        XCTAssertEqual(
            tree.resolveDrop(of: [app], proposed: InsertionPoint(parentID: group), roles: roles),
            InsertionPoint(parentID: contents, beforeSiblingID: group)
        )
        XCTAssertEqual(
            tree.resolveDrop(of: [panel], proposed: InsertionPoint(parentID: contents, beforeSiblingID: applications), roles: roles),
            InsertionPoint(parentID: contents, beforeSiblingID: group)
        )
        XCTAssertEqual(
            tree.resolveDrop(of: [text], proposed: InsertionPoint(parentID: nil, beforeSiblingID: LayerTree.finderBackgroundID), roles: roles),
            InsertionPoint(parentID: contents, beforeSiblingID: nil)
        )
        XCTAssertNil(tree.resolveDrop(of: [group], proposed: InsertionPoint(parentID: group), roles: roles))
        XCTAssertNil(tree.resolveDrop(of: [group, app], proposed: InsertionPoint(parentID: contents), roles: roles))
        XCTAssertNil(tree.resolveDrop(of: [LayerTree.finderBackgroundID], proposed: InsertionPoint(parentID: nil), roles: roles))
    }

    func testArrangeStaysWithinLegalBands() throws {
        var (tree, roles) = migrated()
        try tree.arrange([panel], .bringToFront, roles: roles)
        XCTAssertEqual(tree.layerIDsFrontToBack, [applications, app, panel, text, arrow])
        try tree.arrange([panel], .sendBackward, roles: roles)
        XCTAssertEqual(tree.layerIDsFrontToBack, [applications, app, text, panel, arrow])
        try tree.arrange([app], .bringToFront, roles: roles)
        XCTAssertEqual(tree.layerIDsFrontToBack, [app, applications, text, panel, arrow])
    }

    func testNewLayerInsertionAndVisibilityInheritance() throws {
        var (tree, roles) = migrated()
        let newLayer = UUID()
        roles[newLayer] = .artwork
        let point = tree.insertionPointForNewLayer(role: .artwork, selection: [arrow], roles: roles)
        XCTAssertEqual(point, InsertionPoint(parentID: contents, beforeSiblingID: arrow))
        try tree.insert([.layer(newLayer)], at: point, roles: roles)
        XCTAssertEqual(
            tree.insertionPointForNewLayer(role: .artwork, selection: [], roles: roles),
            InsertionPoint(parentID: contents, beforeSiblingID: text)
        )

        let group = UUID()
        try tree.group([panel, arrow], groupID: group, name: "Group", roles: roles)
        try tree.updateGroup(group) { $0.isVisible = false }
        XCTAssertFalse(tree.isEffectivelyVisible(arrow, isLayerVisible: { _ in true }))
        XCTAssertTrue(tree.isEffectivelyVisible(text, isLayerVisible: { _ in true }))
        XCTAssertEqual(try tree.ungroup(group), [arrow, panel])
        XCTAssertTrue(tree.isValid(roles: roles))
    }

    func testNormalizationRepairsCorruptTrees() {
        let corrupt = LayerTree(roots: [
            .layer(text),
            .finderBackground,
            .group(LayerGroup(id: contents, name: "Renamed", children: [
                .layer(panel), .layer(app), .layer(UUID()), .layer(panel), .group(LayerGroup(name: "Empty"))
            ]))
        ])
        let layers: [(id: UUID, role: LayerRole)] = [
            (app, .finderItem), (applications, .finderItem), (panel, .artwork), (text, .artwork)
        ]
        let fixed = corrupt.normalized(layers: layers)
        XCTAssertEqual(fixed.layerIDsFrontToBack, [app, applications, panel, text])
        XCTAssertTrue(fixed.isValid(roles: LayerRoleMap(uniqueKeysWithValues: layers.map { ($0.id, $0.role) })))
        XCTAssertEqual(fixed.finderContents.name, LayerTree.finderContentsName)
        XCTAssertEqual(fixed, fixed.normalized(layers: layers))
    }
}

final class VectorStrokeOutlineTests: XCTestCase {
    private let lineRect = CGRect(x: 0, y: 0, width: 200, height: 40)
    private let line = VectorGeometry.path(VectorPath(nodes: [PathNode(VectorPoint(0, 0.5)), PathNode(VectorPoint(1, 0.5))]))

    func testTriangleMarkerTipLandsOnEndpointWithoutShaftPokingThrough() throws {
        let outline = VectorStrokeOutline(geometry: line, style: StrokeOutlineStyle(weight: 4, endTerminal: .triangle), in: lineRect)
        XCTAssertEqual(outline.bounds.maxX, 200, accuracy: 0.01)
        XCTAssertEqual(outline.bounds.height, StrokeTerminalMetrics.triangleWidth(weight: 4), accuracy: 0.01)
        XCTAssertTrue(outline.outline.contains(CGPoint(x: 199, y: 20)))
        XCTAssertFalse(outline.outline.contains(CGPoint(x: 199, y: 22.5)))
        let direction = try XCTUnwrap(outline.endDirection)
        XCTAssertEqual(direction.dx, 1, accuracy: 1e-9)
    }

    func testEndpointTangentFollowsNonUniformMapping() throws {
        let curve = VectorGeometry.path(VectorPath(nodes: [
            PathNode(VectorPoint(0, 0), outControl: VectorPoint(1, 0)),
            PathNode(VectorPoint(1, 1), inControl: VectorPoint(0.5, 0.5))
        ]))
        let outline = VectorStrokeOutline(
            geometry: curve,
            style: StrokeOutlineStyle(weight: 2, endTerminal: .triangle),
            in: CGRect(x: 0, y: 0, width: 100, height: 10)
        )
        let direction = try XCTUnwrap(outline.endDirection)
        let length = hypot(50.0, 5.0)
        XCTAssertEqual(direction.dx, 50 / length, accuracy: 1e-9)
        XCTAssertEqual(direction.dy, 5 / length, accuracy: 1e-9)
    }

    func testClosedAlignmentsAndHitTesting() {
        let rect = CGRect(x: 10, y: 10, width: 100, height: 100)
        let expectations: [(StrokeAlignment, CGFloat, CGFloat)] = [(.center, 5, 110), (.inside, 10, 100), (.outside, 0, 120)]
        for (alignment, minX, width) in expectations {
            let outline = VectorStrokeOutline(
                geometry: .rectangle(cornerRadius: 0),
                style: StrokeOutlineStyle(weight: 10, alignment: alignment),
                in: rect
            )
            XCTAssertEqual(outline.outline.boundingBoxOfPath.minX, minX, accuracy: 0.01, "\(alignment)")
            XCTAssertEqual(outline.outline.boundingBoxOfPath.width, width, accuracy: 0.01, "\(alignment)")
        }
        let inside = VectorStrokeOutline(
            geometry: .rectangle(cornerRadius: 0),
            style: StrokeOutlineStyle(weight: 10, alignment: .inside),
            in: rect
        )
        XCTAssertTrue(inside.outline.contains(CGPoint(x: 15, y: 50)))
        XCTAssertFalse(inside.outline.contains(CGPoint(x: 60, y: 60)))
        XCTAssertTrue(inside.hitTest(CGPoint(x: 60, y: 60), tolerance: 2, includeFill: true))
        XCTAssertFalse(inside.hitTest(CGPoint(x: 60, y: 60), tolerance: 2, includeFill: false))
    }

    func testEveryTerminalCombinationProducesAnOutline() {
        for start in StrokeTerminal.allCases {
            for end in StrokeTerminal.allCases {
                for weight in [1.0, 4, 20] {
                    let outline = VectorStrokeOutline(
                        geometry: line,
                        style: StrokeOutlineStyle(weight: weight, startTerminal: start, endTerminal: end),
                        in: lineRect
                    )
                    XCTAssertFalse(outline.outline.isEmpty, "\(start) \(end) \(weight)")
                }
            }
        }
    }

    func testPresetsAreContiguousAndTrimmingIsExact() {
        let size = CGSize(width: 180, height: 44)
        let segments = VectorSegmentBuilder.segments(
            for: VectorPathPreset.elbow.path(size: size, weight: 2.5),
            in: CGRect(origin: .zero, size: size)
        )
        XCTAssertEqual(segments.count, 5)
        for index in 1..<segments.count {
            XCTAssertEqual(segments[index].start.x, segments[index - 1].end.x, accuracy: 1e-9)
            XCTAssertEqual(segments[index].start.y, segments[index - 1].end.y, accuracy: 1e-9)
        }
        let trimmed = VectorSegmentBuilder.trimmed([.line(.zero, CGPoint(x: 100, y: 0))], startDistance: 10, endDistance: 30)
        XCTAssertEqual(trimmed.first?.start.x ?? -1, 10, accuracy: 1e-9)
        XCTAssertEqual(trimmed.first?.end.x ?? -1, 70, accuracy: 1e-9)
    }

    func testSwapTerminalsIsIdempotent() {
        let stroke = StrokeSettings.solid(hex: "000000", weight: 2, startTerminal: .round, endTerminal: .diamond, paintID: UUID())
        XCTAssertEqual(stroke.swappingTerminals().startTerminal, .diamond)
        XCTAssertEqual(stroke.swappingTerminals().swappingTerminals(), stroke)
    }
}

final class LegacyDesignMigrationTests: XCTestCase {
    private let legacy = LegacyDesignMigration.LegacyArrow(
        style: .curved,
        colorHex: "1F2024",
        width: 2.5,
        centerX: 330,
        centerY: 214,
        canvasWidth: 180,
        canvasHeight: 44,
        opacity: 0.8,
        blendMode: .multiply
    )

    func testArrowMigrationIsDeterministic() throws {
        let first = LegacyDesignMigration.migrateArrow(legacy)
        XCTAssertEqual(first, LegacyDesignMigration.migrateArrow(legacy))
        XCTAssertEqual(first.id, LegacyDesignMigration.installArrowLayerID)
        XCTAssertEqual(first.templateRole, .installArrow)
        XCTAssertEqual(first.frame, CGRect(x: 240, y: 192, width: 180, height: 44))
        XCTAssertEqual(first.stroke.weight, 2.5)
        XCTAssertEqual(first.stroke.startTerminal, .round)
        XCTAssertEqual(first.stroke.endTerminal, .triangle)
        XCTAssertEqual(first.opacity, 0.8)
        XCTAssertTrue(first.isVisible)
        XCTAssertFalse(first.geometry.isClosed)
        let stroke = try JSONDecoder().decode(StrokeSettings.self, from: JSONEncoder().encode(first.stroke))
        XCTAssertEqual(stroke, first.stroke)
        let geometry = try JSONDecoder().decode(VectorGeometry.self, from: JSONEncoder().encode(first.geometry))
        XCTAssertEqual(geometry, first.geometry)
    }

    func testHiddenAndUndrawnArrowsMigrateHidden() {
        var none = legacy
        none.style = .none
        XCTAssertFalse(LegacyDesignMigration.migrateArrow(none).isVisible)
        var tiny = legacy
        tiny.canvasHeight = 6
        XCTAssertFalse(LegacyDesignMigration.migrateArrow(tiny).isVisible)
    }

    func testSchemaGuard() {
        XCTAssertNoThrow(try DesignSchema.checkCompatibility(5))
        XCTAssertNoThrow(try DesignSchema.checkCompatibility(DesignSchema.currentVersion))
        XCTAssertThrowsError(try DesignSchema.checkCompatibility(DesignSchema.currentVersion + 1))
        XCTAssertThrowsError(try DesignSchema.checkCompatibility(0))
    }
}
