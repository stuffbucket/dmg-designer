import CoreGraphics
import Foundation

enum TemplateCatalog {
    static let templates: [DesignTemplate] = [
        template(
            id: "blueprint",
            name: "Blueprint",
            summary: "Bold editorial artwork with a guided install path.",
            category: "Featured",
            style: .blueprint,
            volumeName: "Your App",
            accentHex: "4E7BFB",
            appX: 335,
            appY: 224,
            applicationsX: 555,
            applicationsY: 224
        ),
        template(
            id: "glass",
            name: "Glass",
            summary: "Luminous panels over a calm dimensional gradient.",
            category: "Modern",
            style: .glass,
            volumeName: "Install",
            accentHex: "FF2D8D",
            appX: 218,
            appY: 222,
            applicationsX: 442,
            applicationsY: 222,
            frontArtwork: [glassInstruction],
            backArtwork: [glassPanel]
        ),
        template(
            id: "aurora",
            name: "Aurora",
            summary: "Rich color fields with a soft atmospheric glow.",
            category: "Color",
            style: .aurora,
            volumeName: "Aurora App",
            accentHex: "9D7CFF",
            appX: 218,
            appY: 210,
            applicationsX: 442,
            applicationsY: 210
        ),
        template(
            id: "editorial",
            name: "Editorial",
            summary: "Structured typography with a warm print-inspired palette.",
            category: "Typography",
            style: .editorial,
            volumeName: "Studio App",
            accentHex: "FF6B3D",
            appX: 220,
            appY: 222,
            applicationsX: 492,
            applicationsY: 222
        ),
        template(
            id: "minimal",
            name: "Minimal",
            summary: "Quiet, focused, and ready for any application icon.",
            category: "Essential",
            style: .minimal,
            volumeName: "Your App",
            accentHex: "2C66F5",
            appX: 218,
            appY: 210,
            applicationsX: 442,
            applicationsY: 210
        )
    ]

    /// Builds a complete template with exactly one install Arrow. Artwork lists are front-to-back:
    /// `frontArtwork` sits in front of the Arrow and `backArtwork` behind it.
    private static func template(
        id: String,
        name: String,
        summary: String,
        category: String,
        style: BackgroundStyle,
        volumeName: String,
        accentHex: String,
        appX: Double,
        appY: Double,
        applicationsX: Double,
        applicationsY: Double,
        frontArtwork: [CanvasItem] = [],
        backArtwork: [CanvasItem] = []
    ) -> DesignTemplate {
        let application = CanvasItem(kind: .application, label: "Choose Application", x: appX, y: appY)
        let applications = CanvasItem(kind: .applicationsLink, label: "Applications", x: applicationsX, y: applicationsY)
        let arrow = installArrow(
            from: application,
            to: applications,
            colorHex: style == .glass || style == .aurora ? "FFFFFF" : "1F2024"
        )
        let finderItems = [application, applications]
        let artworkFrontToBack = (frontArtwork + [arrow] + backArtwork).map { item -> CanvasItem in
            var item = item
            item.initializeDefaultFillsIfNeeded()
            return item
        }
        return DesignTemplate(
            id: id,
            name: name,
            summary: summary,
            category: category,
            style: style,
            volumeName: volumeName,
            accentHex: accentHex,
            items: finderItems + artworkFrontToBack,
            layerTree: LayerTree(finderItemIDs: finderItems.map(\.id), artworkIDs: artworkFrontToBack.map(\.id))
        )
    }

    static let installArrowLabel = "Arrow"
    static let installArrowWeight = 2.5

    /// The install Arrow: an open arc path between the application and the Applications link with a
    /// round start cap and a triangle end marker.
    static func installArrow(from application: CanvasItem, to applications: CanvasItem, colorHex: String) -> CanvasItem {
        let width = max(42, applications.x - application.x - 132)
        let height = 44.0
        let size = CGSize(width: width, height: height)
        let preset = VectorPathPreset.arc
        return CanvasItem(
            kind: .path,
            label: installArrowLabel,
            x: (application.x + applications.x) / 2,
            y: min(application.y, applications.y) - 6,
            width: width,
            height: height,
            geometry: .path(preset.path(size: size, weight: installArrowWeight)),
            stroke: StrokeSettings.solid(
                hex: colorHex,
                weight: installArrowWeight,
                join: .round,
                startTerminal: preset.defaultStartTerminal,
                endTerminal: preset.defaultEndTerminal
            ),
            templateRole: .installArrow
        )
    }

    private static var glassPanel: CanvasItem {
        var panel = CanvasItem(kind: .shape, label: "Glass Panel", x: 330, y: 205)
        panel.width = 500
        panel.height = 245
        panel.labelBackdropHex = "FFFFFF"
        panel.opacity = 0.18
        panel.cornerRadius = 32
        return panel
    }

    private static var glassInstruction: CanvasItem {
        var instruction = CanvasItem(kind: .text, label: "DRAG TO INSTALL", x: 330, y: 357)
        instruction.width = 260
        instruction.height = 28
        instruction.fontSize = 12
        instruction.fontWeight = .bold
        instruction.letterSpacing = 2.4
        instruction.labelTextHex = "FFFFFF"
        instruction.opacity = 0.78
        instruction.isInstallInstruction = true
        instruction.templateRole = .installInstruction
        return instruction
    }
}
