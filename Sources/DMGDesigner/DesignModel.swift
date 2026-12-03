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
    case paper
    case glass
    case aurora
    case editorial
    case minimal

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .paper: "Paper"
        case .glass: "Glass"
        case .aurora: "Aurora"
        case .editorial: "Editorial"
        case .minimal: "Minimal"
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

    var displayName: String { BlendModeCatalog.displayName(for: rawValue) }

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

    /// The layer-tree band this kind belongs to.
    var layerRole: LayerRole { isArtwork ? .artwork : .finderItem }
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
    var isAspectRatioLocked: Bool = false
    var opacity: Double = 1
    var isVisible: Bool = true
    var blendMode: LayerBlendMode = .normal
    var cornerRadius: Double = 0
    var rotation: Double = 0
    var isInstallInstruction: Bool = false
    /// Vector geometry for `.path` layers (and the ellipse/rectangle choice for shapes).
    var geometry: VectorGeometry? = nil
    /// Back-to-front fill paints; nil for Finder-managed items and layers without paintable content.
    var fills: PaintStack? = nil
    /// Stroke paints and outline settings for vector layers.
    var stroke: StrokeSettings? = nil
    /// Marks layers that templates treat specially, such as the install arrow.
    var templateRole: LayerTemplateRole? = nil

    private enum CodingKeys: String, CodingKey {
        case id, kind, label, x, y, sourcePath, customIconPath, imageScaleMode
        case labelTextHex, labelTextColorIsAutomatic, labelBackdropHex, fontFamily, fontWeight
        case fontSize, lineSpacing, letterSpacing, textAlignment, symbolName, width, height, isAspectRatioLocked
        case opacity, isVisible, blendMode, cornerRadius, rotation, isInstallInstruction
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
        isAspectRatioLocked: Bool = false,
        opacity: Double = 1,
        isVisible: Bool = true,
        blendMode: LayerBlendMode = .normal,
        cornerRadius: Double = 0,
        rotation: Double = 0,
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
        self.isAspectRatioLocked = isAspectRatioLocked
        self.opacity = opacity
        self.isVisible = isVisible
        self.blendMode = blendMode
        self.cornerRadius = cornerRadius
        self.rotation = rotation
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
        isAspectRatioLocked = try values.decodeIfPresent(Bool.self, forKey: .isAspectRatioLocked) ?? false
        opacity = try values.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        isVisible = try values.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        blendMode = try values.decodeIfPresent(LayerBlendMode.self, forKey: .blendMode) ?? .normal
        cornerRadius = try values.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 0
        rotation = try values.decodeIfPresent(Double.self, forKey: .rotation) ?? 0
        isInstallInstruction = try values.decodeIfPresent(Bool.self, forKey: .isInstallInstruction) ?? false
        geometry = try values.decodeIfPresent(VectorGeometry.self, forKey: .geometry)
        fills = try values.decodeIfPresent(PaintStack.self, forKey: .fills)
        stroke = try values.decodeIfPresent(StrokeSettings.self, forKey: .stroke)
        templateRole = try values.decodeIfPresent(LayerTemplateRole.self, forKey: .templateRole)
    }

    /// Default fills for a newly created layer, derived from its seed color fields with IDs derived
    /// from the item ID so repeated initialization is stable. Finder-managed items and image layers
    /// without artwork get none.
    var defaultFills: PaintStack? {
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

    /// Non-persisted stroke presented by the inspector until the user makes an edit. The paint ID is
    /// derived from the owning item so repeated view updates preserve row identity.
    static func defaultStroke(for itemID: UUID) -> StrokeSettings {
        StrokeSettings.solid(
            hex: "1F2024",
            weight: 2,
            join: .round,
            paintID: PaintIdentity.derivedID(from: itemID, component: "stroke.0")
        )
    }

    var defaultStroke: StrokeSettings {
        Self.defaultStroke(for: id)
    }

    /// Finder draws an item's label itself, always in dark text. A Finder-managed item's `fills` paint
    /// a plate behind that label, which export draws into the Finder background; the plate is part
    /// of the item, not a separate layer.
    var hasLabelPlate: Bool {
        guard !kind.isArtwork, let fills else { return false }
        return !fills.isVisuallyEmpty
    }

    /// Idempotently fills in default paints and the install-instruction role. Existing values win.
    mutating func initializeDefaultFillsIfNeeded() {
        if templateRole == nil, isInstallInstruction { templateRole = .installInstruction }
        if fills == nil { fills = defaultFills }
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
    /// Complete template content, including the install Arrow path layer.
    let items: [CanvasItem]
    /// Layer order over `items`, front-to-back, with the Finder Background pinned last.
    let layerTree: LayerTree
    /// The template's Finder background. Generated templates use their style's artwork plus grain
    /// (`DesignDocument.templateFinderBackgroundFills`); photo templates use an image fill.
    let finderBackgroundFills: PaintStack
    /// Credit for a photo template's picture, shown on its gallery card.
    let photoCredit: PhotoCredit?
}

@Observable
final class DesignDocument {
    var name: String
    var projectName: String
    var isEdited: Bool
    var volumeName: String {
        didSet { synchronizeHeadingText(from: oldValue) }
    }
    /// Template identity; the generated Finder template paint and contrast fallbacks read it.
    var style: BackgroundStyle
    var accentHex: String
    var canvasWidth: Double
    var canvasHeight: Double
    var iconSize: Double
    var textSize: Double
    var showInstruction: Bool
    var finderBackgroundVisible: Bool
    var finderBackgroundOpacity: Double
    var finderPreviewAppearance: PreviewAppearance
    /// Editor-only workspace appearance; never included in the rendered Finder background or DMG.
    var workspaceArtboardAppearance: PreviewAppearance
    var workspaceGridVisible: Bool
    var items: [CanvasItem]
    /// Hierarchy over `items` (plus groups and the pinned Finder Background), front-to-back.
    var layerTree: LayerTree
    /// Back-to-front paints for the exported Finder background.
    var finderBackgroundFills: PaintStack
    /// Editor-only workspace paints; never exported.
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

        if finderBackgroundVisible, finderBackgroundFills.containsVisibleWebPage {
            issues.append("Choose a template, color, gradient, or image Finder background; web backgrounds cannot currently be captured for export.")
        } else if finderBackgroundVisible,
                  !PaintOwner.finderBackground.capabilities
                    .exportBlockingIssues(fill: finderBackgroundFills)
                    .isEmpty {
            issues.append("Replace or hide unsupported or missing Finder background fills before exporting.")
        }
        for item in items where item.isVisible && (item.kind.isArtwork || item.hasLabelPlate) {
            let isClosed = item.geometry?.isClosed ?? (item.kind != .path)
            let owner = PaintOwner(canvasItemKind: item.kind, isClosedGeometry: isClosed)
            let fill = item.fills ?? .empty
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
        showInstruction = true
        finderBackgroundVisible = true
        finderBackgroundOpacity = 1
        finderPreviewAppearance = .system
        workspaceArtboardAppearance = .system
        workspaceGridVisible = false
        items = template.items
        layerTree = template.layerTree
        finderBackgroundFills = template.finderBackgroundFills
        workspaceArtboardFills = Self.defaultWorkspaceArtboardFills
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
        for index in items.indices { items[index].initializeDefaultFillsIfNeeded() }
        synchronizeApplicationItem()
        normalizeLayerTree()
    }

    /// Restyles the document from a template: Finder items and template-role layers (the install
    /// Arrow and instruction) move to the template's placement, missing template layers are added,
    /// and the Finder background is replaced. Other user layers are left alone.
    func applyTemplate(_ template: DesignTemplate) {
        name = template.name
        style = template.style
        accentHex = template.accentHex
        finderBackgroundFills = template.finderBackgroundFills

        for templateItem in template.items {
            let match: Int?
            if let role = templateItem.templateRole {
                match = items.firstIndex(where: { $0.templateRole == role })
            } else if !templateItem.kind.isArtwork {
                match = items.firstIndex(where: { $0.kind == templateItem.kind })
            } else {
                match = items.firstIndex(where: { $0.id == templateItem.id })
            }
            guard let index = match else {
                var added = templateItem
                added.label = templateTextLabel(for: templateItem, in: template)
                added.initializeDefaultFillsIfNeeded()
                items.append(added)
                continue
            }
            items[index].x = templateItem.x
            items[index].y = templateItem.y
            if !templateItem.kind.isArtwork {
                // Label plates belong to the template's background, like its arrow color.
                items[index].fills = templateItem.fills
            }
            if templateItem.kind == .path, items[index].kind == .path {
                items[index].width = templateItem.width
                items[index].height = templateItem.height
                items[index].geometry = templateItem.geometry
                items[index].stroke = templateItem.stroke
            }
            if templateItem.templateRole?.isTemplateText == true, templateItem.kind == .text, items[index].kind == .text {
                if isUneditedTemplateText(items[index]) {
                    items[index].label = templateTextLabel(for: templateItem, in: template)
                }
                items[index].width = templateItem.width
                items[index].height = templateItem.height
                items[index].fontFamily = templateItem.fontFamily
                items[index].fontWeight = templateItem.fontWeight
                items[index].fontSize = templateItem.fontSize
                items[index].letterSpacing = templateItem.letterSpacing
                items[index].lineSpacing = templateItem.lineSpacing
                items[index].textAlignment = templateItem.textAlignment
                items[index].labelTextHex = templateItem.labelTextHex
                items[index].opacity = templateItem.opacity
                // Text colors a template provided follow the new template's palette; picked colors stay.
                if let fills = templateItem.fills, hasTemplateTextColor(items[index]) {
                    items[index].fills = fills
                    items[index].labelTextColorIsAutomatic = templateItem.labelTextColorIsAutomatic
                }
            }
        }
        // Unedited template text the new template doesn't use would only collide with its layout.
        let templateRoles = Set(template.items.compactMap(\.templateRole))
        items.removeAll { item in
            guard let role = item.templateRole, role.isTemplateText, !templateRoles.contains(role) else { return false }
            return isUneditedTemplateText(item)
        }
        normalizeLayerTree()
        selectedLayerIDs = Set(items.first(where: { $0.kind == .application }).map { [$0.id] } ?? [])
        isEdited = true
    }

    /// The text a template's text layer shows in this document. Headings follow the volume name,
    /// keeping the template's capitalization.
    private func templateTextLabel(for templateItem: CanvasItem, in template: DesignTemplate) -> String {
        guard templateItem.templateRole == .heading else { return templateItem.label }
        if templateItem.label == template.volumeName { return volumeName }
        if templateItem.label == template.volumeName.uppercased() { return volumeName.uppercased() }
        return templateItem.label
    }

    /// True while a template text layer's color is automatic or still one a template gave that role
    /// (such as a photo template's fixed white), so a template switch may recolor it.
    private func hasTemplateTextColor(_ item: CanvasItem) -> Bool {
        guard let fills = item.fills else { return true }
        if fills.soleAutomaticContrast != nil { return true }
        let colors = fills.paints.map(\.content)
        return TemplateCatalog.templates.contains { template in
            template.items.contains { $0.templateRole == item.templateRole && $0.fills?.paints.map(\.content) == colors }
        }
    }

    /// True while a template text layer still shows template-provided text, so template switches and
    /// volume renames may replace it without discarding the user's words.
    private func isUneditedTemplateText(_ item: CanvasItem) -> Bool {
        guard let role = item.templateRole, role.isTemplateText else { return false }
        if role == .heading, item.label == volumeName || item.label == volumeName.uppercased() { return true }
        return TemplateCatalog.templates.contains { template in
            template.items.contains { $0.templateRole == role && $0.label == item.label }
        }
    }

    /// Throwing form of `restore` for callers that surface schema errors to the user.
    func restoreOrThrow(_ configuration: DesignConfiguration, markEdited: Bool = false) throws {
        if let error = restore(configuration, markEdited: markEdited) { throw error }
    }

    /// Loads a current-schema configuration. Returns the compatibility error (leaving the document
    /// untouched) for any other schema; older designs are not migrated.
    @discardableResult
    func restore(_ configuration: DesignConfiguration, markEdited: Bool = false) -> DesignSchema.CompatibilityError? {
        do {
            try DesignSchema.checkCompatibility(configuration.schemaVersion)
        } catch let error as DesignSchema.CompatibilityError {
            return error
        } catch {
            return .invalidSchema(configuration.schemaVersion)
        }
        name = configuration.name
        projectName = configuration.projectName ?? configuration.name
        volumeName = configuration.volumeName
        style = configuration.style
        accentHex = configuration.accentHex
        canvasWidth = configuration.canvasWidth
        canvasHeight = configuration.canvasHeight
        iconSize = configuration.iconSize
        textSize = configuration.textSize
        showInstruction = configuration.showInstruction
        finderBackgroundVisible = configuration.backgroundVisible ?? true
        finderBackgroundOpacity = configuration.backgroundOpacity ?? 1
        finderPreviewAppearance = configuration.previewAppearance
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
        finderBackgroundFills = configuration.finderBackgroundFills
        workspaceArtboardFills = configuration.workspaceArtboardFills ?? Self.defaultWorkspaceArtboardFills
        for index in items.indices { items[index].initializeDefaultFillsIfNeeded() }
        layerTree = configuration.layerTree.normalized(layers: layerDescriptors)
        selectedLayerIDs = selectedLayerIDs.intersection(Set(layerTree.nodeIDsInOrder))
        isEdited = markEdited
        return nil
    }

    // MARK: Layer model

    /// Pinned owner ID for workspace artboard paint identities.
    static let workspaceArtboardPaintOwnerID = UUID(uuidString: "D35160F0-0000-4000-8000-000000000005")!
    /// Opacity of the template grain paint layered over generated Finder artwork.
    static let templateGrainOpacity = 0.15

    private var layerDescriptors: [(id: UUID, role: LayerRole)] {
        items.map { ($0.id, $0.kind.layerRole) }
    }

    /// Role map for the current items, for `LayerTree` mutations and validation.
    var layerRoles: LayerRoleMap {
        LayerRoleMap(items.map { ($0.id, $0.kind.layerRole) }, uniquingKeysWith: { first, _ in first })
    }

    /// Repairs `layerTree` after items were added or removed outside tree-aware code.
    func normalizeLayerTree() {
        layerTree = layerTree.normalized(layers: layerDescriptors)
    }

    /// A template's Finder background paints, back-to-front, with deterministic IDs.
    static func templateFinderBackgroundFills(style: BackgroundStyle, accentHex: String) -> PaintStack {
        let owner = LayerTree.finderBackgroundID
        var paints: [Paint] = [
            .generated(
                .finderTemplate(style: style, accentHex: accentHex),
                id: PaintIdentity.derivedID(from: owner, component: "fill.0")
            )
        ]
        if style != .minimal && style != .paper {
            paints.append(.generated(
                .grain(),
                id: PaintIdentity.derivedID(from: owner, component: "fill.grain"),
                opacity: templateGrainOpacity
            ))
        }
        return PaintStack(paints)
    }

    /// The default editor workspace: a flat neutral gray. Never exported.
    static var defaultWorkspaceArtboardFills: PaintStack {
        PaintStack([.solid(hex: "404040", id: PaintIdentity.derivedID(from: workspaceArtboardPaintOwnerID, component: "fill.0"))])
    }

    /// Heading text that still shows the volume name follows a rename, keeping its capitalization.
    private func synchronizeHeadingText(from oldName: String) {
        guard oldName != volumeName else { return }
        for index in items.indices where items[index].templateRole == .heading {
            if items[index].label == oldName {
                items[index].label = volumeName
            } else if items[index].label == oldName.uppercased() {
                items[index].label = volumeName.uppercased()
            }
        }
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
            showInstruction: showInstruction,
            backgroundVisible: finderBackgroundVisible,
            backgroundOpacity: finderBackgroundOpacity,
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
            workspaceArtboardAppearance: workspaceArtboardAppearance,
            workspaceGridVisible: workspaceGridVisible,
            layerTree: layerTree.normalized(layers: layerDescriptors),
            finderBackgroundFills: finderBackgroundFills,
            workspaceArtboardFills: workspaceArtboardFills
        )
    }
}

