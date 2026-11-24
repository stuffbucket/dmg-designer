import Foundation

enum TemplateCatalog {
    static let templates: [DesignTemplate] = [
        DesignTemplate(
            id: "blueprint",
            name: "Blueprint",
            summary: "Bold editorial artwork with a guided install path.",
            category: "Featured",
            style: .blueprint,
            volumeName: "Your App",
            accentHex: "4E7BFB",
            items: standardItems(appX: 335, appY: 224, applicationsX: 555, applicationsY: 224)
        ),
        DesignTemplate(
            id: "glass",
            name: "Glass",
            summary: "Luminous panels over a calm dimensional gradient.",
            category: "Modern",
            style: .glass,
            volumeName: "Install",
            accentHex: "FF2D8D",
            items: glassItems()
        ),
        DesignTemplate(
            id: "aurora",
            name: "Aurora",
            summary: "Rich color fields with a soft atmospheric glow.",
            category: "Color",
            style: .aurora,
            volumeName: "Aurora App",
            accentHex: "9D7CFF",
            items: standardItems(appX: 218, appY: 210, applicationsX: 442, applicationsY: 210)
        ),
        DesignTemplate(
            id: "editorial",
            name: "Editorial",
            summary: "Structured typography with a warm print-inspired palette.",
            category: "Typography",
            style: .editorial,
            volumeName: "Studio App",
            accentHex: "FF6B3D",
            items: standardItems(appX: 220, appY: 222, applicationsX: 492, applicationsY: 222)
        ),
        DesignTemplate(
            id: "minimal",
            name: "Minimal",
            summary: "Quiet, focused, and ready for any application icon.",
            category: "Essential",
            style: .minimal,
            volumeName: "Your App",
            accentHex: "2C66F5",
            items: standardItems(appX: 218, appY: 210, applicationsX: 442, applicationsY: 210)
        )
    ]

    private static func glassItems() -> [CanvasItem] {
        var panel = CanvasItem(kind: .shape, label: "Glass Panel", x: 330, y: 205)
        panel.width = 500
        panel.height = 245
        panel.labelBackdropHex = "FFFFFF"
        panel.opacity = 0.18
        panel.cornerRadius = 32
        panel.zIndex = -10

        var instruction = CanvasItem(kind: .text, label: "DRAG TO INSTALL", x: 330, y: 357)
        instruction.width = 260
        instruction.height = 28
        instruction.fontSize = 12
        instruction.fontWeight = .bold
        instruction.letterSpacing = 2.4
        instruction.labelTextHex = "FFFFFF"
        instruction.opacity = 0.78
        instruction.zIndex = 10
        instruction.isInstallInstruction = true

        return [panel]
            + standardItems(appX: 218, appY: 222, applicationsX: 442, applicationsY: 222)
            + [instruction]
    }

    private static func standardItems(
        appX: Double,
        appY: Double,
        applicationsX: Double,
        applicationsY: Double
    ) -> [CanvasItem] {
        [
            CanvasItem(kind: .application, label: "Choose Application", x: appX, y: appY),
            CanvasItem(kind: .applicationsLink, label: "Applications", x: applicationsX, y: applicationsY)
        ]
    }
}
