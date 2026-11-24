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
        case .curved: "Curved"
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
    case normal, multiply, screen, overlay

    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }

    var swiftUIValue: BlendMode {
        switch self {
        case .normal: .normal
        case .multiply: .multiply
        case .screen: .screen
        case .overlay: .overlay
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

    private enum CodingKeys: String, CodingKey {
        case id, kind, label, x, y, sourcePath, customIconPath, imageScaleMode
        case labelTextHex, labelTextColorIsAutomatic, labelBackdrop, labelBackdropHex, fontFamily, fontWeight
        case fontSize, lineSpacing, letterSpacing, textAlignment, symbolName, width, height
        case opacity, isVisible, blendMode, cornerRadius, rotation, zIndex, isInstallInstruction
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
        isInstallInstruction: Bool = false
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
    var selectedItemIDs: Set<UUID>
    var selectedItemID: UUID? {
        get { selectedItemIDs.count == 1 ? selectedItemIDs.first : nil }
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
        if items.contains(where: { $0.customIconPath != nil }) {
            issues.append("Remove custom Finder item icons; the current builder cannot apply them safely.")
        }
        if items.contains(where: {
            ($0.kind == .file || $0.kind == .folder)
                && !($0.sourcePath.map(FileManager.default.fileExists(atPath:)) ?? false)
        }) {
            issues.append("Replace or remove missing files and folders included in the DMG.")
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
        selectedItemIDs = Set(template.items.first.map { [$0.id] } ?? [])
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
        selectedItemIDs = Set(items.first(where: { $0.kind == .application }).map { [$0.id] } ?? [])
        isEdited = true
    }

    func restore(_ configuration: DesignConfiguration, markEdited: Bool = false) {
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
        selectedItemIDs = selectedItemIDs.intersection(Set(items.map(\.id)))
        isEdited = markEdited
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
            schemaVersion: 5,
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
            workspaceGridVisible: workspaceGridVisible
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
