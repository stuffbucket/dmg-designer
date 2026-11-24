import AppKit
import Foundation
import Observation
import SwiftUI

enum PreviewAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
}

enum ArtboardSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case template, color, image, desktop, web
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .template: "Template"
        case .color: "Flat Color"
        case .image: "Image"
        case .desktop: "Desktop Image"
        case .web: "Web URL"
        }
    }
}

enum WindowChromePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case macOS15, macOS18, macOS26, macOS27
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .macOS15: "macOS 15"
        case .macOS18: "macOS 18"
        case .macOS26: "macOS 26"
        case .macOS27: "macOS 27"
        }
    }
    var cornerRadius: Double {
        switch self {
        case .macOS15: 10
        case .macOS18: 12
        case .macOS26: 16
        case .macOS27: 18
        }
    }
}

enum BackgroundStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case blueprint
    case glass
    case aurora
    case editorial
    case minimal

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .blueprint: "Blueprint"
        case .glass: "Glass"
        case .aurora: "Aurora"
        case .editorial: "Editorial"
        case .minimal: "Minimal"
        }
    }
}

enum ArrowStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case curved
    case straight
    case elbow
    case handDrawn
    case none

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .curved: "Curved"
        case .straight: "Straight"
        case .elbow: "Elbow"
        case .handDrawn: "Hand-drawn"
        case .none: "None"
        }
    }
}

enum LabelBackdropStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case pill
    case plate

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: "None"
        case .pill: "Pill"
        case .plate: "Plate"
        }
    }
}

enum ImageScaleMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fill, fit, crop, tile
    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
}

enum TextWeight: String, Codable, CaseIterable, Identifiable, Sendable {
    case regular, medium, semibold, bold, black
    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
    var fontWeight: Font.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .black: .black
        }
    }
}

enum TextAlignmentOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case leading, center, trailing
    var id: String { rawValue }
    var textAlignment: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

enum CanvasItemKind: String, Codable, Sendable {
    case application
    case applicationsLink
    case file
    case folder
    case symlink
    case image
    case text
    case symbol
    case shape

    var isArtwork: Bool {
        switch self {
        case .image, .text, .symbol, .shape: true
        default: false
        }
    }
}

struct CanvasItem: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var kind: CanvasItemKind
    var label: String
    var x: Double
    var y: Double
    var sourcePath: String? = nil
    var customIconPath: String? = nil
    var imageScaleMode: ImageScaleMode = .fit
    var labelTextHex: String = "1F2024"
    var labelBackdrop: LabelBackdropStyle = .none
    var labelBackdropHex: String = "FFFFFF"
    var fontFamily: String = "System"
    var fontWeight: TextWeight = .semibold
    var fontSize: Double = 28
    var lineSpacing: Double = 4
    var letterSpacing: Double = 0
    var textAlignment: TextAlignmentOption = .center
    var symbolName: String = "sparkles"
    var width: Double = 0
    var height: Double = 0
    var opacity: Double = 1
    var cornerRadius: Double = 0
    var rotation: Double = 0
    var zIndex: Double = 0
    var isInstallInstruction: Bool = false

    var systemImage: String {
        switch kind {
        case .application: "app.fill"
        case .applicationsLink: "folder.fill"
        case .file: "doc.fill"
        case .folder: "folder.fill"
        case .symlink: "arrow.trianglehead.branch"
        case .image: "photo"
        case .text: "textformat"
        case .symbol: "sparkles"
        case .shape: "square.on.circle"
        }
    }
}

struct DesignTemplate: Identifiable, Sendable {
    let id: String
    let name: String
    let summary: String
    let category: String
    let style: BackgroundStyle
    let volumeName: String
    let accentHex: String
    let items: [CanvasItem]
}

