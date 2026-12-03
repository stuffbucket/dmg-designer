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
            applicationsY: 224,
            frontArtwork: blueprintText(volumeName: "Your App")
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
            applicationsY: 210,
            frontArtwork: [auroraInstruction]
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
            applicationsY: 222,
            frontArtwork: editorialText(volumeName: "Studio App")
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
            applicationsY: 210,
            frontArtwork: [minimalInstruction]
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
        var instruction = textLayer(
            "DRAG TO INSTALL",
            role: .installInstruction,
            x: 330, y: 357, width: 260, height: 28,
            fontSize: 12, weight: .bold, letterSpacing: 2.4
        )
        instruction.labelTextHex = "FFFFFF"
        instruction.opacity = 0.78
        return instruction
    }

    // MARK: Template text
    //
    // Template text is ordinary editable text layers; the generated Finder background artwork never
    // draws text. Positions reproduce each style's original typographic layout on the 660 × 400 canvas.

    /// Blueprint's title column sits right of the artwork panel, between x = 264 and x = 630.
    private static func blueprintText(volumeName: String) -> [CanvasItem] {
        [
            textLayer(
                volumeName,
                role: .heading,
                x: 447, y: 42, width: 366, height: 38,
                fontSize: 31, weight: .bold, alignment: .leading
            ),
            textLayer(
                "OPEN  ·  DRAG  ·  DONE",
                role: .tagline,
                x: 447, y: 85, width: 366, height: 14,
                fontFamily: "Menlo", fontSize: 10, weight: .medium, alignment: .leading
            ),
            textLayer(
                "DRAG ONTO APPLICATIONS TO INSTALL",
                role: .installInstruction,
                x: 447, y: 383, width: 366, height: 16,
                fontSize: 11, weight: .semibold, letterSpacing: 1.7
            )
        ]
    }

    private static var auroraInstruction: CanvasItem {
        var instruction = textLayer(
            "MOVE TO APPLICATIONS",
            role: .installInstruction,
            x: 330, y: 360, width: 300, height: 16,
            fontSize: 11, weight: .semibold, letterSpacing: 2.2
        )
        instruction.labelTextHex = "FFFFFF"
        return instruction
    }

    /// Editorial's type block is inset past the accent rule, between x = 72 and x = 592.
    private static func editorialText(volumeName: String) -> [CanvasItem] {
        [
            textLayer(
                "INSTALLATION",
                role: .eyebrow,
                x: 332, y: 40, width: 520, height: 14,
                fontFamily: "Menlo", fontSize: 11, weight: .bold, letterSpacing: 2, alignment: .leading
            ),
            textLayer(
                volumeName.uppercased(),
                role: .heading,
                x: 332, y: 69, width: 520, height: 40,
                fontFamily: "Georgia", fontSize: 34, weight: .black, alignment: .leading
            ),
            textLayer(
                "A simple move from here to there.",
                role: .tagline,
                x: 332, y: 98, width: 520, height: 16,
                fontFamily: "Georgia", fontSize: 13, weight: .regular, alignment: .leading
            ),
            textLayer(
                "01  OPEN    02  DRAG    03  LAUNCH",
                role: .installInstruction,
                x: 232, y: 368, width: 320, height: 14,
                fontFamily: "Menlo", fontSize: 10, weight: .semibold, letterSpacing: 1.2, alignment: .leading
            )
        ]
    }

    private static var minimalInstruction: CanvasItem {
        textLayer(
            "Drag your app to Applications",
            role: .installInstruction,
            x: 330, y: 358, width: 300, height: 16,
            fontSize: 12, weight: .medium
        )
    }

    /// A template text layer. Colors stay automatic so the text keeps contrast with the background.
    private static func textLayer(
        _ text: String,
        role: LayerTemplateRole,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        fontFamily: String = "System",
        fontSize: Double,
        weight: TextWeight,
        letterSpacing: Double = 0,
        alignment: TextAlignmentOption = .center
    ) -> CanvasItem {
        var item = CanvasItem(kind: .text, label: text, x: x, y: y)
        item.width = width
        item.height = height
        item.fontFamily = fontFamily
        item.fontSize = fontSize
        item.fontWeight = weight
        item.letterSpacing = letterSpacing
        item.lineSpacing = 0
        item.textAlignment = alignment
        item.isInstallInstruction = role == .installInstruction
        item.templateRole = role
        return item
    }
}
