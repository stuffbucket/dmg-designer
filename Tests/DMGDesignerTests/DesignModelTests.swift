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

    func testConfigurationRoundTrips() throws {
        let document = DesignDocument(template: TemplateCatalog.templates[0])
        let data = try JSONEncoder().encode(document.configuration)
        let decoded = try JSONDecoder().decode(DesignConfiguration.self, from: data)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.volumeName, document.volumeName)
        XCTAssertEqual(decoded.items, document.items)
    }
}