@Observable
final class DesignDocument {
    var name: String
    var volumeName: String
    var style: BackgroundStyle
    var accentHex: String
    var canvasWidth: Double
    var canvasHeight: Double
    var iconSize: Double
    var textSize: Double
    var showGrain: Bool
    var showInstruction: Bool
    var arrowStyle: ArrowStyle
    var arrowColorHex: String
    var arrowWidth: Double
    var arrowX: Double
    var arrowY: Double
    var arrowCanvasWidth: Double
    var arrowCanvasHeight: Double
    var backgroundAssetPath: String?
    var backgroundScaleMode: ImageScaleMode
    var artboardSource: ArtboardSource
    var artboardColorHex: String
    var webBackgroundURL: String
    var previewAppearance: PreviewAppearance
    var windowChromePreset: WindowChromePreset
    var items: [CanvasItem]
    var selectedItemIDs: Set<UUID>
    var selectedItemID: UUID? {
        get { selectedItemIDs.count == 1 ? selectedItemIDs.first : nil }
        set { selectedItemIDs = newValue.map { Set([$0]) } ?? [] }
    }
    var sourceAppPath: String?
    var sourceAppIsSigned: Bool?
    var allowUnsignedApp: Bool

    init(template: DesignTemplate) {
        name = template.name
        volumeName = template.volumeName
        style = template.style
        accentHex = template.accentHex
        canvasWidth = 660
        canvasHeight = 400
        iconSize = 112
        textSize = 15
        showGrain = template.style != .minimal
        showInstruction = true
        arrowStyle = .curved
        arrowColorHex = template.style == .glass || template.style == .aurora ? "FFFFFF" : "1F2024"
        arrowWidth = 2.5
        let appPosition = template.items.first(where: { $0.kind == .application })
        let applicationsPosition = template.items.first(where: { $0.kind == .applicationsLink })
        arrowX = ((appPosition?.x ?? 220) + (applicationsPosition?.x ?? 440)) / 2
        arrowY = min(appPosition?.y ?? 220, applicationsPosition?.y ?? 220) - 6
        arrowCanvasWidth = max(42, (applicationsPosition?.x ?? 440) - (appPosition?.x ?? 220) - 132)
        arrowCanvasHeight = 44
        backgroundAssetPath = nil
        backgroundScaleMode = .fill
        artboardSource = .template
        artboardColorHex = "F2F1EE"
        webBackgroundURL = ""
        previewAppearance = .system
        windowChromePreset = .macOS26
        items = template.items
        selectedItemIDs = Set(template.items.first.map { [$0.id] } ?? [])
        sourceAppPath = nil
        sourceAppIsSigned = nil
        allowUnsignedApp = false
    }

    func applyTemplate(_ template: DesignTemplate) {
        name = template.name
        style = template.style
        accentHex = template.accentHex
        showGrain = template.style != .minimal
        arrowColorHex = template.style == .glass || template.style == .aurora ? "FFFFFF" : "1F2024"
        backgroundAssetPath = nil
        backgroundScaleMode = .fill
        artboardSource = .template

        for templateItem in template.items {
            if let index = items.firstIndex(where: { $0.kind == templateItem.kind }) {
                items[index].x = templateItem.x
                items[index].y = templateItem.y
            } else {
                items.append(templateItem)
            }
        }
        let appPosition = items.first(where: { $0.kind == .application })
        let applicationsPosition = items.first(where: { $0.kind == .applicationsLink })
        arrowX = ((appPosition?.x ?? 220) + (applicationsPosition?.x ?? 440)) / 2
        arrowY = min(appPosition?.y ?? 220, applicationsPosition?.y ?? 220) - 6
        arrowCanvasWidth = max(42, (applicationsPosition?.x ?? 440) - (appPosition?.x ?? 220) - iconSize - 20)
        arrowCanvasHeight = 44
        selectedItemIDs = Set(items.first(where: { $0.kind == .application }).map { [$0.id] } ?? [])
    }

