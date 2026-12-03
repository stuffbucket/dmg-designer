import CoreGraphics
import Foundation

enum TemplateCatalog {
    static let templates: [DesignTemplate] = [
        template(
            id: "paper",
            name: "Paper",
            summary: "A quiet folded sheet with soft gray type and glyphs.",
            category: "Featured",
            style: .paper,
            volumeName: "Your App",
            accentHex: "8E8E93",
            appX: 218,
            appY: 218,
            applicationsX: 442,
            applicationsY: 218,
            frontArtwork: paperText(volumeName: "Your App")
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
        // The desk photo's objects fill its right side, so the install row sits in the white space at
        // the left, clear of the glasses (which start near x = 385).
        template(
            id: "desk",
            name: "Desk",
            summary: "A bright desk photograph with room for your app at the left.",
            category: "Photo",
            style: .minimal,
            volumeName: "Your App",
            accentHex: "3A3A3C",
            appX: 104,
            appY: 200,
            applicationsX: 304,
            applicationsY: 200,
            frontArtwork: [
                fixedColorText("Your App", role: .heading, hex: "1D1D1F",
                               x: 198, y: 66, width: 300, height: 34, fontSize: 28, weight: .bold, alignment: .leading),
                fixedColorText("Version 1.0", role: .tagline, hex: "6E6E73",
                               x: 198, y: 96, width: 300, height: 16, fontSize: 13, weight: .semibold, alignment: .leading),
                fixedColorText("Drag to Applications to install", role: .installInstruction, hex: "6E6E73",
                               x: 204, y: 336, width: 300, height: 16, fontSize: 12, weight: .medium)
            ],
            photo: TemplatePhoto(image: TemplateBackgroundImages.desk, baseHex: "F7F7F7"),
            arrowHex: "1D1D1F"
        ),
        // Finder labels are always black, so white label plates keep them legible on the busy photo;
        // a 30% black overlay gives the white type contrast.
        template(
            id: "light-trails",
            name: "Light Trails",
            summary: "Vivid streaks of light, with plates that keep Finder labels legible.",
            category: "Photo",
            style: .aurora,
            volumeName: "Your App",
            accentHex: "A54BD8",
            appX: 218,
            appY: 204,
            applicationsX: 442,
            applicationsY: 204,
            frontArtwork: [
                fixedColorText("Your App", role: .heading, hex: "FFFFFF",
                               x: 330, y: 64, width: 440, height: 38, fontSize: 30, weight: .bold),
                fixedColorText("DRAG TO INSTALL", role: .installInstruction, hex: "FFFFFF",
                               x: 330, y: 352, width: 260, height: 16, fontSize: 12, weight: .bold, letterSpacing: 2.4)
            ],
            photo: TemplatePhoto(image: TemplateBackgroundImages.lightStreaks, baseHex: "5A2A6E", dimming: 0.3),
            arrowHex: "FFFFFF",
            labelPlateHex: "FFFFFF"
        ),
        // Minimal stays last: Blank Design starts from it.
        template(
            id: "minimal",
            name: "Minimal",
            summary: "Plain white: just your app, the arrow, and Applications.",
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
        backArtwork: [CanvasItem] = [],
        photo: TemplatePhoto? = nil,
        arrowHex: String? = nil,
        labelPlateHex: String? = nil
    ) -> DesignTemplate {
        let finderItems = [
            CanvasItem(kind: .application, label: "Choose Application", x: appX, y: appY),
            CanvasItem(kind: .applicationsLink, label: "Applications", x: applicationsX, y: applicationsY)
        ].map { item -> CanvasItem in
            var item = item
            if let labelPlateHex {
                item.fills = .solid(hex: labelPlateHex, id: PaintIdentity.derivedID(from: item.id, component: "fill.0"))
            }
            return item
        }
        let arrow = installArrow(
            from: finderItems[0],
            to: finderItems[1],
            colorHex: arrowHex ?? Self.arrowHex(for: style)
        )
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
            layerTree: LayerTree(finderItemIDs: finderItems.map(\.id), artworkIDs: artworkFrontToBack.map(\.id)),
            finderBackgroundFills: photo.map(photoBackground)
                ?? DesignDocument.templateFinderBackgroundFills(style: style, accentHex: accentHex),
            photoCredit: photo?.image.credit
        )
    }

    /// A bundled photograph used as a template's Finder background.
    struct TemplatePhoto {
        /// The photo in `Resources/TemplateBackgrounds`, with its credit.
        let image: TemplateBackgroundImages.Photo
        /// Painted under the photo; also the contrast fallback before the photo is sampled.
        let baseHex: String
        /// Opacity of a black fill over the photo, so light type stays readable on it.
        var dimming: Double = 0
    }

    /// A solid base, the photo covering the window (aspect fill, centered), and an optional dimming
    /// fill. Every part stays an ordinary, editable Finder Background fill.
    private static func photoBackground(_ photo: TemplatePhoto) -> PaintStack {
        let owner = LayerTree.finderBackgroundID
        let asset = PaintAssetReference(
            assetID: PaintIdentity.derivedID(from: owner, component: "photo.\(photo.image.filename)"),
            path: TemplateBackgroundImages.url(for: photo.image.filename).path
        )
        var paints: [Paint] = [
            .solid(hex: photo.baseHex, id: PaintIdentity.derivedID(from: owner, component: "fill.0")),
            .image(ImageAssetPaint(asset: asset, scaleMode: .fill), id: PaintIdentity.derivedID(from: owner, component: "fill.1"))
        ]
        if photo.dimming > 0 {
            paints.append(.solid(hex: "000000", id: PaintIdentity.derivedID(from: owner, component: "fill.2"), opacity: photo.dimming))
        }
        return PaintStack(paints)
    }

    private static func arrowHex(for style: BackgroundStyle) -> String {
        switch style {
        case .glass, .aurora: "FFFFFF"
        case .paper: "8E8E93"
        case .editorial, .minimal: "1F2024"
        }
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

    /// Paper's title and tagline stand in for the glyph's short bars: they share the rounded gray
    /// square's row, between x = 120 and x = 520 (clear of the folded corner). The instruction sits
    /// between the two rounded rules at the foot of the sheet.
    private static func paperText(volumeName: String) -> [CanvasItem] {
        [
            paperTextLayer(
                volumeName,
                role: .heading,
                gray: PaintColor(red: 0x6E, green: 0x6E, blue: 0x73),
                x: 320, y: 66, width: 400, height: 28,
                fontSize: 22, weight: .regular, alignment: .leading
            ),
            paperTextLayer(
                "Version 1.0",
                role: .tagline,
                gray: PaintColor(red: 0x86, green: 0x86, blue: 0x8B),
                x: 320, y: 89, width: 400, height: 16,
                fontSize: 12, weight: .medium, alignment: .leading
            ),
            paperTextLayer(
                "Drag to Applications to install",
                role: .installInstruction,
                gray: PaintColor(red: 0x6E, green: 0x6E, blue: 0x73),
                x: 330, y: 344, width: 240, height: 16,
                fontSize: 12, weight: .medium
            )
        ]
    }

    /// A Paper text layer. Its color stays automatic, but prefers a soft print gray over near-black,
    /// so it reads as type on the light sheet and still turns white over a dark backdrop.
    private static func paperTextLayer(
        _ text: String,
        role: LayerTemplateRole,
        gray: PaintColor,
        x: Double, y: Double, width: Double, height: Double,
        fontSize: Double,
        weight: TextWeight,
        alignment: TextAlignmentOption = .center
    ) -> CanvasItem {
        var item = textLayer(
            text, role: role, x: x, y: y, width: width, height: height,
            fontSize: fontSize, weight: weight, alignment: alignment
        )
        item.labelTextHex = gray.hex
        item.fills = PaintStack([
            .automaticContrast(
                AutomaticContrastColor(darkColor: gray),
                id: PaintIdentity.derivedID(from: item.id, component: "fill.0")
            )
        ])
        return item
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

    /// A template text layer in one fixed color, for photo templates whose type is set against a
    /// known part of the picture.
    private static func fixedColorText(
        _ text: String,
        role: LayerTemplateRole,
        hex: String,
        x: Double, y: Double, width: Double, height: Double,
        fontSize: Double,
        weight: TextWeight,
        letterSpacing: Double = 0,
        alignment: TextAlignmentOption = .center
    ) -> CanvasItem {
        var item = textLayer(
            text, role: role, x: x, y: y, width: width, height: height,
            fontSize: fontSize, weight: weight, letterSpacing: letterSpacing, alignment: alignment
        )
        item.labelTextHex = hex
        item.labelTextColorIsAutomatic = false
        return item
    }

    /// A template text layer. Colors stay automatic so the text keeps contrast with the background,
    /// unless a template sets a fixed color afterwards.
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
