import AppKit
import Foundation
import Observation
import SwiftUI

enum PreviewAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
}

/// Sources that compose the Finder window background and are eligible for DMG rendering.
enum FinderBackgroundSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case template, color, gradient, image, desktop, web
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .template: "Template"
        case .color: "Flat Color"
        case .gradient: "Gradient"
        case .image: "Image"
        case .desktop: "Desktop Image"
        case .web: "Web URL"
        }
    }
}

/// Editor-only workspace styling. These values never participate in DMG background rendering.
enum WorkspaceArtboardSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case color, gradient, image, desktop, web
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .color: "Flat Color"
        case .gradient: "Gradient"
        case .image: "Image"
        case .desktop: "Desktop Image"
        case .web: "Web URL"
        }
    }
}

/// Pure URL preparation shared by the workspace editor and its tests.
enum WorkspaceWebURL {
    static func normalize(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return hasSchemePrefix(trimmed) ? trimmed : "https://\(trimmed)"
    }

    static func url(fromNormalized value: String) -> URL? {
        guard !value.isEmpty, let url = URL(string: value), url.scheme != nil else { return nil }
        return url
    }

    private static func hasSchemePrefix(_ value: String) -> Bool {
        guard let colon = value.firstIndex(of: ":"), colon != value.startIndex else { return false }
        let scheme = value[..<colon]
        guard let first = scheme.first, first.isASCII, first.isLetter else { return false }
        return scheme.dropFirst().allSatisfy {
            $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == ".")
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
        case .curved: "Arc"
        case .straight: "Straight"
        case .elbow: "Elbow"
        case .handDrawn: "Swoosh"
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

enum LayerBlendMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal
    case darken, multiply, colorBurn
    case lighten, screen, colorDodge
    case overlay, softLight, hardLight
    case difference, exclusion

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .normal: "Normal"
        case .darken: "Darken"
        case .multiply: "Multiply"
        case .colorBurn: "Color Burn"
        case .lighten: "Lighten"
        case .screen: "Screen"
        case .colorDodge: "Color Dodge"
        case .overlay: "Overlay"
        case .softLight: "Soft Light"
        case .hardLight: "Hard Light"
        case .difference: "Difference"
        case .exclusion: "Exclusion"
        }
    }

    static let menuSections: [[LayerBlendMode]] = [
        [.normal],
        [.darken, .multiply, .colorBurn],
        [.lighten, .screen, .colorDodge],
        [.overlay, .softLight, .hardLight],
        [.difference, .exclusion],
    ]

    var swiftUIValue: BlendMode {
        switch self {
        case .normal: .normal
        case .darken: .darken
        case .multiply: .multiply
        case .colorBurn: .colorBurn
        case .lighten: .lighten
        case .screen: .screen
        case .colorDodge: .colorDodge
        case .overlay: .overlay
        case .softLight: .softLight
        case .hardLight: .hardLight
        case .difference: .difference
        case .exclusion: .exclusion
        }
    }
}

enum DiskImageFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case compressedReadOnly
    case readOnly
    case readWrite

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .compressedReadOnly: "Compressed"
        case .readOnly: "Read-only"
        case .readWrite: "Read/write"
        }
    }

    var supportsCompression: Bool { self == .compressedReadOnly }
}

enum DiskImageCompression: String, Codable, CaseIterable, Identifiable, Sendable {
    case zlib
    case lzfse
    case bzip2

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .zlib: "zlib"
        case .lzfse: "LZFSE"
        case .bzip2: "bzip2"
        }
    }
}

enum DiskFilesystem: String, Codable, CaseIterable, Identifiable, Sendable {
    case apfs
    case hfsPlus

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .apfs: "APFS"
        case .hfsPlus: "Mac OS Extended"
        }
    }
}

enum VolumeIconTreatment: String, Codable, CaseIterable, Identifiable, Sendable {
    case systemDisk
    case application
    case custom

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .systemDisk: "System Disk"
        case .application: "Application Icon"
        case .custom: "Custom Artwork"
        }
    }
}

enum DiskImageStatus: Equatable, Sendable {
    case needsApplication
    case ready

    var displayName: String {
        switch self {
        case .needsApplication: "Not ready to build"
        case .ready: "Ready to build"
        }
    }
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
    /// Schema 6 vector layer: `geometry`, `fills`, and `stroke` describe it.
    case path