private extension PaintStack {
    /// The automatic-contrast color of a stack that is exactly one such paint, as template text uses.
    var soleAutomaticContrast: AutomaticContrastColor? {
        guard paints.count == 1, case .solid(let solid) = paints[0].content,
              case .automaticContrast(let automatic) = solid.color else { return nil }
        return automatic
    }
}

/// The persisted design schema. Only the current schema loads; older designs are rejected rather
/// than migrated.
enum DesignSchema {
    /// Hierarchical layer tree, vector path layers, paint stacks, and template text as editable
    /// layers (generated Finder backgrounds no longer draw text).
    static let currentVersion = 7

    enum CompatibilityError: Error, Equatable, LocalizedError {
        case newerSchema(found: Int, supported: Int)
        case olderSchema(found: Int, supported: Int)
        case invalidSchema(Int)
        /// A template style this version no longer includes, such as the retired "blueprint".
        case unknownTemplateStyle(String)

        var errorDescription: String? {
            switch self {
            case .newerSchema(let found, let supported):
                "This design was saved by a newer version of DMG Studio (schema \(found)); this version supports schema \(supported)."
            case .olderSchema(let found, let supported):
                "This design was saved by an older version of DMG Studio (schema \(found)) and can no longer be opened; this version supports schema \(supported) only."
            case .invalidSchema(let version):
                "This design has an invalid schema version (\(version))."
            case .unknownTemplateStyle(let style):
                "This design uses the \u{201C}\(style)\u{201D} template style, which this version of DMG Studio no longer includes."
            }
        }
    }

