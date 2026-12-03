import AppKit
import XCTest
@testable import DMGDesigner

final class IconDropZoneTests: XCTestCase {
    func testAcceptsAdvertisedLocalIconSources() {
        for pathExtension in ["svg", "pdf", "png", "tiff", "tif", "jpg", "jpeg", "icns", "app", "dmg"] {
            let url = URL(fileURLWithPath: "/tmp/icon.\(pathExtension)")
            XCTAssertTrue(IconDropZone.accepts(url), "Expected .\(pathExtension) to be accepted")
        }
        XCTAssertTrue(IconDropZone.accepts(URL(fileURLWithPath: "/tmp/icon.PNG")))
    }

    func testRejectsUnsupportedAndNonFileURLs() {
        XCTAssertFalse(IconDropZone.accepts(URL(fileURLWithPath: "/tmp/icon.gif")))
        XCTAssertFalse(IconDropZone.accepts(URL(string: "https://example.com/icon.png")!))
    }

    func testDecodesOnlyLocalFileURLMetadata() throws {
        let expected = URL(fileURLWithPath: "/tmp/My App.app")
        let decoded = try XCTUnwrap(IconDropZone.decodeFileURL(from: expected.dataRepresentation))
        XCTAssertEqual(decoded, expected)
        XCTAssertNil(IconDropZone.decodeFileURL(from: Data("not a url".utf8)))
        XCTAssertNil(IconDropZone.decodeFileURL(from: URL(string: "https://example.com/icon.png")!.dataRepresentation))
    }

    @MainActor
    func testApplicationImportMaterializesOnlyConfiguredIconBytes() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let app = root.appendingPathComponent("Sample.app", isDirectory: true)
        let resources = app.appendingPathComponent("Contents/Resources", isDirectory: true)
        defer { try? manager.removeItem(at: root) }
        try manager.createDirectory(at: resources, withIntermediateDirectories: true)

        let image = NSImage(size: NSSize(width: 8, height: 8))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 8, height: 8).fill()
        image.unlockFocus()
        let iconData = try XCTUnwrap(image.tiffRepresentation)
        let iconURL = resources.appendingPathComponent("Sample.icns")
        try iconData.write(to: iconURL)
        let info: [String: Any] = ["CFBundleIconFile": "Sample"]
        let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try infoData.write(to: app.appendingPathComponent("Contents/Info.plist"))

        let requestID = UUID()
        let prepared = try await IconArtworkLoader.prepareIconImport(at: app, requestID: requestID)
        defer { IconArtworkLoader.removeCreatedAsset(for: prepared) }

        XCTAssertEqual(prepared.imageData, iconData)
        XCTAssertEqual(prepared.fileURL.pathExtension.lowercased(), "icns")
        XCTAssertEqual(prepared.createdDirectory?.lastPathComponent, requestID.uuidString)
        XCTAssertFalse(prepared.fileURL.path.hasPrefix(app.path + "/"))
        var isDirectory: ObjCBool = false
        XCTAssertTrue(manager.fileExists(atPath: prepared.fileURL.path, isDirectory: &isDirectory))
        XCTAssertFalse(isDirectory.boolValue)
        let importedEntries = try manager.contentsOfDirectory(at: try XCTUnwrap(prepared.createdDirectory), includingPropertiesForKeys: nil)
        XCTAssertEqual(importedEntries, [prepared.fileURL])
    }

    @MainActor
    func testProjectSaveRejectsIconDirectory() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let iconDirectory = root.appendingPathComponent("NotAnIcon.app", isDirectory: true)
        let packageURL = root.appendingPathComponent("Invalid.dmgstudio", isDirectory: true)
        defer { try? manager.removeItem(at: root) }
        try manager.createDirectory(at: iconDirectory, withIntermediateDirectories: true)

        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let applicationIndex = try XCTUnwrap(document.items.firstIndex(where: { $0.kind == .application }))
        document.items[applicationIndex].customIconPath = iconDirectory.path

        XCTAssertThrowsError(try ProjectBridge.save(document.configuration, to: packageURL)) { error in
            XCTAssertTrue(error.localizedDescription.contains("regular file"))
        }
        XCTAssertFalse(manager.fileExists(atPath: packageURL.path))
    }
}