    var isArtwork: Bool {
        switch self {
        case .image, .text, .symbol, .shape, .path: true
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
    /// Automatic colors adapt to the effective Finder background; a color-picker edit makes this false.
    var labelTextColorIsAutomatic: Bool = true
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
    var isVisible: Bool = true
    var blendMode: LayerBlendMode = .normal
    var cornerRadius: Double = 0
    var rotation: Double = 0
    var zIndex: Double = 0
    var isInstallInstruction: Bool = false
    /// Schema 6. Vector geometry for `.path` layers; nil for legacy layers.
    var geometry: VectorGeometry? = nil
    /// Schema 6. Back-to-front fill paints; nil until initialized from legacy fields (or unsupported).
    var fills: PaintStack? = nil
    /// Schema 6. Stroke paints and outline settings for vector layers.
    var stroke: StrokeSettings? = nil
    /// Schema 6. Marks layers that templates treat specially, such as the install arrow.
    var templateRole: LayerTemplateRole? = nil

    private enum CodingKeys: String, CodingKey {
        case id, kind, label, x, y, sourcePath, customIconPath, imageScaleMode
        case labelTextHex, labelTextColorIsAutomatic, labelBackdrop, labelBackdropHex, fontFamily, fontWeight
        case fontSize, lineSpacing, letterSpacing, textAlignment, symbolName, width, height
        case opacity, isVisible, blendMode, cornerRadius, rotation, zIndex, isInstallInstruction
        case geometry, fills, stroke, templateRole
    }

    init(
        id: UUID = UUID(),
        kind: CanvasItemKind,
        label: String,
        x: Double,
        y: Double,
        sourcePath: String? = nil,
        customIconPath: String? = nil,
        imageScaleMode: ImageScaleMode = .fit,
        labelTextHex: String = "1F2024",
        labelTextColorIsAutomatic: Bool = true,
        labelBackdrop: LabelBackdropStyle = .none,
        labelBackdropHex: String = "FFFFFF",
        fontFamily: String = "System",
        fontWeight: TextWeight = .semibold,
        fontSize: Double = 28,
        lineSpacing: Double = 4,
        letterSpacing: Double = 0,
        textAlignment: TextAlignmentOption = .center,
        symbolName: String = "sparkles",
        width: Double = 0,
        height: Double = 0,
        opacity: Double = 1,
        isVisible: Bool = true,
        blendMode: LayerBlendMode = .normal,
        cornerRadius: Double = 0,
        rotation: Double = 0,
        zIndex: Double = 0,
        isInstallInstruction: Bool = false,
        geometry: VectorGeometry? = nil,
        fills: PaintStack? = nil,
        stroke: StrokeSettings? = nil,
        templateRole: LayerTemplateRole? = nil
    ) {
        self.id = id
        self.kind = kind
        self.label = label
        self.x = x
        self.y = y
        self.sourcePath = sourcePath
        self.customIconPath = customIconPath
        self.imageScaleMode = imageScaleMode
        self.labelTextHex = labelTextHex
        self.labelTextColorIsAutomatic = labelTextColorIsAutomatic
        self.labelBackdrop = labelBackdrop
        self.labelBackdropHex = labelBackdropHex
        self.fontFamily = fontFamily
        self.fontWeight = fontWeight
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
        self.letterSpacing = letterSpacing
        self.textAlignment = textAlignment
        self.symbolName = symbolName
        self.width = width
        self.height = height
        self.opacity = opacity
        self.isVisible = isVisible
        self.blendMode = blendMode
        self.cornerRadius = cornerRadius
        self.rotation = rotation
        self.zIndex = zIndex
        self.isInstallInstruction = isInstallInstruction
        self.geometry = geometry
        self.fills = fills
        self.stroke = stroke
        self.templateRole = templateRole
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        kind = try values.decode(CanvasItemKind.self, forKey: .kind)
        label = try values.decode(String.self, forKey: .label)
        x = try values.decode(Double.self, forKey: .x)
        y = try values.decode(Double.self, forKey: .y)
        sourcePath = try values.decodeIfPresent(String.self, forKey: .sourcePath)
        customIconPath = try values.decodeIfPresent(String.self, forKey: .customIconPath)
        imageScaleMode = try values.decodeIfPresent(ImageScaleMode.self, forKey: .imageScaleMode) ?? .fit
        labelTextHex = try values.decodeIfPresent(String.self, forKey: .labelTextHex) ?? "1F2024"
        labelTextColorIsAutomatic = try values.decodeIfPresent(Bool.self, forKey: .labelTextColorIsAutomatic)
            ?? ["1F2024", "FFFFFF"].contains(labelTextHex.uppercased())
        labelBackdrop = try values.decodeIfPresent(LabelBackdropStyle.self, forKey: .labelBackdrop) ?? .none
        labelBackdropHex = try values.decodeIfPresent(String.self, forKey: .labelBackdropHex) ?? "FFFFFF"
        fontFamily = try values.decodeIfPresent(String.self, forKey: .fontFamily) ?? "System"
        fontWeight = try values.decodeIfPresent(TextWeight.self, forKey: .fontWeight) ?? .semibold
        fontSize = try values.decodeIfPresent(Double.self, forKey: .fontSize) ?? 28
        lineSpacing = try values.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 4
        letterSpacing = try values.decodeIfPresent(Double.self, forKey: .letterSpacing) ?? 0
        textAlignment = try values.decodeIfPresent(TextAlignmentOption.self, forKey: .textAlignment) ?? .center
        symbolName = try values.decodeIfPresent(String.self, forKey: .symbolName) ?? "sparkles"
        width = try values.decodeIfPresent(Double.self, forKey: .width) ?? 0
        height = try values.decodeIfPresent(Double.self, forKey: .height) ?? 0
        opacity = try values.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        isVisible = try values.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        blendMode = try values.decodeIfPresent(LayerBlendMode.self, forKey: .blendMode) ?? .normal
        cornerRadius = try values.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 0
        rotation = try values.decodeIfPresent(Double.self, forKey: .rotation) ?? 0
        zIndex = try values.decodeIfPresent(Double.self, forKey: .zIndex) ?? 0
        isInstallInstruction = try values.decodeIfPresent(Bool.self, forKey: .isInstallInstruction) ?? false
        geometry = try values.decodeIfPresent(VectorGeometry.self, forKey: .geometry)
        fills = try values.decodeIfPresent(PaintStack.self, forKey: .fills)
        stroke = try values.decodeIfPresent(StrokeSettings.self, forKey: .stroke)
        templateRole = try values.decodeIfPresent(LayerTemplateRole.self, forKey: .templateRole)
    }

    /// Fills a pre-schema-6 layer would have had, derived only from legacy fields with IDs derived
    /// from the item ID so repeated migration is byte-for-byte stable. Finder-managed items and image
    /// layers (whose artwork still lives in `customIconPath`) get none.
    var legacyFills: PaintStack? {
        let paintID = PaintIdentity.derivedID(from: id, component: "fill.0")
        switch kind {
        case .text, .symbol:
            return PaintStack([
                labelTextColorIsAutomatic
                    ? .automaticContrast(.standard, id: paintID)
                    : .solid(hex: labelTextHex, id: paintID)
            ])
        case .shape:
            return PaintStack([.solid(hex: labelBackdropHex, id: paintID)])
        case .image:
            guard let customIconPath else { return nil }
            let assetID = PaintIdentity.derivedID(from: id, component: "fill.0.asset")
            return PaintStack([
                .image(
                    ImageAssetPaint(
                        asset: PaintAssetReference(assetID: assetID, path: customIconPath),
                        scaleMode: imageScaleMode
                    ),
                    id: paintID
                )
            ])
        default:
            return nil
        }
    }

    /// Idempotently fills in schema-6 fields a legacy item lacks. Existing values always win.
    mutating func initializeLegacyFillsIfNeeded() {
        if templateRole == nil {
            templateRole = LegacyDesignMigration.templateRole(isInstallInstruction: isInstallInstruction)
        }
        if fills == nil { fills = legacyFills }
    }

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
        case .path: "scribble"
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
    var projectName: String
    var isEdited: Bool
    var volumeName: String
    var style: BackgroundStyle
    var accentHex: String
    var canvasWidth: Double
    var canvasHeight: Double
    var iconSize: Double
    var textSize: Double
    var showGrain: Bool
    var showInstruction: Bool
    var finderBackgroundVisible: Bool
    var finderBackgroundOpacity: Double
    var arrowVisible: Bool
    var arrowOpacity: Double
    var arrowBlendMode: LayerBlendMode
    var arrowStyle: ArrowStyle
    var arrowColorHex: String
    var arrowWidth: Double
    var arrowX: Double
    var arrowY: Double
    var arrowCanvasWidth: Double
    var arrowCanvasHeight: Double
    var finderBackgroundAssetPath: String?
    var finderBackgroundScaleMode: ImageScaleMode
    var finderBackgroundSource: FinderBackgroundSource
    var finderBackgroundColorHex: String
    var finderBackgroundGradientID: String
    var finderBackgroundWebURL: String
    var finderPreviewAppearance: PreviewAppearance
    /// Editor-only workspace styling; never included in the rendered Finder background or DMG.
    var workspaceArtboardSource: WorkspaceArtboardSource
    var workspaceArtboardColorHex: String
    var workspaceArtboardGradientID: String
    var workspaceArtboardAssetPath: String?
    var workspaceArtboardScaleMode: ImageScaleMode
    var workspaceArtboardWebURL: String
    var workspaceArtboardAppearance: PreviewAppearance
    var workspaceGridVisible: Bool
    var items: [CanvasItem]
    /// Schema 6 hierarchy over `items` (plus groups and the pinned Finder Background), front-to-back.
    var layerTree: LayerTree
    /// Schema 6 paints for the Finder background, derived from the legacy source fields until the UI edits them directly.
    var finderBackgroundFills: PaintStack
    /// Schema 6 editor-only workspace paints; never exported.
    var workspaceArtboardFills: PaintStack
    /// Runtime selection across layers, groups, and the Finder Background.
    var selectedLayerIDs: Set<UUID>
    /// Compatibility shim: the selected canvas items only.
    var selectedItemIDs: Set<UUID> {
        get { selectedLayerIDs.intersection(items.lazy.map(\.id)) }
        set { selectedLayerIDs = newValue }
    }
    var selectedItemID: UUID? {
        get {
            let ids = selectedItemIDs
            return ids.count == 1 ? ids.first : nil
        }
        set { selectedItemIDs = newValue.map { Set([$0]) } ?? [] }
    }
    var sourceAppPath: String?
    var sourceAppIsSigned: Bool?
    var allowUnsignedApp: Bool
    var outputFilename: String
    var diskImageFormat: DiskImageFormat
    var diskImageCompression: DiskImageCompression
    var diskFilesystem: DiskFilesystem
    var outputLocationPath: String
    var volumeIconTreatment: VolumeIconTreatment
    var customVolumeIconPath: String?
    var estimatedImageSizeBytes: Int64?

    var exportPrerequisiteIssues: [String] {
        var issues: [String] = []
        if projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append("Enter a project name.")
        }
        if volumeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append("Enter a mounted volume name.")
        }
        if outputFilename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append("Enter an output DMG filename.")
        }
        if !canvasWidth.isFinite || canvasWidth <= 0 || !canvasHeight.isFinite || canvasHeight <= 0
            || canvasWidth * canvasHeight > 4_194_304 {
            issues.append("Choose positive Finder window dimensions totaling no more than 4,194,304 square pixels.")
        }
        if let sourceAppPath {
            let appURL = URL(fileURLWithPath: sourceAppPath)
            var isDirectory: ObjCBool = false
            if appURL.pathExtension.lowercased() != "app"
                || !FileManager.default.fileExists(atPath: appURL.path, isDirectory: &isDirectory)
                || !isDirectory.boolValue
                || !FileManager.default.isReadableFile(atPath: appURL.path)
                || Bundle(url: appURL) == nil {
                issues.append("Select a readable .app application bundle.")
            }
        } else {
            issues.append("Select an application bundle.")
        }
        if !hasReadableApplicationIcon {
            issues.append("Choose a custom application icon or select an app bundle with a readable icon.")
        }
        if let application = items.first(where: { $0.kind == .application }) {
            let lookup = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
            if !layerTree.isEffectivelyVisible(application.id, isLayerVisible: { lookup[$0]?.isVisible ?? true }) {
                issues.append("Show the application layer and its parent groups before exporting.")
            }
        }
        if let path = finderBackgroundAssetPath,
           !FileManager.default.fileExists(atPath: path) {
            issues.append("Replace or remove the missing Finder background asset.")
        }
        if finderBackgroundSource == .web {
            issues.append("Choose a template, color, gradient, or image Finder background; web backgrounds cannot currently be captured for export.")
        }
        if volumeIconTreatment == .custom,
           !(customVolumeIconPath.map { $0.lowercased().hasSuffix(".icns") && FileManager.default.fileExists(atPath: $0) } ?? false) {
            issues.append("Select an existing ICNS file for the custom volume icon.")
        }
        // Image artwork keeps its asset path in `customIconPath`; only Finder items have icons to override.
        if items.contains(where: { $0.customIconPath != nil && !$0.kind.isArtwork }) {
            issues.append("Remove custom Finder item icons; the current builder cannot apply them safely.")
        }
        if items.contains(where: {
            ($0.kind == .file || $0.kind == .folder)
                && !($0.sourcePath.map(FileManager.default.fileExists(atPath:)) ?? false)
        }) {
            issues.append("Replace or remove missing files and folders included in the DMG.")
        }

