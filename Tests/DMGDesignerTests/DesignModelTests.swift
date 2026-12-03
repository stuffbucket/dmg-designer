import SwiftUI
import XCTest
@testable import DMGDesigner

final class DesignModelTests: XCTestCase {
    func testTemplatesHaveUniqueIdentifiers() {
        let ids = TemplateCatalog.templates.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testTemplatesHaveInstallPairs() {
        for template in TemplateCatalog.templates {
            XCTAssertGreaterThanOrEqual(template.items.count, 2)
            XCTAssertTrue(template.items.contains { $0.kind == .application })
            XCTAssertTrue(template.items.contains { $0.kind == .applicationsLink })
        }
    }

    func testMissingApplicationLayerUsesExplicitPlaceholder() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let item = try XCTUnwrap(document.items.first(where: { $0.kind == .application }))
        XCTAssertEqual(item.label, "Choose Application")
        XCTAssertNil(item.sourcePath)
        XCTAssertTrue(item.labelTextColorIsAutomatic)
    }

    func testApplicationSelectionReplacesPlaceholderNameAndSource() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        document.sourceAppPath = "/Applications/Example.app"
        document.synchronizeApplicationItem()

        let item = try XCTUnwrap(document.items.first(where: { $0.kind == .application }))
        XCTAssertEqual(item.label, "Example")
        XCTAssertEqual(item.sourcePath, "/Applications/Example.app")
    }

    func testContrastRatioUsesWCAGRelativeLuminance() {
        XCTAssertEqual(
            AccessibleContrast.contrastRatio(foregroundHex: "000000", backgroundHex: "FFFFFF"),
            21,
            accuracy: 0.001
        )
        XCTAssertEqual(
            AccessibleContrast.contrastRatio(foregroundHex: "777777", backgroundHex: "FFFFFF"),
            4.478,
            accuracy: 0.01
        )
    }

    func testAutomaticContrastChoosesNearestLightOrDarkForeground() {
        let onWhite = AccessibleContrast.foregroundHex(backgroundHex: "FFFFFF")
        let onBlack = AccessibleContrast.foregroundHex(backgroundHex: "000000")
        XCTAssertEqual(onWhite, AccessibleContrast.darkForegroundHex)
        XCTAssertEqual(onBlack, AccessibleContrast.lightForegroundHex)
        XCTAssertGreaterThanOrEqual(AccessibleContrast.contrastRatio(foregroundHex: onWhite, backgroundHex: "FFFFFF"), 4)
        XCTAssertGreaterThanOrEqual(AccessibleContrast.contrastRatio(foregroundHex: onBlack, backgroundHex: "000000"), 4)
    }

    func testContrastPreservesPassingPreferredColorAndReplacesFailingColor() {
        XCTAssertEqual(
            AccessibleContrast.foregroundHex(backgroundHex: "FFFFFF", preferredHex: "595959"),
            "595959"
        )
        XCTAssertNotEqual(
            AccessibleContrast.foregroundHex(backgroundHex: "FFFFFF", preferredHex: "F8F8F8"),
            "F8F8F8"
        )
    }

    func testConfigurationRoundTrips() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        document.projectName = "Nightly Installer"
        document.items[0].isVisible = false
        document.items[0].blendMode = .multiply
        document.items[0].isAspectRatioLocked = true
        document.items[0].labelTextHex = "ABCDEF"
        document.items[0].labelTextColorIsAutomatic = false
        document.outputFilename = "Nightly Build.dmg"
        document.diskImageFormat = .compressedReadOnly
        document.diskImageCompression = .lzfse
        document.diskFilesystem = .hfsPlus
        document.outputLocationPath = "/tmp/releases"
        document.volumeIconTreatment = .custom
        document.customVolumeIconPath = "/tmp/VolumeIcon.icns"
        document.estimatedImageSizeBytes = 42_000_000
        document.finderBackgroundFills = PaintStack([.generated(.gradientPreset(id: "ocean"))])
        document.workspaceArtboardFills = PaintStack([.generated(.webPage(url: "https://example.com/workspace"))])
        document.workspaceArtboardAppearance = .dark
        document.workspaceGridVisible = true

        let data = try JSONEncoder().encode(document.configuration)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["windowChromePreset"])
        let removedKeys = [
            "arrowStyle", "arrowColorHex", "arrowWidth", "arrowX", "arrowY", "arrowCanvasWidth", "arrowCanvasHeight",
            "arrowVisible", "arrowOpacity", "arrowBlendMode", "showGrain", "backgroundAssetPath", "backgroundScaleMode",
            "artboardSource", "artboardColorHex", "artboardGradientID", "webBackgroundURL",
            "workspaceArtboardSource", "workspaceArtboardColorHex", "workspaceArtboardGradientID",
            "workspaceArtboardAssetPath", "workspaceArtboardScaleMode", "workspaceArtboardWebURL",
        ]
        for key in removedKeys { XCTAssertNil(object[key], key) }
        let encodedItemsForRemovedKeys = try XCTUnwrap(object["items"] as? [[String: Any]])
        XCTAssertTrue(encodedItemsForRemovedKeys.allSatisfy { $0["labelBackdrop"] == nil })
        let encodedItems = try XCTUnwrap(object["items"] as? [[String: Any]])
        XCTAssertTrue(encodedItems.allSatisfy { $0["zIndex"] == nil })

        let decoded = try DesignConfiguration.decode(from: data)
        XCTAssertEqual(decoded, document.configuration)
        XCTAssertEqual(decoded.schemaVersion, DesignSchema.currentVersion)
        XCTAssertEqual(decoded.schemaVersion, 7)
        XCTAssertEqual(decoded.projectName, "Nightly Installer")
        XCTAssertEqual(decoded.volumeName, document.volumeName)
        XCTAssertEqual(decoded.items, document.items)
        XCTAssertFalse(decoded.items[0].labelTextColorIsAutomatic)
        XCTAssertFalse(decoded.items[0].isVisible)
        XCTAssertEqual(decoded.items[0].blendMode, .multiply)
        XCTAssertTrue(decoded.items[0].isAspectRatioLocked)
        XCTAssertEqual(decoded.outputFilename, "Nightly Build.dmg")
        XCTAssertEqual(decoded.diskImageCompression, .lzfse)
        XCTAssertEqual(decoded.diskFilesystem, .hfsPlus)
        XCTAssertEqual(decoded.outputLocationPath, "/tmp/releases")
        XCTAssertEqual(decoded.volumeIconTreatment, .custom)
        XCTAssertEqual(decoded.customVolumeIconPath, "/tmp/VolumeIcon.icns")
        XCTAssertEqual(decoded.estimatedImageSizeBytes, 42_000_000)
        XCTAssertEqual(decoded.finderBackgroundFills.paints.map(\.content), [.generated(.gradientPreset(id: "ocean"))])
        XCTAssertEqual(
            decoded.workspaceArtboardFills?.paints.map(\.content),
            [.generated(.webPage(url: "https://example.com/workspace"))]
        )
        XCTAssertEqual(decoded.workspaceArtboardAppearance, .dark)
        XCTAssertEqual(decoded.workspaceGridVisible, true)
    }

    func testDefaultStrokeUsesStableItemDerivedPaintIDWithoutPersisting() throws {
        let itemID = try XCTUnwrap(UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
        let otherID = try XCTUnwrap(UUID(uuidString: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE"))
        let item = CanvasItem(
            id: itemID,
            kind: .shape,
            label: "Shape",
            x: 10,
            y: 20,
            geometry: .rectangle(cornerRadius: 0)
        )

        let first = item.defaultStroke
        let second = item.defaultStroke

        XCTAssertEqual(first, second)
        XCTAssertEqual(
            first.paints.paints.map(\.id),
            [PaintIdentity.derivedID(from: itemID, component: "stroke.0")]
        )
        XCTAssertEqual(first.paints.topSolidColor?.hex, "1F2024")
        XCTAssertEqual(first.weight, 2)
        XCTAssertEqual(first.join, .round)
        XCTAssertNotEqual(
            first.paints.paints.first?.id,
            CanvasItem.defaultStroke(for: otherID).paints.paints.first?.id
        )
        XCTAssertNil(item.stroke)
    }

    func testAspectRatioLockDefaultsOffWhenKeyIsMissing() throws {
        let item = CanvasItem(kind: .shape, label: "Shape", x: 10, y: 20, isAspectRatioLocked: true)
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any]
        )
        object.removeValue(forKey: "isAspectRatioLocked")
        let data = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(CanvasItem.self, from: data)

        XCTAssertFalse(decoded.isAspectRatioLocked)
    }

    func testOlderSchemaFailsClearlyInsteadOfMigrating() throws {
        let source = DesignDocument(template: TemplateCatalog.templates[0])
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(source.configuration)) as? [String: Any]
        )
        // A schema-5 shaped design: document-wide arrow fields and no layer tree or paint stacks.
        object["schemaVersion"] = 5
        ["layerTree", "finderBackgroundFills", "workspaceArtboardFills"].forEach { object.removeValue(forKey: $0) }
        object["arrowStyle"] = "curved"
        object["arrowX"] = 330
        let data = try JSONSerialization.data(withJSONObject: object)

        XCTAssertThrowsError(try DesignConfiguration.decode(from: data)) { error in
            XCTAssertEqual(
                error as? DesignSchema.CompatibilityError,
                .olderSchema(found: 5, supported: DesignSchema.currentVersion)
            )
            XCTAssertTrue(error.localizedDescription.contains("older version"))
        }

        var older = source.configuration
        older.schemaVersion = 5
        let document = DesignDocument(template: TemplateCatalog.templates[1])
        let before = document.configuration
        XCTAssertEqual(document.restore(older), .olderSchema(found: 5, supported: DesignSchema.currentVersion))
        XCTAssertEqual(document.configuration, before)
        XCTAssertThrowsError(try document.restoreOrThrow(older))
    }

    func testRetiredTemplateStyleFailsClearlyInsteadOfRemapping() throws {
        let source = DesignDocument(template: TemplateCatalog.templates[0])
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(source.configuration)) as? [String: Any]
        )
        object["style"] = "blueprint"
        let data = try JSONSerialization.data(withJSONObject: object)

        XCTAssertThrowsError(try DesignConfiguration.decode(from: data)) { error in
            XCTAssertEqual(error as? DesignSchema.CompatibilityError, .unknownTemplateStyle("blueprint"))
            XCTAssertTrue(error.localizedDescription.contains("no longer includes"))
        }
    }

    func testPaperTemplateUsesCleanBackgroundAndSoftAutomaticText() throws {
        let paper = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "paper" })
        XCTAssertEqual(paper.style, .paper)
        XCTAssertEqual(paper.finderBackgroundFills.paints.count, 1, "Paper has no grain overlay")
        XCTAssertEqual(
            FinderBackgroundContrast.approximateHex(
                fills: paper.finderBackgroundFills, style: paper.style, x: 330, y: 344, width: 660, height: 400
            ),
            "F5F5F6"
        )
        let heading = try XCTUnwrap(paper.items.first { $0.templateRole == .heading })
        XCTAssertTrue(heading.labelTextColorIsAutomatic)
        guard case .solid(let solid) = try XCTUnwrap(heading.fills?.paints.first).content,
              case .automaticContrast(let automatic) = solid.color else {
            return XCTFail("Paper text should stay automatic")
        }
        XCTAssertEqual(automatic.darkColor.hex, "6E6E73")
        XCTAssertEqual(automatic.resolved(against: PaintColor(red: 0xF5, green: 0xF5, blue: 0xF6)).hex, "6E6E73")
        XCTAssertEqual(automatic.resolved(against: PaintColor(red: 0x14, green: 0x08, blue: 0x38)).hex, "FFFFFF")
    }

    func testPhotoTemplatesUseBundledImagesAsTheFinderBackground() throws {
        for (id, photo) in [("desk", TemplateBackgroundImages.desk), ("light-trails", TemplateBackgroundImages.lightStreaks)] {
            let filename = photo.filename
            let template = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == id })
            let images = template.finderBackgroundFills.paints.compactMap { paint -> ImageAssetPaint? in
                guard case .image(let image) = paint.content else { return nil }
                return image
            }
            let image = try XCTUnwrap(images.first, "\(id) paints its photo")
            XCTAssertEqual(images.count, 1)
            XCTAssertEqual(image.scaleMode, .fill)
            XCTAssertEqual(image.asset.fileURL.lastPathComponent, filename)
            XCTAssertTrue(FileManager.default.fileExists(atPath: image.asset.path), "\(filename) is bundled")
            XCTAssertEqual(template.photoCredit, photo.credit, "\(id) credits its photographer")
            XCTAssertEqual(String(template.photoCredit?.attributedText.characters ?? []), photo.credit.text)
        }
        XCTAssertEqual(TemplateBackgroundImages.desk.credit.text, "Photo by Abdul Artega on Unsplash")
        XCTAssertEqual(TemplateBackgroundImages.lightStreaks.credit.text, "Photo by Logan Voss on Unsplash")
        XCTAssertTrue(TemplateCatalog.templates.filter { $0.id != "desk" && $0.id != "light-trails" }.allSatisfy { $0.photoCredit == nil })
        XCTAssertEqual(TemplateCatalog.templates.last?.id, "minimal", "Blank Design starts from the last template")
    }

    func testLightTrailsPlatesFollowTemplateSwitches() throws {
        let lightTrails = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "light-trails" })
        let minimal = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "minimal" })
        let document = DesignDocument(template: minimal)
        XCTAssertFalse(document.items.contains(where: \.hasLabelPlate))

        document.applyTemplate(lightTrails)
        let finderItems = document.items.filter { !$0.kind.isArtwork }
        XCTAssertEqual(finderItems.count, 2)
        XCTAssertTrue(finderItems.allSatisfy(\.hasLabelPlate), "Light Trails plates both Finder labels")
        XCTAssertEqual(document.finderBackgroundFills, lightTrails.finderBackgroundFills)

        document.applyTemplate(minimal)
        XCTAssertFalse(document.items.contains(where: \.hasLabelPlate))
    }

    func testSwitchingTemplatesAdoptsAutomaticTextPaletteButKeepsPickedColors() throws {
        let paper = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "paper" })
        let minimal = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "minimal" })
        let document = DesignDocument(template: minimal)

        document.applyTemplate(paper)
        let instruction = try XCTUnwrap(document.items.first { $0.templateRole == .installInstruction })
        XCTAssertEqual(
            instruction.fills?.paints.first?.content,
            paper.items.first { $0.templateRole == .installInstruction }?.fills?.paints.first?.content
        )

        let index = try XCTUnwrap(document.items.firstIndex { $0.templateRole == .installInstruction })
        document.items[index].fills = .solid(hex: "FF0000")
        document.applyTemplate(minimal)
        let kept = try XCTUnwrap(document.items.first { $0.templateRole == .installInstruction })
        XCTAssertEqual(kept.fills?.paints.first?.content, PaintStack.solid(hex: "FF0000").paints.first?.content)
    }

    func testSwitchingFromLightTrailsToDeskRecolorsTheWhiteTemplateText() throws {
        let lightTrails = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "light-trails" })
        let desk = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "desk" })
        let document = DesignDocument(template: lightTrails)

        document.applyTemplate(desk)
        for role in [LayerTemplateRole.heading, .installInstruction] {
            let item = try XCTUnwrap(document.items.first { $0.templateRole == role })
            let expected = try XCTUnwrap(desk.items.first { $0.templateRole == role })
            XCTAssertEqual(item.fills?.paints.map(\.content), expected.fills?.paints.map(\.content), "\(role) takes Desk's dark text")
        }
    }

    func testSchemaGuardAcceptsOnlyCurrentVersion() {
        XCTAssertNoThrow(try DesignSchema.checkCompatibility(DesignSchema.currentVersion))
        for version in [1, 5] {
            XCTAssertThrowsError(try DesignSchema.checkCompatibility(version)) { error in
                XCTAssertEqual(
                    error as? DesignSchema.CompatibilityError,
                    .olderSchema(found: version, supported: DesignSchema.currentVersion)
                )
            }
        }
        XCTAssertThrowsError(try DesignSchema.checkCompatibility(DesignSchema.currentVersion + 1))
        XCTAssertThrowsError(try DesignSchema.checkCompatibility(0))
    }

    func testWorkspaceArtboardDoesNotChangeFinderBackgroundConfiguration() {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let finderFills = document.finderBackgroundFills
        let workspace = PaintStack([.solid(hex: "ABCDEF")])

        document.workspaceArtboardFills = workspace

        XCTAssertEqual(document.finderBackgroundFills, finderFills)
        XCTAssertEqual(document.configuration.finderBackgroundFills, finderFills)
        XCTAssertEqual(document.configuration.workspaceArtboardFills, workspace)
    }

    func testFinderBackgroundOpacityRoundTrips() throws {
        let source = DesignDocument(template: TemplateCatalog.templates[0])
        source.finderBackgroundOpacity = 0.35
        let data = try JSONEncoder().encode(source.configuration)
        let decoded = try DesignConfiguration.decode(from: data)
        let restored = DesignDocument(template: TemplateCatalog.templates[1])
        XCTAssertNil(restored.restore(decoded))

        XCTAssertEqual(decoded.backgroundOpacity, 0.35)
        XCTAssertEqual(restored.finderBackgroundOpacity, 0.35)
    }

    func testWorkspaceWebURLNormalization() {
        XCTAssertEqual(WorkspaceWebURL.normalize("  "), "")
        XCTAssertEqual(WorkspaceWebURL.normalize(" example.com/path \n"), "https://example.com/path")
        XCTAssertEqual(WorkspaceWebURL.normalize("https://example.com"), "https://example.com")
        XCTAssertEqual(WorkspaceWebURL.normalize("HTTP://example.com"), "HTTP://example.com")
        XCTAssertEqual(WorkspaceWebURL.normalize("file:/tmp/workspace.html"), "file:/tmp/workspace.html")
        XCTAssertEqual(WorkspaceWebURL.normalize("custom+preview:canvas"), "custom+preview:canvas")
        XCTAssertEqual(WorkspaceWebURL.normalize("1invalid:value"), "https://1invalid:value")
    }

    func testWorkspaceGridDefaultsOffAndRestoresPersistedValue() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        XCTAssertFalse(document.workspaceGridVisible)

        document.workspaceGridVisible = true
        let data = try JSONEncoder().encode(document.configuration)
        let decoded = try JSONDecoder().decode(DesignConfiguration.self, from: data)
        let restored = DesignDocument(template: TemplateCatalog.templates[1])
        XCTAssertNil(restored.restore(decoded))

        XCTAssertTrue(restored.workspaceGridVisible)
    }

    func testSwitchingTemplatePreservesProjectName() {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        document.projectName = "Release Candidate"

        document.applyTemplate(TemplateCatalog.templates[1])

        XCTAssertEqual(document.projectName, "Release Candidate")
        XCTAssertEqual(document.name, TemplateCatalog.templates[1].name)
        XCTAssertTrue(document.isEdited)
    }

    func testSwitchingTemplatesKeepsExactlyOneArrow() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let arrowID = try XCTUnwrap(installArrows(in: document.items).first?.id)

        for template in TemplateCatalog.templates + [TemplateCatalog.templates[1]] {
            document.applyTemplate(template)
            let arrows = installArrows(in: document.items)
            XCTAssertEqual(arrows.count, 1, template.id)
            XCTAssertEqual(arrows.first?.id, arrowID, template.id)
            let templateArrow = try XCTUnwrap(installArrows(in: template.items).first)
            XCTAssertEqual(arrows.first?.x, templateArrow.x)
            XCTAssertEqual(arrows.first?.geometry, templateArrow.geometry)
            XCTAssertEqual(arrows.first?.stroke, templateArrow.stroke)
            XCTAssertEqual(document.finderBackgroundFills, template.finderBackgroundFills)
            XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles), template.id)
        }
        XCTAssertEqual(document.items.filter { $0.templateRole == .installInstruction }.count, 1)
        XCTAssertEqual(document.items.filter { $0.kind == .application }.count, 1)
    }

    func testApplicationSourceAndIconPrerequisitesAreDistinct() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        XCTAssertTrue(document.exportPrerequisiteIssues.contains("Select an application bundle."))
        XCTAssertTrue(document.exportPrerequisiteIssues.contains("Choose a custom application icon or select an app bundle with a readable icon."))

        let iconURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("png")
        defer { try? FileManager.default.removeItem(at: iconURL) }
        try Data("icon".utf8).write(to: iconURL)
        let applicationIndex = try XCTUnwrap(document.items.firstIndex(where: { $0.kind == .application }))
        document.items[applicationIndex].customIconPath = iconURL.path

        XCTAssertTrue(document.exportPrerequisiteIssues.contains("Select an application bundle."))
        XCTAssertFalse(document.exportPrerequisiteIssues.contains("Choose a custom application icon or select an app bundle with a readable icon."))
    }

    func testDiskImageStatusTracksValidApplicationSource() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        XCTAssertEqual(document.diskImageStatus, .needsApplication)
        document.sourceAppPath = "/missing/Example.app"
        XCTAssertEqual(document.diskImageStatus, .needsApplication)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let contents = root.appendingPathComponent("Example.app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>test.example</string></dict></plist>".utf8)
            .write(to: contents.appendingPathComponent("Info.plist"))
        document.sourceAppPath = contents.deletingLastPathComponent().path
        XCTAssertEqual(document.diskImageStatus, .needsApplication)

        let applicationIndex = try XCTUnwrap(document.items.firstIndex(where: { $0.kind == .application }))
        let iconURL = root.appendingPathComponent("icon.png")
        try Data("icon".utf8).write(to: iconURL)
        document.items[applicationIndex].customIconPath = iconURL.path
        // A custom application icon satisfies the icon prerequisite but the builder still cannot apply
        // per-item Finder icons, so it remains the only blocking issue.
        XCTAssertTrue(document.hasReadableApplicationIcon)
        XCTAssertEqual(
            document.exportPrerequisiteIssues,
            ["Remove custom Finder item icons; the current builder cannot apply them safely."]
        )
        document.items[applicationIndex].customIconPath = nil
        document.items[applicationIndex].sourcePath = nil
        XCTAssertEqual(document.diskImageStatus, .needsApplication)
    }

    func testEveryTemplateProvidesItsTextAsEditableLayers() throws {
        for template in TemplateCatalog.templates {
            let instructions = template.items.filter { $0.templateRole == .installInstruction }
            XCTAssertEqual(instructions.count, 1, template.id)
            let instruction = try XCTUnwrap(instructions.first)
            XCTAssertEqual(instruction.kind, .text, template.id)
            XCTAssertTrue(instruction.isInstallInstruction, template.id)
            for item in template.items where item.templateRole?.isTemplateText == true {
                XCTAssertEqual(item.kind, .text, template.id)
                XCTAssertFalse(item.label.isEmpty, template.id)
                XCTAssertGreaterThan(item.width, 0, template.id)
                XCTAssertGreaterThan(item.height, 0, template.id)
                XCTAssertTrue(template.layerTree.leavesBackToFront.contains(.layer(item.id)), template.id)
            }
        }
        let paper = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "paper" })
        XCTAssertEqual(paper.items.first { $0.templateRole == .heading }?.label, paper.volumeName)
        let editorial = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "editorial" })
        XCTAssertEqual(editorial.items.first { $0.templateRole == .heading }?.label, editorial.volumeName.uppercased())
    }

    func testSwitchingTemplatesReplacesUneditedTemplateTextWithoutOverlap() throws {
        let glass = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "glass" })
        let aurora = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "aurora" })
        let paper = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "paper" })
        let document = DesignDocument(template: glass)

        document.applyTemplate(aurora)
        var instructions = document.items.filter { $0.templateRole == .installInstruction }
        XCTAssertEqual(instructions.map(\.label), ["MOVE TO APPLICATIONS"])
        XCTAssertEqual(instructions.first?.y, aurora.items.first { $0.templateRole == .installInstruction }?.y)

        document.applyTemplate(paper)
        XCTAssertEqual(document.items.filter { $0.templateRole == .heading }.map(\.label), [document.volumeName])
        XCTAssertEqual(document.items.filter { $0.templateRole == .tagline }.count, 1)

        document.applyTemplate(aurora)
        XCTAssertTrue(document.items.allSatisfy { $0.templateRole != .heading && $0.templateRole != .tagline })
        instructions = document.items.filter { $0.templateRole == .installInstruction }
        XCTAssertEqual(instructions.map(\.label), ["MOVE TO APPLICATIONS"])
        XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles))
    }

    func testSwitchingTemplatesKeepsEditedTemplateText() throws {
        let paper = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "paper" })
        let minimal = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "minimal" })
        let document = DesignDocument(template: paper)
        let headingIndex = try XCTUnwrap(document.items.firstIndex { $0.templateRole == .heading })
        document.items[headingIndex].label = "Welcome"
        let instructionIndex = try XCTUnwrap(document.items.firstIndex { $0.templateRole == .installInstruction })
        document.items[instructionIndex].label = "Install me"

        document.applyTemplate(minimal)

        XCTAssertEqual(document.items.filter { $0.templateRole == .heading }.map(\.label), ["Welcome"])
        XCTAssertEqual(document.items.filter { $0.templateRole == .installInstruction }.map(\.label), ["Install me"])
        XCTAssertTrue(document.items.allSatisfy { $0.templateRole != .tagline })
    }

    func testHeadingFollowsVolumeRenameUntilEdited() throws {
        let editorial = try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "editorial" })
        let document = DesignDocument(template: editorial)
        let headingIndex = try XCTUnwrap(document.items.firstIndex { $0.templateRole == .heading })

        document.volumeName = "Nightly"
        XCTAssertEqual(document.items[headingIndex].label, "NIGHTLY")

        document.items[headingIndex].label = "Custom"
        document.volumeName = "Release"
        XCTAssertEqual(document.items[headingIndex].label, "Custom")
    }

    // MARK: Layer model

    private func installArrows(in items: [CanvasItem]) -> [CanvasItem] {
        items.filter { $0.templateRole == .installArrow }
    }

    private func roles(for items: [CanvasItem]) -> LayerRoleMap {
        LayerRoleMap(uniqueKeysWithValues: items.map { ($0.id, $0.kind.layerRole) })
    }

    func testEveryTemplateHasExactlyOneArrowPathAndValidLayerTree() throws {
        for template in TemplateCatalog.templates {
            let arrows = installArrows(in: template.items)
            XCTAssertEqual(arrows.count, 1, template.id)
            let arrow = try XCTUnwrap(arrows.first)
            XCTAssertEqual(arrow.kind, .path)
            XCTAssertEqual(arrow.label, "Arrow")
            XCTAssertTrue(arrow.isVisible)
            XCTAssertEqual(arrow.geometry?.isClosed, false)
            XCTAssertNil(arrow.fills)
            let stroke = try XCTUnwrap(arrow.stroke)
            XCTAssertEqual(stroke.weight, 2.5)
            XCTAssertEqual(stroke.startTerminal, .round)
            XCTAssertEqual(stroke.endTerminal, .triangle)
            XCTAssertFalse(stroke.paints.isVisuallyEmpty)
            XCTAssertGreaterThan(arrow.width, 8)
            XCTAssertGreaterThan(arrow.height, 8)

            XCTAssertEqual(Set(template.items.map(\.id)).count, template.items.count)
            XCTAssertEqual(template.layerTree.validationIssues(roles: roles(for: template.items)), [], template.id)
            XCTAssertEqual(template.layerTree.leavesBackToFront.first, .finderBackground)
            XCTAssertTrue(template.layerTree.leavesBackToFront.contains(.layer(arrow.id)))
            XCTAssertTrue(template.layerTree.isEffectivelyVisible(arrow.id, isLayerVisible: { _ in true }))
        }
    }

    func testNewDocumentUsesTemplateArrowAndLayerTree() throws {
        for template in TemplateCatalog.templates {
            let document = DesignDocument(template: template)
            let arrows = installArrows(in: document.items)
            XCTAssertEqual(arrows.count, 1, template.id)
            XCTAssertEqual(arrows.first, installArrows(in: template.items).first)
            XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles), template.id)
            XCTAssertEqual(document.layerTree, template.layerTree)
            XCTAssertEqual(document.finderBackgroundFills, template.finderBackgroundFills)
            XCTAssertFalse(document.workspaceArtboardFills.isEmpty)
            XCTAssertEqual(document.selectedItemIDs, document.selectedLayerIDs)
        }
    }

    func testNewDocumentLayerModelIsDeterministicForTemplateItems() throws {
        let template = TemplateCatalog.templates[1]
        let first = DesignDocument(template: template)
        let second = DesignDocument(template: template)
        XCTAssertEqual(first.items, second.items)
        XCTAssertEqual(first.layerTree, second.layerTree)
        XCTAssertEqual(first.finderBackgroundFills, second.finderBackgroundFills)
        XCTAssertEqual(first.workspaceArtboardFills, second.workspaceArtboardFills)

        let panel = try XCTUnwrap(first.items.first(where: { $0.kind == .shape }))
        XCTAssertEqual(panel.fills, PaintStack([.solid(hex: panel.labelBackdropHex, id: PaintIdentity.derivedID(from: panel.id, component: "fill.0"))]))
        let instruction = try XCTUnwrap(first.items.first(where: { $0.isInstallInstruction }))
        XCTAssertEqual(instruction.templateRole, .installInstruction)
        XCTAssertNotNil(instruction.fills)
        for item in first.items where !item.kind.isArtwork {
            XCTAssertNil(item.fills)
        }
        // Explicit template order: instruction in front of the Arrow in front of the panel.
        let arrow = try XCTUnwrap(installArrows(in: first.items).first)
        let order = first.layerTree.layerIDsFrontToBack
        let positions = try [instruction.id, arrow.id, panel.id].map { try XCTUnwrap(order.firstIndex(of: $0)) }
        XCTAssertEqual(positions, positions.sorted())
    }

    func testCurrentSchemaConfigurationRoundTripsLayerModel() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[1])
        document.finderBackgroundFills = PaintStack([.solid(hex: "123456"), .solid(hex: "ABCDEF", opacity: 0.5)])
        document.workspaceArtboardFills = .solid(hex: "222222")
        var shape = try XCTUnwrap(document.items.first(where: { $0.kind == .shape }))
        shape.geometry = .ellipse
        shape.stroke = StrokeSettings.solid(hex: "FF0000", weight: 3, alignment: .outside)
        let shapeIndex = try XCTUnwrap(document.items.firstIndex(where: { $0.id == shape.id }))
        document.items[shapeIndex] = shape
        let arrowID = try XCTUnwrap(installArrows(in: document.items).first?.id)
        let groupID = UUID()
        try document.layerTree.group([arrowID, shape.id], groupID: groupID, name: "Decor", roles: document.layerRoles)
        document.selectedLayerIDs = [groupID, shape.id]

        let data = try JSONEncoder().encode(document.configuration)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, DesignSchema.currentVersion)
        XCTAssertNotNil(object["layerTree"])
        XCTAssertNotNil(object["finderBackgroundFills"])
        XCTAssertNotNil(object["workspaceArtboardFills"])

        let decoded = try DesignConfiguration.decode(from: data)
        XCTAssertEqual(decoded, document.configuration)
        let restored = DesignDocument(template: TemplateCatalog.templates[0])
        XCTAssertNil(restored.restore(decoded))

        XCTAssertEqual(restored.items, document.items)
        XCTAssertEqual(restored.layerTree, document.layerTree)
        XCTAssertEqual(restored.finderBackgroundFills, document.finderBackgroundFills)
        XCTAssertEqual(restored.workspaceArtboardFills, document.workspaceArtboardFills)
        XCTAssertEqual(restored.layerTree.node(withID: groupID)?.group?.children.map(\.id), [arrowID, shape.id])
        XCTAssertEqual(installArrows(in: restored.items).map(\.id), [arrowID])
        XCTAssertEqual(restored.configuration, document.configuration)
        XCTAssertFalse(restored.isEdited)
    }

    @MainActor
    func testProjectPackageSaveAndReopenKeepsOneArrow() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[1])
        document.projectName = "Round Trip"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let packageURL = root.appendingPathComponent("Round Trip.dmgstudio")

        try ProjectBridge.save(document.configuration, to: packageURL)
        let loaded = try ProjectBridge.load(from: packageURL)
        // The package stores the design as untyped JSON, so whole-number paint parameters may come
        // back as integers; compare the canonical encodings rather than the enum cases.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(try encoder.encode(loaded), try encoder.encode(document.configuration))

        let reopened = DesignDocument(template: TemplateCatalog.templates[0])
        try reopened.restoreOrThrow(loaded)
        XCTAssertEqual(reopened.configuration, loaded)
        XCTAssertEqual(reopened.items, document.items)
        XCTAssertEqual(reopened.layerTree, document.layerTree)
        let arrows = installArrows(in: reopened.items)
        XCTAssertEqual(arrows.count, 1)
        XCTAssertEqual(arrows.first?.kind, .path)
        XCTAssertTrue(reopened.layerTree.isValid(roles: reopened.layerRoles))
    }

    @MainActor
    func testProjectPackageStoresFinderIconCenters() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[2])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let packageURL = root.appendingPathComponent("Icons.dmgstudio")

        try ProjectBridge.save(document.configuration, to: packageURL)
        let data = try Data(contentsOf: packageURL.appendingPathComponent("manifest.json"))
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let finder = try XCTUnwrap(manifest["finder"] as? [String: Any])
        let exportedItems = try XCTUnwrap(finder["items"] as? [[String: Any]])

        for item in document.items where item.kind == .application || item.kind == .applicationsLink {
            let exported = try XCTUnwrap(exportedItems.first { $0["id"] as? String == item.id.uuidString })
            let offset = FinderItemLayout.iconCenterOffset(textSize: document.textSize)
            XCTAssertGreaterThan(offset, 0)
            XCTAssertEqual(try XCTUnwrap(exported["x"] as? Double), item.x)
            XCTAssertEqual(try XCTUnwrap(exported["y"] as? Double), item.y - offset, accuracy: 0.001)
        }
    }

    func testFinderItemFillPaintsALabelPlateWithoutAddingALayer() throws {
        let document = DesignDocument(template: try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "minimal" }))
        let index = try XCTUnwrap(document.items.firstIndex { $0.kind == .applicationsLink })
        XCTAssertFalse(document.items[index].hasLabelPlate)
        XCTAssertNil(document.items[index].defaultFills)
        let capabilities = PaintOwner.finderManagedItem.capabilities
        XCTAssertTrue(capabilities.fill.isSupported)
        XCTAssertFalse(capabilities.stroke.isSupported)

        let layerCount = document.layerTree.leavesBackToFront.count
        document.items[index].fills = PaintStack([.solid(hex: "FFFFFF", id: UUID())])
        XCTAssertTrue(document.items[index].hasLabelPlate)
        document.normalizeLayerTree()
        XCTAssertEqual(document.layerTree.leavesBackToFront.count, layerCount)

        document.items[index].fills = .empty
        XCTAssertFalse(document.items[index].hasLabelPlate)
    }

    @MainActor
    func testExportedBackgroundDrawsLabelPlateUnderFinderLabel() throws {
        let document = DesignDocument(template: try XCTUnwrap(TemplateCatalog.templates.first { $0.id == "minimal" }))
        let index = try XCTUnwrap(document.items.firstIndex { $0.kind == .applicationsLink })
        document.items[index].fills = PaintStack([.solid(hex: "FF0000", id: UUID())])
        let item = document.items[index]
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let packageURL = root.appendingPathComponent("Plate.dmgstudio")

        try ProjectBridge.save(document.configuration, to: packageURL)
        let pngURL = packageURL.appendingPathComponent("Assets/Background/Rendered/background.png")
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: pngURL)))
        let scale = Double(bitmap.pixelsWide) / document.canvasWidth

        // The plate is centered on the label, below the icon; export leaves the label text to Finder.
        let iconCenterY = item.y - FinderItemLayout.iconCenterOffset(textSize: document.textSize)
        let labelCenterY = iconCenterY + document.iconSize / 2 + Double(FinderItemLayout.iconLabelSpacing)
            + Double(FinderItemLayout.labelHeight(textSize: document.textSize)) / 2
        let plate = try XCTUnwrap(bitmap.colorAt(x: Int(item.x * scale), y: Int(labelCenterY * scale))?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(plate.redComponent, 0.9)
        XCTAssertLessThan(plate.greenComponent, 0.1)
        let icon = try XCTUnwrap(bitmap.colorAt(x: Int(item.x * scale), y: Int(iconCenterY * scale))?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(icon.greenComponent, 0.5, "export must not draw the Finder icon")
    }

    @MainActor
    private func renderedGalleryPreview(_ template: DesignTemplate, items: [CanvasItem]) throws -> Data {
        let renderer = ImageRenderer(content: FinderWindowPreview(
            style: template.style,
            accentHex: template.accentHex,
            volumeName: template.volumeName,
            canvasWidth: 660,
            canvasHeight: 400,
            items: items,
            layerTree: template.layerTree,
            iconSize: 112,
            textSize: 15,
            showInstruction: true,
            finderBackgroundFills: template.finderBackgroundFills,
            selectedItemIDs: [],
            finderPreviewAppearance: .light
        ))
        return try XCTUnwrap(renderer.nsImage?.tiffRepresentation)
    }

    @MainActor
    func testGalleryPreviewDrawsTemplateArrowThroughLayerTree() throws {
        let template = TemplateCatalog.templates[4]
        var hidden = template.items
        let arrowIndex = try XCTUnwrap(hidden.firstIndex(where: { $0.templateRole == .installArrow }))
        hidden[arrowIndex].isVisible = false
        XCTAssertNotEqual(
            try renderedGalleryPreview(template, items: template.items),
            try renderedGalleryPreview(template, items: hidden)
        )
    }

    @MainActor
    func testExportedBackgroundDrawsArrowAsNormalLayer() throws {
        var configuration = DesignDocument(template: TemplateCatalog.templates[4]).configuration
        let withArrow = try FinderBackgroundRenderer.pngData(for: configuration)
        let arrowIndex = try XCTUnwrap(configuration.items.firstIndex(where: { $0.templateRole == .installArrow }))
        configuration.items[arrowIndex].isVisible = false
        let withoutArrow = try FinderBackgroundRenderer.pngData(for: configuration)
        XCTAssertNotEqual(withArrow, withoutArrow)
    }

    func testRestoreRejectsNewerSchemaWithoutMutatingDocument() throws {
        var newer = DesignDocument(template: TemplateCatalog.templates[1]).configuration
        newer.schemaVersion = DesignSchema.currentVersion + 1
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let before = document.configuration

        XCTAssertEqual(
            document.restore(newer),
            .newerSchema(found: DesignSchema.currentVersion + 1, supported: DesignSchema.currentVersion)
        )
        XCTAssertEqual(document.configuration, before)
        XCTAssertThrowsError(try document.restoreOrThrow(newer))
        newer.schemaVersion = 0
        XCTAssertEqual(document.restore(newer), .invalidSchema(0))
    }

    func testCanvasItemOmitsUnsetVectorFields() throws {
        let plain = CanvasItem(kind: .text, label: "Plain", x: 0, y: 0)
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])
        XCTAssertNil(encoded["geometry"])
        XCTAssertNil(encoded["fills"])
    }

    func testImageArtworkPathDoesNotBlockExportAsFinderIconOverride() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let override = "Remove custom Finder item icons; the current builder cannot apply them safely."
        XCTAssertFalse(document.exportPrerequisiteIssues.contains(override))

        document.items.append(CanvasItem(kind: .image, label: "Logo", x: 0, y: 0, customIconPath: "/tmp/logo.png"))
        XCTAssertFalse(document.exportPrerequisiteIssues.contains(override))

        let folderIndex = try XCTUnwrap(document.items.firstIndex(where: { $0.kind == .applicationsLink }))
        document.items[folderIndex].customIconPath = "/tmp/custom.icns"
        XCTAssertTrue(document.exportPrerequisiteIssues.contains(override))
    }

    func testSelectedLayerIDsUnifySelectionShim() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let app = try XCTUnwrap(document.items.first(where: { $0.kind == .application })).id
        let group = UUID()
        document.selectedLayerIDs = [app, group]
        XCTAssertEqual(document.selectedItemIDs, [app])
        XCTAssertEqual(document.selectedItemID, app)

        let arrow = try XCTUnwrap(installArrows(in: document.items).first).id
        document.selectedItemIDs = [arrow]
        XCTAssertEqual(document.selectedLayerIDs, [arrow])
        document.selectedItemID = nil
        XCTAssertTrue(document.selectedLayerIDs.isEmpty)
    }

    @MainActor
    func testDocumentUndoRestoresFillAddAndRedo() {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let undoManager = UndoManager()
        let original = document.finderBackgroundFills
        let snapshot = document.configuration
        let added = Paint.solid(hex: "FF0000")

        document.finderBackgroundFills.addOnTop(added)
        registerDocumentUndo(
            undoManager,
            document: document,
            snapshot: snapshot,
            actionName: "Add Fill"
        )
        XCTAssertEqual(document.finderBackgroundFills.paints.last?.id, added.id)

        undoManager.undo()
        XCTAssertEqual(document.finderBackgroundFills, original)

        undoManager.redo()
        XCTAssertEqual(document.finderBackgroundFills.paints.last?.id, added.id)
    }
}
