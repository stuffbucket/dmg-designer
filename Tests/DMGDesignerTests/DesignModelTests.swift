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
        document.finderBackgroundSource = .gradient
        document.finderBackgroundGradientID = "ocean"
        document.workspaceArtboardSource = .web
        document.workspaceArtboardWebURL = "https://example.com/workspace"
        document.workspaceArtboardAppearance = .dark
        document.workspaceGridVisible = true

        let data = try JSONEncoder().encode(document.configuration)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["windowChromePreset"])
        let decoded = try JSONDecoder().decode(DesignConfiguration.self, from: data)
        XCTAssertEqual(decoded.schemaVersion, DesignSchema.currentVersion)
        XCTAssertEqual(decoded.schemaVersion, 6)
        XCTAssertEqual(decoded.projectName, "Nightly Installer")
        XCTAssertEqual(decoded.volumeName, document.volumeName)
        XCTAssertEqual(decoded.items, document.items)
        XCTAssertFalse(decoded.items[0].labelTextColorIsAutomatic)
        XCTAssertFalse(decoded.items[0].isVisible)
        XCTAssertEqual(decoded.items[0].blendMode, .multiply)
        XCTAssertEqual(decoded.outputFilename, "Nightly Build.dmg")
        XCTAssertEqual(decoded.diskImageCompression, .lzfse)
        XCTAssertEqual(decoded.diskFilesystem, .hfsPlus)
        XCTAssertEqual(decoded.outputLocationPath, "/tmp/releases")
        XCTAssertEqual(decoded.volumeIconTreatment, .custom)
        XCTAssertEqual(decoded.customVolumeIconPath, "/tmp/VolumeIcon.icns")
        XCTAssertEqual(decoded.estimatedImageSizeBytes, 42_000_000)
        XCTAssertEqual(decoded.artboardSource, .gradient)
        XCTAssertEqual(decoded.artboardGradientID, "ocean")
        XCTAssertEqual(decoded.workspaceArtboardSource, .web)
        XCTAssertEqual(decoded.workspaceArtboardWebURL, "https://example.com/workspace")
        XCTAssertEqual(decoded.workspaceArtboardAppearance, .dark)
        XCTAssertEqual(decoded.workspaceGridVisible, true)
    }

    func testLegacyConfigurationRestoresDiskImageDefaults() throws {
        let source = DesignDocument(template: TemplateCatalog.templates[0])
        source.finderBackgroundSource = .color
        source.finderBackgroundColorHex = "123456"
        let encoded = try JSONEncoder().encode(source.configuration)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["schemaVersion"] = 1
        [
            "projectName", "backgroundVisible", "backgroundOpacity", "arrowVisible", "arrowOpacity", "arrowBlendMode",
            "outputFilename", "diskImageFormat", "diskImageCompression", "diskFilesystem",
            "outputLocationPath", "volumeIconTreatment", "customVolumeIconPath", "estimatedImageSizeBytes",
            "workspaceArtboardSource", "workspaceArtboardColorHex", "workspaceArtboardGradientID",
            "workspaceArtboardAssetPath", "workspaceArtboardScaleMode", "workspaceArtboardWebURL",
            "workspaceArtboardAppearance", "workspaceGridVisible"
        ].forEach { object.removeValue(forKey: $0) }
        if var items = object["items"] as? [[String: Any]] {
            for index in items.indices {
                items[index].removeValue(forKey: "isVisible")
                items[index].removeValue(forKey: "blendMode")
                items[index].removeValue(forKey: "labelTextColorIsAutomatic")
            }
            object["items"] = items
        }

        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let legacy = try JSONDecoder().decode(DesignConfiguration.self, from: legacyData)
        let restored = DesignDocument(template: TemplateCatalog.templates[1])
        restored.restore(legacy)

        XCTAssertEqual(restored.projectName, legacy.name)
        XCTAssertTrue(restored.finderBackgroundVisible)
        XCTAssertTrue(restored.arrowVisible)
        XCTAssertTrue(restored.items.allSatisfy { $0.isVisible })
        XCTAssertTrue(restored.items.allSatisfy { $0.blendMode == .normal })
        XCTAssertEqual(restored.outputFilename, DesignDocument.defaultOutputFilename(for: legacy.volumeName))
        XCTAssertEqual(restored.diskImageFormat, .compressedReadOnly)
        XCTAssertEqual(restored.diskImageCompression, .zlib)
        XCTAssertEqual(restored.diskFilesystem, .apfs)
        XCTAssertEqual(restored.volumeIconTreatment, .systemDisk)
        XCTAssertEqual(restored.finderBackgroundSource, .color)
        XCTAssertEqual(restored.finderBackgroundColorHex, "123456")
        XCTAssertEqual(restored.workspaceArtboardSource, .color)
        XCTAssertEqual(restored.workspaceArtboardColorHex, "404040")
        XCTAssertEqual(restored.workspaceArtboardScaleMode, .fill)
        XCTAssertEqual(restored.workspaceArtboardAppearance, .system)
        XCTAssertFalse(restored.workspaceGridVisible)
    }

    func testWorkspaceArtboardDoesNotChangeFinderBackgroundConfiguration() {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let finderSource = document.finderBackgroundSource
        let finderColor = document.finderBackgroundColorHex
        let finderAsset = document.finderBackgroundAssetPath

        document.workspaceArtboardSource = .image
        document.workspaceArtboardColorHex = "ABCDEF"
        document.workspaceArtboardAssetPath = "/tmp/editor-only.svg"
        document.workspaceArtboardScaleMode = .tile

        XCTAssertEqual(document.finderBackgroundSource, finderSource)
        XCTAssertEqual(document.finderBackgroundColorHex, finderColor)
        XCTAssertEqual(document.finderBackgroundAssetPath, finderAsset)
        XCTAssertEqual(document.configuration.artboardSource, finderSource)
        XCTAssertEqual(document.configuration.artboardColorHex, finderColor)
        XCTAssertEqual(document.configuration.backgroundAssetPath, finderAsset)
        XCTAssertEqual(document.configuration.workspaceArtboardAssetPath, "/tmp/editor-only.svg")
    }

    func testLegacyFinderArtworkOpacityRemainsSchemaCompatible() throws {
        let source = DesignDocument(template: TemplateCatalog.templates[0])
        source.finderBackgroundOpacity = 0.35
        let data = try JSONEncoder().encode(source.configuration)
        let decoded = try JSONDecoder().decode(DesignConfiguration.self, from: data)
        let restored = DesignDocument(template: TemplateCatalog.templates[1])
        restored.restore(decoded)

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
        restored.restore(decoded)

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

    // MARK: Schema 6 layer model

    private func legacyObject(from document: DesignDocument, schemaVersion: Int = 5) throws -> [String: Any] {
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(document.configuration)) as? [String: Any]
        )
        object["schemaVersion"] = schemaVersion
        ["layerTree", "finderBackgroundFills", "workspaceArtboardFills"].forEach { object.removeValue(forKey: $0) }
        let arrowID = LegacyDesignMigration.installArrowLayerID.uuidString
        var items = try XCTUnwrap(object["items"] as? [[String: Any]])
        items.removeAll { ($0["id"] as? String) == arrowID }
        for index in items.indices {
            ["geometry", "fills", "stroke", "templateRole"].forEach { items[index].removeValue(forKey: $0) }
        }
        object["items"] = items
        return object
    }

    func testNewDocumentMaterializesInstallArrowAsPathItem() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let arrow = try XCTUnwrap(document.items.first(where: { $0.id == LegacyDesignMigration.installArrowLayerID }))
        XCTAssertEqual(arrow.kind, .path)
        XCTAssertTrue(arrow.kind.isArtwork)
        XCTAssertEqual(arrow.templateRole, .installArrow)
        XCTAssertEqual(arrow.label, LegacyDesignMigration.installArrowLabel)
        XCTAssertEqual(arrow.x, document.arrowX)
        XCTAssertEqual(arrow.y, document.arrowY)
        XCTAssertEqual(arrow.width, document.arrowCanvasWidth)
        XCTAssertEqual(arrow.height, document.arrowCanvasHeight)
        XCTAssertEqual(try XCTUnwrap(arrow.stroke).paints.paints.first?.id, LegacyDesignMigration.installArrowStrokePaintID)
        XCTAssertEqual(arrow.geometry?.isClosed, false)
        XCTAssertNil(arrow.fills)

        XCTAssertEqual(document.items.filter { $0.id == arrow.id }.count, 1)
        XCTAssertTrue(document.layerTree.isValid(roles: document.layerRoles))
        XCTAssertTrue(document.layerTree.contains(arrow.id))
        XCTAssertEqual(document.layerTree.leavesBackToFront.first, .finderBackground)
        XCTAssertFalse(document.finderBackgroundFills.isEmpty)
        XCTAssertFalse(document.workspaceArtboardFills.isEmpty)
        XCTAssertEqual(document.selectedItemIDs, document.selectedLayerIDs)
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
        // Legacy zIndex order: instruction (10) in front of the arrow (0) in front of the panel (-10).
        let order = first.layerTree.layerIDsFrontToBack
        let positions = [instruction.id, LegacyDesignMigration.installArrowLayerID, panel.id].map { order.firstIndex(of: $0) }
        XCTAssertEqual(positions.compactMap { $0 }, positions.compactMap { $0 }.sorted())
        XCTAssertEqual(positions.compactMap { $0 }.count, 3)
    }

    func testSchema6ConfigurationRoundTripsLayerModel() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[1])
        document.finderBackgroundSource = .color
        document.finderBackgroundColorHex = "123456"
        document.finderBackgroundFills = PaintStack([.solid(hex: "123456"), .solid(hex: "ABCDEF", opacity: 0.5)])
        document.workspaceArtboardFills = .solid(hex: "222222")
        var shape = try XCTUnwrap(document.items.first(where: { $0.kind == .shape }))
        shape.geometry = .ellipse
        shape.stroke = StrokeSettings.solid(hex: "FF0000", weight: 3, alignment: .outside)
        let shapeIndex = try XCTUnwrap(document.items.firstIndex(where: { $0.id == shape.id }))
        document.items[shapeIndex] = shape
        let arrowID = LegacyDesignMigration.installArrowLayerID
        let groupID = UUID()
        try document.layerTree.group([arrowID, shape.id], groupID: groupID, name: "Decor", roles: document.layerRoles)
        document.selectedLayerIDs = [groupID, shape.id]

        let data = try JSONEncoder().encode(document.configuration)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, DesignSchema.currentVersion)
        XCTAssertNotNil(object["layerTree"])
        XCTAssertNotNil(object["finderBackgroundFills"])
        XCTAssertNotNil(object["workspaceArtboardFills"])

        let decoded = try JSONDecoder().decode(DesignConfiguration.self, from: data)
        XCTAssertEqual(decoded, document.configuration)
        let restored = DesignDocument(template: TemplateCatalog.templates[0])
        XCTAssertNil(restored.restore(decoded))

        XCTAssertEqual(restored.items, document.items)
        XCTAssertEqual(restored.layerTree, document.layerTree)
        XCTAssertEqual(restored.finderBackgroundFills, document.finderBackgroundFills)
        XCTAssertEqual(restored.workspaceArtboardFills, document.workspaceArtboardFills)
        XCTAssertEqual(restored.layerTree.node(withID: groupID)?.group?.children.map(\.id), [arrowID, shape.id])
        XCTAssertEqual(restored.items.filter { $0.id == arrowID }.count, 1)
        XCTAssertEqual(restored.configuration, document.configuration)
        XCTAssertFalse(restored.isEdited)
    }

    func testSchema5ConfigurationMigratesArrowTreeAndPaintsDeterministically() throws {
        let source = DesignDocument(template: TemplateCatalog.templates[1])
        source.arrowStyle = .elbow
        source.arrowColorHex = "336699"
        source.arrowWidth = 4
        source.arrowOpacity = 0.6
        source.arrowBlendMode = .multiply
        source.arrowX = 300
        source.arrowY = 190
        source.arrowCanvasWidth = 150
        source.arrowCanvasHeight = 40
        source.showGrain = true
        source.finderBackgroundSource = .gradient
        source.finderBackgroundGradientID = "ocean"
        source.workspaceArtboardSource = .web
        source.workspaceArtboardWebURL = "https://example.com/workspace"
        var object = try legacyObject(from: source)
        object["layerTree"] = nil

        let data = try JSONSerialization.data(withJSONObject: object)
        let legacy = try JSONDecoder().decode(DesignConfiguration.self, from: data)
        XCTAssertEqual(legacy.schemaVersion, 5)
        XCTAssertNil(legacy.layerTree)
        XCTAssertNil(legacy.finderBackgroundFills)
        XCTAssertTrue(legacy.items.allSatisfy { $0.geometry == nil && $0.fills == nil && $0.stroke == nil && $0.templateRole == nil })

        let first = DesignDocument(template: TemplateCatalog.templates[0])
        let second = DesignDocument(template: TemplateCatalog.templates[2])
        XCTAssertNil(first.restore(legacy))
        XCTAssertNil(second.restore(legacy))

        let arrow = try XCTUnwrap(first.items.first(where: { $0.id == LegacyDesignMigration.installArrowLayerID }))
        let expected = LegacyDesignMigration.migrateArrow(from: legacy)
        XCTAssertEqual(arrow.kind, .path)
        XCTAssertEqual(arrow.geometry, expected.geometry)
        XCTAssertEqual(arrow.stroke, expected.stroke)
        XCTAssertEqual(arrow.opacity, 0.6)
        XCTAssertEqual(arrow.blendMode, .multiply)
        XCTAssertEqual(arrow.x, 300)
        XCTAssertEqual(arrow.width, 150)
        XCTAssertEqual(arrow.templateRole, .installArrow)

        XCTAssertTrue(first.layerTree.isValid(roles: first.layerRoles))
        XCTAssertEqual(first.layerTree, LegacyDesignMigration.layerTree(items: first.items))
        XCTAssertEqual(
            first.finderBackgroundFills.paints.map(\.content),
            [.generated(.gradientPreset(id: "ocean")), .generated(.grain())]
        )
        XCTAssertEqual(first.finderBackgroundFills.paints.last?.opacity, 0.15)
        XCTAssertEqual(first.workspaceArtboardFills.paints.map(\.content), [.generated(.webPage(url: "https://example.com/workspace"))])
        XCTAssertNotNil(first.items.first(where: { $0.kind == .shape })?.fills)

        XCTAssertEqual(first.items, second.items)
        XCTAssertEqual(first.layerTree, second.layerTree)
        XCTAssertEqual(first.finderBackgroundFills, second.finderBackgroundFills)
        XCTAssertEqual(first.workspaceArtboardFills, second.workspaceArtboardFills)

        // Saving migrated output as schema 6 and loading again changes nothing.
        let migrated = first.configuration
        XCTAssertEqual(migrated.schemaVersion, DesignSchema.currentVersion)
        let third = DesignDocument(template: TemplateCatalog.templates[3])
        XCTAssertNil(third.restore(migrated))
        XCTAssertEqual(third.configuration, migrated)
    }

    func testMigrationOrdersLegacyArtworkByZIndex() throws {
        let source = DesignDocument(template: TemplateCatalog.templates[1])
        var object = try legacyObject(from: source)
        var items = try XCTUnwrap(object["items"] as? [[String: Any]])
        let panelIndex = try XCTUnwrap(items.firstIndex(where: { ($0["kind"] as? String) == "shape" }))
        items[panelIndex]["zIndex"] = 50
        object["items"] = items
        let legacy = try JSONDecoder().decode(DesignConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        let restored = DesignDocument(template: TemplateCatalog.templates[0])
        restored.restore(legacy)

        let panel = try XCTUnwrap(restored.items.first(where: { $0.kind == .shape }))
        let order = restored.layerTree.layerIDsFrontToBack
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: panel.id)), try XCTUnwrap(order.firstIndex(of: LegacyDesignMigration.installArrowLayerID)))
        // Finder items always stay in front of artwork.
        let finderCount = restored.items.filter { !$0.kind.isArtwork }.count
        XCTAssertTrue(Set(order.prefix(finderCount)) == Set(restored.items.filter { !$0.kind.isArtwork }.map(\.id)))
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

    func testCanvasItemDecodesLegacyJSONWithoutSchema6Fields() throws {
        let json = Data(#"{"id":"\#(UUID().uuidString)","kind":"shape","label":"Panel","x":1,"y":2}"#.utf8)
        let item = try JSONDecoder().decode(CanvasItem.self, from: json)
        XCTAssertNil(item.geometry)
        XCTAssertNil(item.fills)
        XCTAssertNil(item.stroke)
        XCTAssertNil(item.templateRole)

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

        document.selectedItemIDs = [LegacyDesignMigration.installArrowLayerID]
        XCTAssertEqual(document.selectedLayerIDs, [LegacyDesignMigration.installArrowLayerID])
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