        if !PaintOwner.finderBackground.capabilities
            .exportBlockingIssues(fill: finderBackgroundFills)
            .isEmpty {
            issues.append("Replace or hide unsupported or missing Finder background fills before exporting.")
        }
        for item in items where item.isVisible && item.kind.isArtwork {
            let isClosed = item.geometry?.isClosed ?? (item.kind != .path)
            let owner = PaintOwner(canvasItemKind: item.kind, isClosedGeometry: isClosed)
            let fill = item.fills ?? item.legacyFills ?? .empty
            if !owner.capabilities.exportBlockingIssues(fill: fill, stroke: item.stroke?.paints).isEmpty {
                issues.append("Replace or hide unsupported or missing paints on ‘\(item.label)’ before exporting.")
            }
        }
        return issues
    }

    var exportPrerequisiteError: String? { exportPrerequisiteIssues.first }

    var diskImageStatus: DiskImageStatus {
        exportPrerequisiteIssues.isEmpty ? .ready : .needsApplication
    }

    var hasReadableApplicationIcon: Bool {
        if let customPath = items.first(where: { $0.kind == .application })?.customIconPath,
           FileManager.default.fileExists(atPath: customPath) {
            return true
        }
        guard let sourceAppPath else { return false }
        return Self.hasReadableApplicationIcon(at: URL(fileURLWithPath: sourceAppPath))
    }

    static func hasReadableApplicationIcon(at appURL: URL) -> Bool {
        guard appURL.pathExtension.lowercased() == "app",
              FileManager.default.isReadableFile(atPath: appURL.path),
              let bundle = Bundle(url: appURL),
              let resources = bundle.resourceURL,
              let iconName = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String else { return false }
        let filename = (iconName as NSString).pathExtension.isEmpty ? "\(iconName).icns" : iconName
        let iconURL = resources.appendingPathComponent(filename)
        return FileManager.default.isReadableFile(atPath: iconURL.path)
            && NSImage(contentsOf: iconURL)?.isValid == true
    }

    init(template: DesignTemplate) {
        name = template.name
        projectName = "Untitled"
        isEdited = false
        volumeName = template.volumeName
        style = template.style
        accentHex = template.accentHex
        canvasWidth = 660
        canvasHeight = 400
        iconSize = 112
        textSize = 15
        showGrain = template.style != .minimal
        showInstruction = true
        finderBackgroundVisible = true
        finderBackgroundOpacity = 1
        arrowVisible = true
        arrowOpacity = 1
        arrowBlendMode = .normal
        arrowStyle = .curved
        arrowColorHex = template.style == .glass || template.style == .aurora ? "FFFFFF" : "1F2024"
        arrowWidth = 2.5
        let appPosition = template.items.first(where: { $0.kind == .application })
        let applicationsPosition = template.items.first(where: { $0.kind == .applicationsLink })
        arrowX = ((appPosition?.x ?? 220) + (applicationsPosition?.x ?? 440)) / 2
        arrowY = min(appPosition?.y ?? 220, applicationsPosition?.y ?? 220) - 6
        arrowCanvasWidth = max(42, (applicationsPosition?.x ?? 440) - (appPosition?.x ?? 220) - 132)
        arrowCanvasHeight = 44
        finderBackgroundAssetPath = nil
        finderBackgroundScaleMode = .fill
        finderBackgroundSource = .template
        finderBackgroundColorHex = "F2F1EE"
        finderBackgroundGradientID = ArtboardGradient.defaultID
        finderBackgroundWebURL = ""
        finderPreviewAppearance = .system
        workspaceArtboardSource = .color
        workspaceArtboardColorHex = "404040"
        workspaceArtboardGradientID = ArtboardGradient.defaultID
        workspaceArtboardAssetPath = nil
        workspaceArtboardScaleMode = .fill
        workspaceArtboardWebURL = ""
        workspaceArtboardAppearance = .system
        workspaceGridVisible = false
        items = template.items
        layerTree = LayerTree()
        finderBackgroundFills = Self.legacyFinderBackgroundFills(
            source: .template,
            style: template.style,
            accentHex: template.accentHex,
            colorHex: "F2F1EE",
            gradientID: ArtboardGradient.defaultID,
            assetPath: nil,
            scaleMode: .fill,
            webURL: "",
            showGrain: template.style != .minimal
        )
        workspaceArtboardFills = Self.legacyWorkspaceArtboardFills(
            source: .color,
            colorHex: "404040",
            gradientID: ArtboardGradient.defaultID,
            assetPath: nil,
            scaleMode: .fill,
            webURL: ""
        )
        selectedLayerIDs = Set(template.items.first.map { [$0.id] } ?? [])
        sourceAppPath = nil
        sourceAppIsSigned = nil
        allowUnsignedApp = false
        outputFilename = Self.defaultOutputFilename(for: template.volumeName)
        diskImageFormat = .compressedReadOnly
        diskImageCompression = .zlib
        diskFilesystem = .apfs
        outputLocationPath = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
            ?? FileManager.default.homeDirectoryForCurrentUser.path
        volumeIconTreatment = .systemDisk
        customVolumeIconPath = nil
        estimatedImageSizeBytes = nil
        synchronizeApplicationItem()
        migrateLegacyLayerModel(materializeInstallArrow: true)
        // New documents use the explicit editor order requested by the layer model: Finder-managed
        // contents first, then the Arrow path, then other flattened artwork, with Background pinned last.
        let finderItemIDs = items.filter { !$0.kind.isArtwork }.map(\.id)
        let arrowIDs = items.filter { $0.templateRole == .installArrow }.map(\.id)
        let otherArtworkIDs = items.filter { $0.kind.isArtwork && $0.templateRole != .installArrow }.map(\.id)
        layerTree = LayerTree(finderItemIDs: finderItemIDs, artworkIDs: arrowIDs + otherArtworkIDs)
        normalizeLayerTree()
    }

    func applyTemplate(_ template: DesignTemplate) {
        name = template.name
        style = template.style
        accentHex = template.accentHex
        showGrain = template.style != .minimal
        arrowColorHex = template.style == .glass || template.style == .aurora ? "FFFFFF" : "1F2024"
        finderBackgroundAssetPath = nil
        finderBackgroundScaleMode = .fill
        finderBackgroundSource = .template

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
        finderBackgroundFills = legacyFinderBackgroundFillsFromCurrentState()
        syncInstallArrowItemFromLegacyFields()
        migrateLegacyLayerModel(materializeInstallArrow: false)
        selectedLayerIDs = Set(items.first(where: { $0.kind == .application }).map { [$0.id] } ?? [])
        isEdited = true
    }

    /// Throwing form of `restore` for callers that surface newer-schema errors to the user.
    func restoreOrThrow(_ configuration: DesignConfiguration, markEdited: Bool = false) throws {
        try DesignSchema.checkCompatibility(configuration.schemaVersion)
        restore(configuration, markEdited: markEdited)
    }

    /// Loads a configuration. Returns the compatibility error (leaving the document untouched) when the
    /// schema is newer than this build supports or invalid. Schema 5 and earlier migrate on load:
    /// the install arrow becomes a path layer, the layer tree is built from `zIndex` order, and
    /// legacy fills are initialized, all with deterministic IDs.
    @discardableResult
    func restore(_ configuration: DesignConfiguration, markEdited: Bool = false) -> DesignSchema.CompatibilityError? {
        do {
            try DesignSchema.checkCompatibility(configuration.schemaVersion)
        } catch let error as DesignSchema.CompatibilityError {
            return error
        } catch {
            return .invalidSchema(configuration.schemaVersion)
        }
        let needsMigration = DesignSchema.needsMigration(configuration.schemaVersion)
        name = configuration.name
        projectName = configuration.projectName ?? configuration.name
        volumeName = configuration.volumeName
        style = configuration.style
        accentHex = configuration.accentHex
        canvasWidth = configuration.canvasWidth
        canvasHeight = configuration.canvasHeight
        iconSize = configuration.iconSize
        textSize = configuration.textSize
        showGrain = configuration.showGrain
        showInstruction = configuration.showInstruction
        finderBackgroundVisible = configuration.backgroundVisible ?? true
        finderBackgroundOpacity = configuration.backgroundOpacity ?? 1
        arrowVisible = configuration.arrowVisible ?? true
        arrowOpacity = configuration.arrowOpacity ?? 1
        arrowBlendMode = configuration.arrowBlendMode ?? .normal
        arrowStyle = configuration.arrowStyle
        arrowColorHex = configuration.arrowColorHex
        arrowWidth = configuration.arrowWidth
        arrowX = configuration.arrowX
        arrowY = configuration.arrowY
        arrowCanvasWidth = configuration.arrowCanvasWidth
        arrowCanvasHeight = configuration.arrowCanvasHeight
        // Legacy artboard-named fields described the Finder background. Keep that meaning when loading.
        finderBackgroundAssetPath = configuration.backgroundAssetPath
        finderBackgroundScaleMode = configuration.backgroundScaleMode
        finderBackgroundSource = configuration.artboardSource
        finderBackgroundColorHex = configuration.artboardColorHex
        finderBackgroundGradientID = configuration.artboardGradientID ?? ArtboardGradient.defaultID
        finderBackgroundWebURL = configuration.webBackgroundURL
        finderPreviewAppearance = configuration.previewAppearance
        workspaceArtboardSource = configuration.workspaceArtboardSource ?? .color
        workspaceArtboardColorHex = configuration.workspaceArtboardColorHex ?? "404040"
        workspaceArtboardGradientID = configuration.workspaceArtboardGradientID ?? ArtboardGradient.defaultID
        workspaceArtboardAssetPath = configuration.workspaceArtboardAssetPath
        workspaceArtboardScaleMode = configuration.workspaceArtboardScaleMode ?? .fill
        workspaceArtboardWebURL = configuration.workspaceArtboardWebURL ?? ""
        workspaceArtboardAppearance = configuration.workspaceArtboardAppearance ?? .system
        workspaceGridVisible = configuration.workspaceGridVisible ?? false
        items = configuration.items
        sourceAppPath = configuration.sourceAppPath
        sourceAppIsSigned = nil
        allowUnsignedApp = configuration.allowUnsignedApp
        outputFilename = configuration.outputFilename ?? Self.defaultOutputFilename(for: configuration.volumeName)
        diskImageFormat = configuration.diskImageFormat ?? .compressedReadOnly
        diskImageCompression = configuration.diskImageCompression ?? .zlib
        diskFilesystem = configuration.diskFilesystem ?? .apfs
        outputLocationPath = configuration.outputLocationPath
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
            ?? FileManager.default.homeDirectoryForCurrentUser.path
        volumeIconTreatment = configuration.volumeIconTreatment ?? .systemDisk
        customVolumeIconPath = configuration.customVolumeIconPath
        estimatedImageSizeBytes = configuration.estimatedImageSizeBytes
        synchronizeApplicationItem()

        let legacyFinderFills = legacyFinderBackgroundFillsFromCurrentState()
        let legacyWorkspaceFills = legacyWorkspaceArtboardFillsFromCurrentState()
        if needsMigration {
            finderBackgroundFills = legacyFinderFills
            workspaceArtboardFills = legacyWorkspaceFills
            migrateLegacyLayerModel(materializeInstallArrow: true)
        } else {
            finderBackgroundFills = Self.relinkingLegacyImage(
                in: configuration.finderBackgroundFills ?? legacyFinderFills,
                owner: LayerTree.finderBackgroundID,
                to: finderBackgroundAssetPath
            )
            workspaceArtboardFills = Self.relinkingLegacyImage(
                in: configuration.workspaceArtboardFills ?? legacyWorkspaceFills,
                owner: Self.workspaceArtboardPaintOwnerID,
                to: workspaceArtboardAssetPath
            )
            for index in items.indices { items[index].initializeLegacyFillsIfNeeded() }
            layerTree = (configuration.layerTree
                ?? LegacyDesignMigration.layerTree(items: items, installArrowID: nil))
                .normalized(layers: layerDescriptors)
        }
        selectedLayerIDs = selectedLayerIDs.intersection(Set(layerTree.nodeIDsInOrder))
        isEdited = markEdited
        return nil
    }

    // MARK: Layer model

    /// Pinned owner ID for workspace artboard paint identities.
    static let workspaceArtboardPaintOwnerID = UUID(uuidString: "D35160F0-0000-4000-8000-000000000005")!
    /// Opacity of the legacy grain overlay, now an explicit grain paint.
    private static let legacyGrainOpacity = 0.15

    private var layerDescriptors: [(id: UUID, role: LayerRole)] {
        items.map { ($0.id, LegacyDesignMigration.layerRole(for: $0.kind)) }
    }

    /// Role map for the current items, for `LayerTree` mutations and validation.
    var layerRoles: LayerRoleMap {
        LegacyDesignMigration.layerRoles(items: items, installArrowID: nil)
    }

    /// Repairs `layerTree` after items were added or removed outside tree-aware code.
    func normalizeLayerTree() {
        layerTree = layerTree.normalized(layers: layerDescriptors)
    }

    private var legacyInstallArrow: LegacyDesignMigration.LegacyArrow {
        LegacyDesignMigration.LegacyArrow(
            style: arrowStyle,
            colorHex: arrowColorHex,
            width: arrowWidth,
            centerX: arrowX,
            centerY: arrowY,
            canvasWidth: arrowCanvasWidth,
            canvasHeight: arrowCanvasHeight,
            opacity: arrowOpacity,
            blendMode: arrowBlendMode,
            isVisible: arrowVisible
        )
    }

    private static func canvasItem(from layer: LegacyDesignMigration.MigratedPathLayer) -> CanvasItem {
        CanvasItem(
            id: layer.id,
            kind: .path,
            label: layer.label,
            x: layer.x,
            y: layer.y,
            width: layer.width,
            height: layer.height,
            opacity: layer.opacity,
            isVisible: layer.isVisible,
            blendMode: layer.blendMode,
            geometry: layer.geometry,
            stroke: layer.stroke,
            templateRole: layer.templateRole
        )
    }

    /// Optionally materializes the legacy install arrow as a path item, initializes legacy fills and
    /// template roles, and rebuilds the tree from legacy order. Idempotent for the arrow.
    private func migrateLegacyLayerModel(materializeInstallArrow: Bool) {
        if materializeInstallArrow,
           !items.contains(where: { $0.id == LegacyDesignMigration.installArrowLayerID }) {
            items.append(Self.canvasItem(from: LegacyDesignMigration.migrateArrow(legacyInstallArrow)))
        }
        for index in items.indices { items[index].initializeLegacyFillsIfNeeded() }
        layerTree = LegacyDesignMigration.layerTree(items: items).normalized(layers: layerDescriptors)
    }

    /// Re-derives the existing install arrow path from the legacy arrow fields (template switches
    /// reset them), keeping its identity and template role.
    private func syncInstallArrowItemFromLegacyFields() {
        guard let index = items.firstIndex(where: { $0.id == LegacyDesignMigration.installArrowLayerID }) else { return }
        let layer = LegacyDesignMigration.migrateArrow(legacyInstallArrow)
        items[index].x = layer.x
        items[index].y = layer.y
        items[index].width = layer.width
        items[index].height = layer.height
        items[index].geometry = layer.geometry
        items[index].stroke = layer.stroke
        items[index].opacity = layer.opacity
        items[index].blendMode = layer.blendMode
        items[index].isVisible = layer.isVisible
        items[index].templateRole = layer.templateRole
    }

    private func legacyFinderBackgroundFillsFromCurrentState() -> PaintStack {
        Self.legacyFinderBackgroundFills(
            source: finderBackgroundSource,
            style: style,
            accentHex: accentHex,
            colorHex: finderBackgroundColorHex,
            gradientID: finderBackgroundGradientID,
            assetPath: finderBackgroundAssetPath,
            scaleMode: finderBackgroundScaleMode,
            webURL: finderBackgroundWebURL,
            showGrain: showGrain
        )
    }

    private func legacyWorkspaceArtboardFillsFromCurrentState() -> PaintStack {
        Self.legacyWorkspaceArtboardFills(
            source: workspaceArtboardSource,
            colorHex: workspaceArtboardColorHex,
            gradientID: workspaceArtboardGradientID,
            assetPath: workspaceArtboardAssetPath,
            scaleMode: workspaceArtboardScaleMode,
            webURL: workspaceArtboardWebURL
        )
    }

    /// The Finder background as paints, back-to-front, with deterministic IDs. The legacy grain
    /// overlay becomes an explicit grain paint above the base.
    static func legacyFinderBackgroundFills(
        source: FinderBackgroundSource,
        style: BackgroundStyle,
        accentHex: String,
        colorHex: String,
        gradientID: String,
        assetPath: String?,
        scaleMode: ImageScaleMode,
        webURL: String,
        showGrain: Bool
    ) -> PaintStack {
        let owner = LayerTree.finderBackgroundID
        let baseID = PaintIdentity.derivedID(from: owner, component: "fill.0")
        var paints: [Paint]
        switch source {
        case .template:
            paints = [.generated(.finderTemplate(style: style, accentHex: accentHex), id: baseID)]
        case .color:
            paints = [.solid(hex: colorHex, id: baseID)]
        case .gradient:
            paints = [.generated(.gradientPreset(id: gradientID), id: baseID)]
        case .image, .desktop:
            paints = [legacyImagePaint(owner: owner, assetPath: assetPath, scaleMode: scaleMode, colorHex: colorHex)]
        case .web:
            paints = [.generated(.webPage(url: webURL), id: baseID)]
        }
        if showGrain {
            paints.append(.generated(
                .grain(),
                id: PaintIdentity.derivedID(from: owner, component: "fill.grain"),
                opacity: legacyGrainOpacity
            ))
        }
        return PaintStack(paints)
    }

    /// The editor workspace as paints. Never includes grain and never participates in export.
    static func legacyWorkspaceArtboardFills(
        source: WorkspaceArtboardSource,
        colorHex: String,
        gradientID: String,
        assetPath: String?,
        scaleMode: ImageScaleMode,
        webURL: String
    ) -> PaintStack {
        let owner = workspaceArtboardPaintOwnerID
        let baseID = PaintIdentity.derivedID(from: owner, component: "fill.0")
        switch source {
        case .color: return PaintStack([.solid(hex: colorHex, id: baseID)])
        case .gradient: return PaintStack([.generated(.gradientPreset(id: gradientID), id: baseID)])
        case .image, .desktop:
            return PaintStack([legacyImagePaint(owner: owner, assetPath: assetPath, scaleMode: scaleMode, colorHex: colorHex)])
        case .web: return PaintStack([.generated(.webPage(url: webURL), id: baseID)])
        }
    }

    /// An image paint for a legacy image/desktop source, or the flat color the legacy renderer showed
    /// when no image was loaded.
    private static func legacyImagePaint(owner: UUID, assetPath: String?, scaleMode: ImageScaleMode, colorHex: String) -> Paint {
        let paintID = PaintIdentity.derivedID(from: owner, component: "fill.0")
        guard let assetPath, !assetPath.isEmpty else { return .solid(hex: colorHex, id: paintID) }
        let asset = PaintAssetReference(assetID: PaintIdentity.derivedID(from: owner, component: "asset.0"), path: assetPath)
        return .image(ImageAssetPaint(asset: asset, scaleMode: scaleMode), id: paintID)
    }

    /// Project packages rewrite the legacy asset path on load; keep the migrated image paint pointing
    /// at the same file. Only paints with the pinned legacy asset ID are touched.
    private static func relinkingLegacyImage(in stack: PaintStack, owner: UUID, to path: String?) -> PaintStack {
        guard let path, !path.isEmpty else { return stack }
        let assetID = PaintIdentity.derivedID(from: owner, component: "asset.0")
        var result = stack
        for index in result.paints.indices {
            guard case .image(var image) = result.paints[index].content, image.asset.assetID == assetID else { continue }
            image.asset.path = path
            result.paints[index].content = .image(image)
        }
        return result
    }

    /// Keeps the single required application layer aligned with the shared application source.
    func synchronizeApplicationItem() {
        let sourceURL = sourceAppPath.map { URL(fileURLWithPath: $0) }
        let displayName = sourceURL?.deletingPathExtension().lastPathComponent ?? "Choose Application"
        if let index = items.firstIndex(where: { $0.kind == .application }) {
            items[index].sourcePath = sourceAppPath
            if sourceURL != nil || ["Your App", "Install", "Aurora App", "Studio App", "Application", "Application Not Selected"].contains(items[index].label) {
                items[index].label = displayName
            }
        } else {
            items.insert(
                CanvasItem(kind: .application, label: displayName, x: 220, y: 220, sourcePath: sourceAppPath),
                at: 0
            )
        }
    }

    static func defaultOutputFilename(for volumeName: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:")
        let safeName = volumeName
            .components(separatedBy: invalid)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(safeName.isEmpty ? "Disk Image" : safeName).dmg"
    }

    func refreshEstimatedImageSize() {
        let paths = items.compactMap(\.sourcePath)
        guard !paths.isEmpty else {
            estimatedImageSizeBytes = nil
            return
        }
        let contentBytes = paths.reduce(Int64.zero) { total, path in
            total + Self.allocatedSize(at: URL(fileURLWithPath: path))
        }
        // Leave room for Finder metadata, the rendered background, and filesystem structures.
        estimatedImageSizeBytes = max(8 * 1_024 * 1_024, contentBytes + 6 * 1_024 * 1_024)
    }

    private static func allocatedSize(at url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        if values.isDirectory != true {
            return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }

        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: []
        ) else { return 0 }

        var total: Int64 = 0
        for case let childURL as URL in enumerator {
            guard let childValues = try? childURL.resourceValues(forKeys: keys), childValues.isDirectory != true else { continue }
            total += Int64(childValues.totalFileAllocatedSize ?? childValues.fileAllocatedSize ?? 0)
        }
        return total
    }

    var configuration: DesignConfiguration {
        DesignConfiguration(
            schemaVersion: DesignSchema.currentVersion,
            name: name,
            projectName: projectName,
            volumeName: volumeName,
            style: style,
            accentHex: accentHex,
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            iconSize: iconSize,
            textSize: textSize,
            showGrain: showGrain,
            showInstruction: showInstruction,
            backgroundVisible: finderBackgroundVisible,
            backgroundOpacity: finderBackgroundOpacity,
            arrowVisible: arrowVisible,
            arrowOpacity: arrowOpacity,
            arrowBlendMode: arrowBlendMode,
            arrowStyle: arrowStyle,
            arrowColorHex: arrowColorHex,
            arrowWidth: arrowWidth,
            arrowX: arrowX,
            arrowY: arrowY,
            arrowCanvasWidth: arrowCanvasWidth,
            arrowCanvasHeight: arrowCanvasHeight,
            backgroundAssetPath: finderBackgroundAssetPath,
            backgroundScaleMode: finderBackgroundScaleMode,
            artboardSource: finderBackgroundSource,
            artboardColorHex: finderBackgroundColorHex,
            webBackgroundURL: finderBackgroundWebURL,
            previewAppearance: finderPreviewAppearance,
            items: items,
            sourceAppPath: sourceAppPath,
            allowUnsignedApp: allowUnsignedApp,
            outputFilename: outputFilename,
            diskImageFormat: diskImageFormat,
            diskImageCompression: diskImageCompression,
            diskFilesystem: diskFilesystem,
            outputLocationPath: outputLocationPath,
            volumeIconTreatment: volumeIconTreatment,
            customVolumeIconPath: customVolumeIconPath,
            estimatedImageSizeBytes: estimatedImageSizeBytes,
            artboardGradientID: finderBackgroundGradientID,
            workspaceArtboardSource: workspaceArtboardSource,
            workspaceArtboardColorHex: workspaceArtboardColorHex,
            workspaceArtboardGradientID: workspaceArtboardGradientID,
            workspaceArtboardAssetPath: workspaceArtboardAssetPath,
            workspaceArtboardScaleMode: workspaceArtboardScaleMode,
            workspaceArtboardWebURL: workspaceArtboardWebURL,
            workspaceArtboardAppearance: workspaceArtboardAppearance,
            workspaceGridVisible: workspaceGridVisible,
            layerTree: layerTree.normalized(layers: layerDescriptors),
            finderBackgroundFills: finderBackgroundFills,
            workspaceArtboardFills: workspaceArtboardFills
        )
    }
}