    /// Accepts exactly the current schema so nothing is silently dropped or reinterpreted.
    static func checkCompatibility(_ version: Int) throws {
        guard version >= 1 else { throw CompatibilityError.invalidSchema(version) }
        guard version <= currentVersion else {
            throw CompatibilityError.newerSchema(found: version, supported: currentVersion)
        }
        guard version == currentVersion else {
            throw CompatibilityError.olderSchema(found: version, supported: currentVersion)
        }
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
    var showInstruction: Bool
    var backgroundVisible: Bool? = nil
    var backgroundOpacity: Double? = nil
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
    /// Editor-only workspace values.
    var workspaceArtboardAppearance: PreviewAppearance? = nil
    var workspaceGridVisible: Bool? = nil
    var layerTree: LayerTree
    var finderBackgroundFills: PaintStack
    /// Editor-only; omitted from exports that exclude editor assets.
    var workspaceArtboardFills: PaintStack? = nil

    private struct SchemaProbe: Decodable {
        var schemaVersion: Int
        var style: String?
    }

    /// Decodes a saved design, checking the schema version and template style first so unsupported
    /// designs fail with a clear compatibility error instead of a generic decoding error. A retired
    /// style is rejected rather than silently remapped to another template.
    static func decode(from data: Data) throws -> DesignConfiguration {
        let probe = try JSONDecoder().decode(SchemaProbe.self, from: data)
        try DesignSchema.checkCompatibility(probe.schemaVersion)
        if let style = probe.style, BackgroundStyle(rawValue: style) == nil {
            throw DesignSchema.CompatibilityError.unknownTemplateStyle(style)
        }
        return try JSONDecoder().decode(DesignConfiguration.self, from: data)
    }
}

extension PaintStack {
    /// A visible, non-transparent live web page paint, which cannot be captured for export.
    var containsVisibleWebPage: Bool {
        renderablePaints.contains { paint in
            if case .generated(let generated) = paint.content { return generated.generator == .webPage }
            return false
        }
    }