    func restore(_ configuration: DesignConfiguration) {
        name = configuration.name
        volumeName = configuration.volumeName
        style = configuration.style
        accentHex = configuration.accentHex
        canvasWidth = configuration.canvasWidth
        canvasHeight = configuration.canvasHeight
        iconSize = configuration.iconSize
        textSize = configuration.textSize
        showGrain = configuration.showGrain
        showInstruction = configuration.showInstruction
        arrowStyle = configuration.arrowStyle
        arrowColorHex = configuration.arrowColorHex
        arrowWidth = configuration.arrowWidth
        arrowX = configuration.arrowX
        arrowY = configuration.arrowY
        arrowCanvasWidth = configuration.arrowCanvasWidth
        arrowCanvasHeight = configuration.arrowCanvasHeight
        backgroundAssetPath = configuration.backgroundAssetPath
        backgroundScaleMode = configuration.backgroundScaleMode
        artboardSource = configuration.artboardSource
        artboardColorHex = configuration.artboardColorHex
        webBackgroundURL = configuration.webBackgroundURL
        previewAppearance = configuration.previewAppearance
        windowChromePreset = configuration.windowChromePreset
        items = configuration.items
        sourceAppPath = configuration.sourceAppPath
        allowUnsignedApp = configuration.allowUnsignedApp
        selectedItemIDs = selectedItemIDs.intersection(Set(items.map(\.id)))
    }

    var configuration: DesignConfiguration {
        DesignConfiguration(
            schemaVersion: 1,
            name: name,
            volumeName: volumeName,
            style: style,
            accentHex: accentHex,
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            iconSize: iconSize,
            textSize: textSize,
            showGrain: showGrain,
            showInstruction: showInstruction,
            arrowStyle: arrowStyle,
            arrowColorHex: arrowColorHex,
            arrowWidth: arrowWidth,
            arrowX: arrowX,
            arrowY: arrowY,
            arrowCanvasWidth: arrowCanvasWidth,
            arrowCanvasHeight: arrowCanvasHeight,
            backgroundAssetPath: backgroundAssetPath,
            backgroundScaleMode: backgroundScaleMode,
            artboardSource: artboardSource,
            artboardColorHex: artboardColorHex,
            webBackgroundURL: webBackgroundURL,
            previewAppearance: previewAppearance,
            windowChromePreset: windowChromePreset,
            items: items,
            sourceAppPath: sourceAppPath,
            allowUnsignedApp: allowUnsignedApp
        )
    }
}

struct DesignConfiguration: Codable, Sendable {
    var schemaVersion: Int
    var name: String
    var volumeName: String
    var style: BackgroundStyle
    var accentHex: String
    var canvasWidth: Double
    var canvasHeight: Double
    var iconSize: Double
    var textSize: Double
    var showGrain: Bool
    var showInstruction: Bool
    var arrowStyle: ArrowStyle
    var arrowColorHex: String
    var arrowWidth: Double
    var arrowX: Double
    var arrowY: Double
    var arrowCanvasWidth: Double
    var arrowCanvasHeight: Double
    var backgroundAssetPath: String?
    var backgroundScaleMode: ImageScaleMode
    var artboardSource: ArtboardSource
    var artboardColorHex: String
    var webBackgroundURL: String
    var previewAppearance: PreviewAppearance
    var windowChromePreset: WindowChromePreset
    var items: [CanvasItem]
    var sourceAppPath: String?
    var allowUnsignedApp: Bool
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red, green, blue: UInt64
        if cleaned.count == 6 {
            red = value >> 16
            green = (value >> 8) & 0xFF
            blue = value & 0xFF
        } else {
            red = 78
            green = 123
            blue = 251
        }
        self.init(
            .sRGB,
            red: Double(red) / 255,
            green: Double(green) / 255,
            blue: Double(blue) / 255,
            opacity: 1
        )
    }

    var hexRGB: String {
        guard let color = NSColor(self).usingColorSpace(.sRGB) else { return "000000" }
        return String(
            format: "%02X%02X%02X",
            Int(round(color.redComponent * 255)),
            Int(round(color.greenComponent * 255)),
            Int(round(color.blueComponent * 255))
        )
    }
}
