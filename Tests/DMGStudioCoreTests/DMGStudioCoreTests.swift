import XCTest
@testable import DMGStudioCore

final class DMGStudioCoreTests: XCTestCase {
    func testManifestAndEmbeddedAssetRoundTrip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("background.png")
        try Data("asset".utf8).write(to: source)
        let package = root.appendingPathComponent("Example.dmgstudio", isDirectory: true)
        let manifest = fixtureManifest(
            background: .asset(path: "Assets/Background/background.png"),
            assets: [.init(id: "background", role: .background, path: "Assets/Background/background.png", originalFilename: "background.png")]
        )

        try ProjectArchive.write(manifest, assets: [.init(sourceURL: source, relativePath: "Assets/Background/background.png")], to: package)

        XCTAssertEqual(try ProjectArchive.load(from: package), manifest)
    }

    func testManifestRejectsTraversal() throws {
        let manifest = fixtureManifest(
            background: .asset(path: "../secret.png"),
            assets: [.init(id: "bad", role: .background, path: "../secret.png", originalFilename: "secret.png")]
        )
        XCTAssertThrowsError(try ProjectArchive.validate(manifest, packageURL: URL(fileURLWithPath: "/tmp/Test.dmgstudio")))
    }

    func testBuildArgumentMappings() throws {
        var manifest = fixtureManifest()
        manifest.diskImage.format = .compressedReadOnly
        manifest.diskImage.compression = .zlib
        let compressedPlan = try DMGBuildPlan(manifest: manifest)
        XCTAssertEqual(compressedPlan.filesystemArgument, "APFS")
        XCTAssertEqual(compressedPlan.finalFormatArgument, "UDZO")
        XCTAssertEqual(compressedPlan.imageKeyArguments, ["-imagekey", "zlib-level=9"])

        manifest.diskImage.filesystem = .hfsPlus
        manifest.diskImage.format = .readWrite
        manifest.diskImage.compression = nil
        XCTAssertEqual(try DMGBuildPlan(manifest: manifest).filesystemArgument, "HFS+")
        XCTAssertEqual(try DMGBuildPlan(manifest: manifest).finalFormatArgument, "UDRW")
    }

    func testCLIParsing() throws {
        XCTAssertEqual(
            try CLIInvocation.parse(["build", "Demo.dmgstudio", "--output", "Demo.dmg", "--app", "Demo.app"]),
            .build(project: "Demo.dmgstudio", output: "Demo.dmg", app: "Demo.app")
        )
        XCTAssertEqual(try CLIInvocation.parse(["validate", "Demo.dmgstudio"]), .validate(project: "Demo.dmgstudio"))
        XCTAssertThrowsError(try CLIInvocation.parse(["build", "Demo.dmgstudio"]))
        XCTAssertThrowsError(try CLIInvocation.parse(["build", "Demo.dmgstudio", "--sign", "Identity"]))
    }

    func testApplicationFingerprintIsDeterministicAndDetectsContentChanges() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Example.app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleExecutable</key><string>Example</string><key>CFBundleIdentifier</key><string>test.example</string></dict></plist>".utf8)
            .write(to: contents.appendingPathComponent("Info.plist"))
        let executable = macOS.appendingPathComponent("Example")
        try Data("first".utf8).write(to: executable)

        let original = try AppBundleFingerprint.compute(at: app)
        XCTAssertEqual(original, try AppBundleFingerprint.compute(at: app))
        try Data("ignored".utf8).write(to: app.appendingPathComponent(".DS_Store"))
        XCTAssertEqual(original, try AppBundleFingerprint.compute(at: app))

        try Data("second".utf8).write(to: executable)
        XCTAssertNotEqual(original, try AppBundleFingerprint.compute(at: app))
    }

    func testExportFreshnessReasons() {
        let input = ExportInputs(applicationFingerprint: "app-a", buildInputFingerprint: "design-a")
        XCTAssertEqual(ExportFreshness.evaluate(current: input, lastExport: nil), .neverExported)
        let matching = ExportRecord(
            applicationFingerprint: "app-a",
            buildInputFingerprint: "design-a",
            outputPath: "/tmp/Test.dmg",
            exportedAt: Date(timeIntervalSince1970: 1)
        )
        XCTAssertEqual(ExportFreshness.evaluate(current: input, lastExport: matching), .current)
        var changed = matching
        changed.applicationFingerprint = "app-b"
        XCTAssertEqual(ExportFreshness.evaluate(current: input, lastExport: changed), .applicationChanged)
        changed = matching
        changed.buildInputFingerprint = "design-b"
        XCTAssertEqual(ExportFreshness.evaluate(current: input, lastExport: changed), .buildInputsChanged)
    }

    func testSaveAndExportStateTransitionsAreIndependent() {
        let originalURL = URL(fileURLWithPath: "/tmp/Original.dmgstudio")
        let newURL = URL(fileURLWithPath: "/tmp/Renamed.dmgstudio")
        let record = ExportRecord(
            applicationFingerprint: "app",
            buildInputFingerprint: "design",
            outputPath: "/tmp/Export.dmg",
            exportedAt: Date(timeIntervalSince1970: 1)
        )
        var state = ProjectLifecycleState(projectURL: originalURL, isDirty: true)

        state.apply(.exportSucceeded(record))
        XCTAssertEqual(state.projectURL, originalURL)
        XCTAssertTrue(state.isDirty)
        XCTAssertEqual(state.lastExport, record)

        state.apply(.cancelled)
        XCTAssertEqual(state.projectURL, originalURL)
        XCTAssertTrue(state.isDirty)
        XCTAssertEqual(state.lastExport, record)

        state.apply(.saveSucceeded(newURL))
        XCTAssertEqual(state.projectURL, newURL)
        XCTAssertFalse(state.isDirty)
        XCTAssertEqual(state.lastExport, record)
    }

    func testFinderAutomationFailureClassification() {
        let denied = DMGBuilderError.finderAutomationFailure(
            from: "execution error: Not authorized to send Apple events to Finder. (-1743)"
        )
        if case .finderAutomationDenied? = denied {
            // Expected.
        } else {
            XCTFail("Expected Finder Automation denial")
        }

        let consentRequired = DMGBuilderError.finderAutomationFailure(
            from: "execution error: The user has not yet consented. (-1744)"
        )
        if case .finderAutomationConsentRequired? = consentRequired {
            // Expected.
        } else {
            XCTFail("Expected Finder Automation consent requirement")
        }

        XCTAssertNil(DMGBuilderError.finderAutomationFailure(from: "Finder got an error: disk not found. (-1728)"))
    }

    private func fixtureManifest(
        background: ProjectManifest.Background = .color(hex: "112233"),
        assets: [ProjectManifest.Asset] = []
    ) -> ProjectManifest {
        ProjectManifest(
            project: .init(name: "Example"),
            application: .init(path: "/Applications/Example.app", expectedBundleName: "Example.app"),
            diskImage: .init(volumeName: "Example", outputFilename: "Example.dmg", filesystem: .apfs, format: .compressedReadOnly, compression: .zlib),
            finder: .init(
                window: .init(width: 660, height: 400),
                iconSize: 112,
                textSize: 15,
                background: background,
                items: [
                    .init(id: "app", kind: .application, name: "Example.app", x: 220, y: 210, source: .applicationRule, icon: .applicationBundle),
                    .init(id: "applications", kind: .applicationsLink, name: "Applications", x: 440, y: 210, source: .applicationsDirectory)
                ]
            ),
            assets: assets,
            design: .object(["schemaVersion": .number(3)])
        )
    }
}
