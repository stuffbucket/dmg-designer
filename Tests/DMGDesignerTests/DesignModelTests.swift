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
        XCTAssertEqual(decoded.schemaVersion, 5)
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
        XCTAssertEqual(document.diskImageStatus, .ready)
    }
}
