import XCTest
@testable import DMGDesigner

final class PaintSourceTests: XCTestCase {
    func testFinderSourceCatalogIsCapabilityFilteredAndOrdered() {
        let sources = PaintSourceCatalog.sources(for: PaintOwner.finderBackground.capabilities.fill)

        XCTAssertEqual(sources.first?.source, .templateArtwork)
        XCTAssertEqual(sources.dropFirst().first?.source, .solid)
        XCTAssertEqual(sources.dropFirst(2).first?.source, .customGradient)
        XCTAssertEqual(sources.last?.source, .web)
        XCTAssertTrue(sources.contains { $0.source == .image })
        XCTAssertTrue(sources.contains { $0.source == .grain })

        let shapeCapabilities = PaintOwner.closedShape.capabilities.fill
        let shapeSources = PaintSourceCatalog.sources(for: shapeCapabilities)
        XCTAssertEqual(shapeSources.first?.source, .solid)
        XCTAssertEqual(shapeSources.dropFirst().first?.source, .customGradient)
        XCTAssertTrue(shapeSources.contains { descriptor in
            if case .gradientPreset = descriptor.source { return true }
            return false
        })
        XCTAssertEqual(shapeSources.last?.source, .image)
        XCTAssertFalse(shapeSources.contains { $0.source == .templateArtwork })

        let preset = PaintSourceCatalog.makePaint(
            source: .gradientPreset(ArtboardGradient.defaultID),
            for: shapeCapabilities
        )
        if case .gradient = preset?.content {
            // Owners without generated-preset support receive the same preset as an editable gradient.
        } else {
            XCTFail("Expected an editable gradient preset for a shape")
        }
    }

    func testCatalogCreatesGeneratedSources() throws {
        let capabilities = PaintOwner.finderBackground.capabilities.fill
        let template = try XCTUnwrap(PaintSourceCatalog.makePaint(source: .templateArtwork, for: capabilities))
        let preset = try XCTUnwrap(PaintSourceCatalog.makePaint(source: .gradientPreset("ocean"), for: capabilities))
        let grain = try XCTUnwrap(PaintSourceCatalog.makePaint(source: .grain, for: capabilities))
        let web = try XCTUnwrap(PaintSourceCatalog.makePaint(source: .web, for: capabilities))

        XCTAssertEqual(PaintSourceCatalog.source(for: template.content), .templateArtwork)
        XCTAssertEqual(PaintSourceCatalog.source(for: preset.content), .gradientPreset("ocean"))
        XCTAssertEqual(PaintSourceCatalog.source(for: grain.content), .grain)
        XCTAssertEqual(grain.opacity, 0.15)
        XCTAssertEqual(grain.blendMode, .multiply)
        XCTAssertEqual(PaintSourceCatalog.source(for: web.content), .web)
    }

    func testChangingGradientKindResetsHandlesAndPreservesStops() {
        let first = UUID()
        let second = UUID()
        var gradient = GradientPaint(
            kind: .linear,
            handles: GradientHandles(
                origin: PaintPoint(x: -1, y: 0.2),
                primary: PaintPoint(x: 2, y: 0.7),
                secondary: PaintPoint(x: 0.1, y: 3)
            ),
            stops: [
                PaintGradientStop(id: first, position: 0.2, color: .white),
                PaintGradientStop(id: second, position: 0.8, color: .black),
            ]
        )
        let stops = gradient.stops

        gradient.changeKind(to: .radial)

        XCTAssertEqual(gradient.kind, .radial)
        XCTAssertEqual(gradient.handles, .default(for: .radial))
        XCTAssertEqual(gradient.stops, stops)
    }

    func testImageBaseInvariantRejectsDestructiveStackChanges() {
        let imageID = UUID()
        let overlayID = UUID()
        let capabilities = PaintOwner.imageLayer.capabilities.fill
        var stack = PaintStack([
            .image(ImageAssetPaint(asset: PaintAssetReference(path: "/tmp/image.png")), id: imageID),
            .solid(hex: "FFFFFF", id: overlayID),
        ])
        let original = stack

        XCTAssertFalse(capabilities.mutateStack(&stack) { _ = $0.remove(id: imageID) })
        XCTAssertEqual(stack, original)
        XCTAssertFalse(capabilities.mutateStack(&stack) { $0.move(id: imageID, by: 1) })
        XCTAssertEqual(stack, original)
        XCTAssertFalse(capabilities.mutateStack(&stack) { candidate in
            candidate.update(id: imageID) { $0.content = .solid(SolidPaint(.black)) }
        })
        XCTAssertEqual(stack, original)
    }

    func testMissingImageBaseBlocksExport() {
        let capabilities = PaintOwner.imageLayer.capabilities
        let issues = capabilities.exportBlockingIssues(fill: .solid(hex: "FFFFFF"), fileExists: { _ in true })

        XCTAssertTrue(issues.contains { issue in
            if case .missingBasePaint(.image) = issue.kind { return true }
            return false
        })
    }

    func testGeneratedWebURLsAreNormalized() {
        XCTAssertEqual(GeneratedPaint.webPage(url: " example.com/page ").webURL, "https://example.com/page")
        var paint = GeneratedPaint.webPage(url: "https://old.example")
        paint.setWebURL(" new.example/path ")
        XCTAssertEqual(paint.webURL, "https://new.example/path")
    }

    func testAutomaticColorRestoresLiteralAcrossCoding() throws {
        let literal = PaintColor(hex: "4E7BFB", alpha: 0.4)!
        let automatic = PaintColorBinding.literal(literal).settingAutomatic(true)
        let data = try JSONEncoder().encode(automatic)
        let decoded = try JSONDecoder().decode(PaintColorBinding.self, from: data)

        XCTAssertEqual(decoded.settingAutomatic(false), .literal(literal))
    }
}