    /// Path of the topmost renderable image paint's asset, used for contrast sampling.
    var topImageAssetPath: String? {
        for paint in renderablePaints.reversed() {
            if case .image(let image) = paint.content { return image.asset.path }
        }
        return nil
    }
}

extension FinderBackgroundContrast {
    /// Estimates the color under (`x`, `y`) from the topmost renderable base paint. Grain overlays
    /// are skipped; image and web paints defer to `sampleImage` (for images) or fall through to the
    /// paint beneath. Returns white, the preview's base, when nothing opaque is found.
    static func approximateHex(
        fills: PaintStack,
        style: BackgroundStyle,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        sampleImage: (PaintAssetReference) -> String? = { _ in nil }
    ) -> String {
        for paint in fills.renderablePaints.reversed() {
            switch paint.content {
            case .solid(let solid):
                if case .literal(let color) = solid.color { return color.hex }
            case .gradient(let gradient):
                let amount = min(1, max(0, (x / max(width, 1) + y / max(height, 1)) / 2))
                return gradient.color(at: amount).hex
            case .image(let image):
                if let sampled = sampleImage(image.asset) { return sampled }
            case .generated(let generated):
                switch generated.generator {
                case .finderTemplate:
                    return approximateHex(
                        source: .template, style: generated.templateStyle ?? style, colorHex: "FFFFFF",
                        gradientID: ArtboardGradient.defaultID, x: x, y: y, width: width, height: height
                    )
                case .gradientPreset:
                    return approximateHex(
                        source: .gradient, style: style, colorHex: "FFFFFF",
                        gradientID: generated.gradientPresetID ?? ArtboardGradient.defaultID,
                        x: x, y: y, width: width, height: height
                    )
                default:
                    continue
                }
            case .unsupported:
                continue
            }
        }
        return "FFFFFF"
    }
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