struct DesignConfiguration: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var name: String
    var projectName: String? = nil
    var volumeName: String
    var style: BackgroundStyle
    var accentHex: String
    var canvasWidth: Double
    var canvasHeight: Double
    var iconSize: Double
    var textSize: Double
    var showGrain: Bool
    var showInstruction: Bool
    var backgroundVisible: Bool? = nil
    var backgroundOpacity: Double? = nil
    var arrowVisible: Bool? = nil
    var arrowOpacity: Double? = nil
    var arrowBlendMode: LayerBlendMode? = nil
    var arrowStyle: ArrowStyle
    var arrowColorHex: String
    var arrowWidth: Double
    var arrowX: Double
    var arrowY: Double
    var arrowCanvasWidth: Double
    var arrowCanvasHeight: Double
    var backgroundAssetPath: String?
    var backgroundScaleMode: ImageScaleMode
    /// Legacy key name: this is the Finder window background source, not the editor workspace.
    var artboardSource: FinderBackgroundSource
    var artboardColorHex: String
    var webBackgroundURL: String
    var previewAppearance: PreviewAppearance
    var items: [CanvasItem]
    var sourceAppPath: String?
    var allowUnsignedApp: Bool
    var outputFilename: String? = nil
    var diskImageFormat: DiskImageFormat? = nil
    var diskImageCompression: DiskImageCompression? = nil
    var diskFilesystem: DiskFilesystem? = nil
    var outputLocationPath: String? = nil
    var volumeIconTreatment: VolumeIconTreatment? = nil
    var customVolumeIconPath: String? = nil
    var estimatedImageSizeBytes: Int64? = nil
    /// Legacy key name: the Finder background gradient. Missing in designs saved before gradients.
    var artboardGradientID: String? = nil
    /// Editor-only workspace values. Nil restores defaults for older designs.
    var workspaceArtboardSource: WorkspaceArtboardSource? = nil
    var workspaceArtboardColorHex: String? = nil
    var workspaceArtboardGradientID: String? = nil
    var workspaceArtboardAssetPath: String? = nil
    var workspaceArtboardScaleMode: ImageScaleMode? = nil
    var workspaceArtboardWebURL: String? = nil
    var workspaceArtboardAppearance: PreviewAppearance? = nil
    /// Schema 5. Missing values migrate to an off grid.
    var workspaceGridVisible: Bool? = nil
    /// Schema 6. Missing in older designs; rebuilt from item order and `zIndex` on load.
    var layerTree: LayerTree? = nil
    /// Schema 6. Missing values are derived from the legacy Finder background fields on load.
    var finderBackgroundFills: PaintStack? = nil
    /// Schema 6. Missing values are derived from the legacy workspace fields on load.
    var workspaceArtboardFills: PaintStack? = nil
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
