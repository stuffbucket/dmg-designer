import Foundation

// Which paints each owner accepts, how they are masked, and which paints block export.
//
// Inspectors and the paint editor read these descriptors instead of switching on layer kinds, so
// future paint types (video, pattern, noise, library styles, generated images) are added by
// extending `PaintKind` and the generated-paint catalog rather than by changing inspector structure.

// MARK: - Paint kinds

/// Every paint kind the model knows about, including planned kinds that are not yet editable.
enum PaintKind: String, CaseIterable, Identifiable, Sendable {
    case solid
    case gradient
    case image
    case generated
    // Planned extension points; no paint content exists for these yet.
    case video
    case pattern
    case noise
    case libraryStyle
    case generatedImage

    var id: String { rawValue }

    var descriptor: PaintKindDescriptor { PaintKindDescriptor.descriptor(for: self) }
}

enum PaintKindAvailability: Sendable, Equatable {
    /// Implemented: can be created, edited, rendered, and exported.
    case available
    /// Reserved: modeled for forward compatibility but cannot be created yet.
    case planned
}

struct PaintKindDescriptor: Identifiable, Sendable, Equatable {
    let kind: PaintKind
    let displayName: String
    let systemImage: String
    let availability: PaintKindAvailability

    var id: PaintKind { kind }
    var isAvailable: Bool { availability == .available }

    static func descriptor(for kind: PaintKind) -> PaintKindDescriptor {
        switch kind {
        case .solid: PaintKindDescriptor(kind: kind, displayName: "Solid", systemImage: "square.fill", availability: .available)
        case .gradient: PaintKindDescriptor(kind: kind, displayName: "Gradient", systemImage: "square.bottomhalf.filled", availability: .available)
        case .image: PaintKindDescriptor(kind: kind, displayName: "Image", systemImage: "photo", availability: .available)
        case .generated: PaintKindDescriptor(kind: kind, displayName: "Generated", systemImage: "wand.and.stars", availability: .available)
        case .video: PaintKindDescriptor(kind: kind, displayName: "Video", systemImage: "film", availability: .planned)
        case .pattern: PaintKindDescriptor(kind: kind, displayName: "Pattern", systemImage: "square.grid.3x3.fill", availability: .planned)
        case .noise: PaintKindDescriptor(kind: kind, displayName: "Noise", systemImage: "circle.dotted", availability: .planned)
        case .libraryStyle: PaintKindDescriptor(kind: kind, displayName: "Library Style", systemImage: "books.vertical", availability: .planned)
        case .generatedImage: PaintKindDescriptor(kind: kind, displayName: "Generated Image", systemImage: "sparkles.rectangle.stack", availability: .planned)
        }
    }

    static var available: [PaintKindDescriptor] { PaintKind.allCases.map(descriptor(for:)).filter(\.isAvailable) }
}

extension PaintContent {
    /// The paint kind, or nil for content this version cannot interpret.
    var kind: PaintKind? {
        switch self {
        case .solid: .solid
        case .gradient: .gradient
        case .image: .image
        case .generated: .generated
        case .unsupported: nil
        }
    }
}

// MARK: - Generated paint catalog

/// Describes a generator: how it is labeled, whether it renders, whether export can capture it, and
/// whether it can be converted to an editable gradient.
struct GeneratedPaintDescriptor: Sendable, Equatable {
    let generator: GeneratedPaintGenerator
    let displayName: String
    let systemImage: String
    /// This version has a renderer for the generator.
    let isRenderable: Bool
    /// The generator can be flattened into the exported Finder background.
    let isCapturable: Bool
    let isConvertibleToGradient: Bool

    var isSupported: Bool { isRenderable }
}

enum GeneratedPaintCatalog {
    static let builtIn: [GeneratedPaintDescriptor] = [
        GeneratedPaintDescriptor(
            generator: .finderTemplate, displayName: "Template Artwork", systemImage: "rectangle.on.rectangle",
            isRenderable: true, isCapturable: true, isConvertibleToGradient: false
        ),
        GeneratedPaintDescriptor(
            generator: .gradientPreset, displayName: "Gradient Preset", systemImage: "camera.filters",
            isRenderable: true, isCapturable: true, isConvertibleToGradient: true
        ),
        GeneratedPaintDescriptor(
            generator: .grain, displayName: "Grain", systemImage: "circle.grid.3x3",
            isRenderable: true, isCapturable: true, isConvertibleToGradient: false
        ),
        GeneratedPaintDescriptor(
            generator: .webPage, displayName: "Web Page", systemImage: "globe",
            isRenderable: true, isCapturable: false, isConvertibleToGradient: false
        ),
    ]

    /// Built-in descriptor, or an unsupported placeholder that preserves the unknown generator.
    static func descriptor(for generator: GeneratedPaintGenerator) -> GeneratedPaintDescriptor {
        builtIn.first { $0.generator == generator } ?? GeneratedPaintDescriptor(
            generator: generator,
            displayName: "Unsupported Generator",
            systemImage: "questionmark.square.dashed",
            isRenderable: false,
            isCapturable: false,
            isConvertibleToGradient: false
        )
    }

    /// An editable diagonal gradient approximating a generator, where one exists. Gradient presets keep
    /// their three corner colors; the soft highlight band is not representable and is dropped.
    static func convertedToGradient(_ generated: GeneratedPaint, stopIDs: [UUID]? = nil) -> GradientPaint? {
        guard generated.generator == .gradientPreset, let presetID = generated.gradientPresetID else { return nil }
        let preset = ArtboardGradient.preset(id: presetID)
        let colors = preset.colors.compactMap { PaintColor(hex: $0) }
        guard colors.count >= GradientPaint.minimumStopCount else { return nil }
        let step = 1 / Double(colors.count - 1)
        let stops = colors.enumerated().map { index, color in
            PaintGradientStop(
                id: stopIDs.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? UUID(),
                position: Double(index) * step,
                color: color
            )
        }
        return GradientPaint(
            kind: .linear,
            handles: GradientHandles(origin: .zero, primary: PaintPoint(x: 1, y: 1), secondary: PaintPoint(x: 1, y: -1)),
            stops: stops
        )
    }
}

// MARK: - Source catalog

/// A concrete choice in the Fill source selector. Presets are distinct choices so the selector always
/// describes the exact source being edited rather than only its broad paint kind.
enum PaintSource: Hashable, Sendable, Identifiable {
    case templateArtwork
    case solid
    case customGradient
    case gradientPreset(String)
    case image
    case grain
    case web

    var id: String {
        switch self {
        case .templateArtwork: "templateArtwork"
        case .solid: "solid"
        case .customGradient: "customGradient"
        case .gradientPreset(let id): "gradientPreset.\(id)"
        case .image: "image"
        case .grain: "grain"
        case .web: "web"
        }
    }
}

enum PaintSourceGroup: Int, CaseIterable, Sendable {
    case templateArtwork, solid, gradient, image, effects, web

    var displayName: String {
        switch self {
        case .templateArtwork: "Template Artwork"
        case .solid: "Solid"
        case .gradient: "Gradient"
        case .image: "Image"
        case .effects: "Effects"
        case .web: "Web"
        }
    }
}

struct PaintSourceDescriptor: Identifiable, Hashable, Sendable {
    let source: PaintSource
    let group: PaintSourceGroup
    let displayName: String
    let systemImage: String

    var id: PaintSource { source }
}

enum PaintSourceCatalog {
    /// Sources in the order used by both the add menu and the exact source selector.
    static func sources(for capabilities: PaintRoleCapabilities) -> [PaintSourceDescriptor] {
        guard capabilities.isSupported else { return [] }
        var result: [PaintSourceDescriptor] = []
        if capabilities.allowedGenerators.contains(.finderTemplate) {
            result.append(PaintSourceDescriptor(
                source: .templateArtwork,
                group: .templateArtwork,
                displayName: "Template Artwork",
                systemImage: "rectangle.on.rectangle"
            ))
        }
        if capabilities.allowedKinds.contains(.solid) {
            result.append(PaintSourceDescriptor(source: .solid, group: .solid, displayName: "Solid", systemImage: "square.fill"))
        }
        if capabilities.allowedKinds.contains(.gradient) {
            result.append(PaintSourceDescriptor(
                source: .customGradient,
                group: .gradient,
                displayName: "Custom Gradient",
                systemImage: "square.bottomhalf.filled"
            ))
        }
        if capabilities.allowedKinds.contains(.gradient)
            || capabilities.allowedGenerators.contains(.gradientPreset) {
            result += ArtboardGradient.presets.map { preset in
                PaintSourceDescriptor(
                    source: .gradientPreset(preset.id),
                    group: .gradient,
                    displayName: preset.name,
                    systemImage: "camera.filters"
                )
            }
        }
        if capabilities.allowedKinds.contains(.image) {
            result.append(PaintSourceDescriptor(source: .image, group: .image, displayName: "Image", systemImage: "photo"))
        }
        if capabilities.allowedGenerators.contains(.grain) {
            result.append(PaintSourceDescriptor(source: .grain, group: .effects, displayName: "Grain", systemImage: "circle.grid.3x3"))
        }
        if capabilities.allowedGenerators.contains(.webPage) {
            result.append(PaintSourceDescriptor(source: .web, group: .web, displayName: "Web Page", systemImage: "globe"))
        }
        return result
    }

    static func source(for content: PaintContent) -> PaintSource? {
        switch content {
        case .solid: .solid
        case .gradient: .customGradient
        case .image: .image
        case .generated(let generated):
            switch generated.generator {
            case .finderTemplate: .templateArtwork
            case .gradientPreset: .gradientPreset(generated.gradientPresetID ?? ArtboardGradient.defaultID)
            case .grain: .grain
            case .webPage: .web
            default: nil
            }
        case .unsupported: nil
        }
    }

    /// Creates a source in the representation supported by this owner. Gradient presets remain
    /// generated sources for backgrounds that support them, and become editable gradients elsewhere.
    static func makePaint(
        source: PaintSource,
        for capabilities: PaintRoleCapabilities,
        imageAsset: PaintAssetReference? = nil
    ) -> Paint? {
        switch source {
        case .templateArtwork:
            guard capabilities.allowedGenerators.contains(.finderTemplate) else { return nil }
            return .generated(.finderTemplate(style: .minimal, accentHex: "4E7BFB"))
        case .solid:
            guard capabilities.allowedKinds.contains(.solid) else { return nil }
            return .solid(hex: "D9D9D9")
        case .customGradient:
            guard capabilities.allowedKinds.contains(.gradient) else { return nil }
            return .gradient(GradientPaint(
                kind: .linear,
                from: PaintColor(hex: "D9D9D9") ?? .white,
                to: PaintColor(hex: "737373") ?? .black
            ))
        case .gradientPreset(let id):
            if capabilities.allowedGenerators.contains(.gradientPreset) {
                return .generated(.gradientPreset(id: id))
            }
            guard capabilities.allowedKinds.contains(.gradient),
                  let gradient = GeneratedPaintCatalog.convertedToGradient(.gradientPreset(id: id)) else {
                return nil
            }
            return .gradient(gradient)
        case .image:
            guard capabilities.allowedKinds.contains(.image) else { return nil }
            return imageAsset.map { .image(ImageAssetPaint(asset: $0)) }
        case .grain:
            guard capabilities.allowedGenerators.contains(.grain) else { return nil }
            return .generated(.grain(), opacity: 0.15, blendMode: .multiply)
        case .web:
            guard capabilities.allowedGenerators.contains(.webPage) else { return nil }
            return .generated(.webPage(url: "https://"))
        }
    }
}

// MARK: - Owners

enum PaintRole: String, CaseIterable, Identifiable, Sendable {
    case fill, stroke

    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
}

/// The kind of object a paint stack belongs to.
enum PaintOwner: String, CaseIterable, Identifiable, Sendable {
    case closedShape
    case openPath
    case text
    case symbol
    case imageLayer
    case finderBackground
    case workspaceArtboard
    /// Applications, the Applications link, files, folders, and symlinks: Finder draws their icons and
    /// labels. Their fill paints the label plate drawn into the Finder background.
    case finderManagedItem

    var id: String { rawValue }

    /// Maps a canvas layer to its paint owner. Vector-bearing kinds use `isClosedGeometry` to choose
    /// between closed-shape fills and open-path strokes.
    init(canvasItemKind kind: CanvasItemKind, isClosedGeometry: Bool = true) {
        if !kind.isArtwork {
            self = .finderManagedItem
        } else if kind == .text {
            self = .text
        } else if kind == .symbol {
            self = .symbol
        } else if kind == .image {
            self = .imageLayer
        } else {
            self = isClosedGeometry ? .closedShape : .openPath
        }
    }

    var capabilities: PaintOwnerCapabilities { PaintOwnerCapabilities.capabilities(for: self) }
}

/// How a fill stack is clipped to its owner.
enum PaintMasking: Sendable, Equatable {
    /// Clipped to the owner's closed geometry.
    case geometry
    /// Masked by rendered glyphs (text and SF Symbols).
    case glyphs
    /// Fills the owner's whole rectangular bounds (backgrounds, image layers).
    case bounds
}

struct PaintRoleCapabilities: Sendable, Equatable {
    let isSupported: Bool
    let allowedKinds: Set<PaintKind>
    /// Generators offered for `.generated` paints; empty when generated paints are not allowed.
    let allowedGenerators: Set<GeneratedPaintGenerator>
    let allowsAutomaticColor: Bool
    /// The backmost paint must be of this kind (image layers keep an image base paint).
    let requiredBaseKind: PaintKind?
    /// Shown in place of the section when `isSupported` is false.
    let unsupportedExplanation: String?

    static func unsupported(_ explanation: String) -> PaintRoleCapabilities {
        PaintRoleCapabilities(
            isSupported: false,
            allowedKinds: [],
            allowedGenerators: [],
            allowsAutomaticColor: false,
            requiredBaseKind: nil,
            unsupportedExplanation: explanation
        )
    }

    /// Kinds that can be added now, in menu order.
    var addableKinds: [PaintKindDescriptor] {
        PaintKind.allCases.filter { allowedKinds.contains($0) }.map(\.descriptor).filter(\.isAvailable)
    }

    func allows(_ content: PaintContent) -> Bool {
        guard isSupported, let kind = content.kind, allowedKinds.contains(kind) else { return false }
        switch content {
        case .solid(let solid):
            return allowsAutomaticColor || !solid.color.isAutomatic
        case .generated(let generated):
            return allowedGenerators.contains(generated.generator)
        default:
            return true
        }
    }

    func hasRequiredBase(in stack: PaintStack) -> Bool {
        guard let requiredBaseKind else { return true }
        return stack.paints.first?.content.kind == requiredBaseKind
    }

    func isRequiredBasePaint(_ id: UUID, in stack: PaintStack) -> Bool {
        requiredBaseKind != nil && stack.paints.first?.id == id && hasRequiredBase(in: stack)
    }

    /// Applies a proposed stack mutation only when it preserves (or repairs) the owner's base invariant.
    @discardableResult
    func mutateStack(_ stack: inout PaintStack, _ mutation: (inout PaintStack) -> Void) -> Bool {
        var candidate = stack
        mutation(&candidate)
        guard hasRequiredBase(in: candidate) else { return false }
        stack = candidate
        return true
    }
}

struct PaintOwnerCapabilities: Sendable, Equatable {
    let owner: PaintOwner
    let fill: PaintRoleCapabilities
    let stroke: PaintRoleCapabilities
    let fillMasking: PaintMasking

    subscript(role: PaintRole) -> PaintRoleCapabilities {
        switch role {
        case .fill: fill
        case .stroke: stroke
        }
    }

    static let finderManagedExplanation =
        "Finder draws application, file, folder, and link icons itself, so they can't have strokes."

    static func capabilities(for owner: PaintOwner) -> PaintOwnerCapabilities {
        let editable: Set<PaintKind> = [.solid, .gradient, .image]
        let backgroundGenerators: Set<GeneratedPaintGenerator> = [.finderTemplate, .gradientPreset, .grain, .webPage]

        func role(
            _ kinds: Set<PaintKind>,
            generators: Set<GeneratedPaintGenerator> = [],
            automatic: Bool = false,
            base: PaintKind? = nil
        ) -> PaintRoleCapabilities {
            PaintRoleCapabilities(
                isSupported: true,
                allowedKinds: kinds,
                allowedGenerators: generators,
                allowsAutomaticColor: automatic,
                requiredBaseKind: base,
                unsupportedExplanation: nil
            )
        }

        switch owner {
        case .closedShape:
            return PaintOwnerCapabilities(owner: owner, fill: role(editable), stroke: role(editable), fillMasking: .geometry)
        case .openPath:
            return PaintOwnerCapabilities(
                owner: owner,
                fill: .unsupported("Open paths have no interior to fill. Close the path or use strokes."),
                stroke: role(editable),
                fillMasking: .geometry
            )
        case .text, .symbol:
            return PaintOwnerCapabilities(
                owner: owner,
                fill: role(editable, automatic: true),
                stroke: .unsupported("Strokes aren't available for \(owner == .text ? "text" : "symbols")."),
                fillMasking: .glyphs
            )
        case .imageLayer:
            return PaintOwnerCapabilities(
                owner: owner,
                fill: role(editable, base: .image),
                stroke: .unsupported("Strokes aren't available for image layers."),
                fillMasking: .bounds
            )
        case .finderBackground:
            return PaintOwnerCapabilities(
                owner: owner,
                fill: role(editable.union([.generated]), generators: backgroundGenerators),
                stroke: .unsupported("Backgrounds don't have strokes."),
                fillMasking: .bounds
            )
        case .workspaceArtboard:
            return PaintOwnerCapabilities(
                owner: owner,
                fill: role(editable.union([.generated]), generators: [.gradientPreset, .webPage]),
                stroke: .unsupported("Backgrounds don't have strokes."),
                fillMasking: .bounds
            )
        case .finderManagedItem:
            return PaintOwnerCapabilities(
                owner: owner,
                fill: role(editable),
                stroke: .unsupported(finderManagedExplanation),
                fillMasking: .bounds
            )
        }
    }

    /// Whether `owner` participates in the exported Finder background (the workspace never does).
    var isExported: Bool { owner != .workspaceArtboard }
}

// MARK: - Validation

struct PaintIssue: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// The paint's type or values are unknown to this version.
        case unsupportedContent(type: String)
        /// The owner does not accept this paint kind, generator, or automatic color.
        case notAllowedForOwner
        /// A known generator that cannot be captured into the exported background (e.g. web pages).
        case notCapturable(GeneratedPaintGenerator)
        /// A generator this version has no renderer for.
        case unsupportedGenerator(GeneratedPaintGenerator)
        /// The image file is missing or unreadable.
        case missingAsset(path: String)
        /// The required base paint (e.g. an image layer's image) is missing.
        case missingBasePaint(PaintKind)
    }

    let paintID: UUID?
    let role: PaintRole
    let kind: Kind
    /// Whether the paint is visible; hidden paints never block export.
    let isVisible: Bool

    var message: String {
        switch kind {
        case .unsupportedContent(let type):
            "A \(type) \(role.rawValue) was created by a newer version and can't be shown."
        case .notAllowedForOwner:
            "This \(role.rawValue) type isn't available for this layer."
        case .notCapturable(let generator):
            "\(GeneratedPaintCatalog.descriptor(for: generator).displayName) \(role.rawValue)s can't be captured for export."
        case .unsupportedGenerator(let generator):
            "The \(generator.rawValue) \(role.rawValue) was created by a newer version and can't be shown."
        case .missingAsset(let path):
            "Replace or remove the missing image \((path as NSString).lastPathComponent)."
        case .missingBasePaint(let kind):
            "Add a \(kind.descriptor.displayName.lowercased()) \(role.rawValue) at the bottom of the stack."
        }
    }
}

extension PaintRoleCapabilities {
    /// Problems with a stack for this owner and role. `fileExists` is injectable for tests.
    func issues(
        in stack: PaintStack,
        role: PaintRole,
        fileExists: (String) -> Bool = { FileManager.default.isReadableFile(atPath: $0) }
    ) -> [PaintIssue] {
        var issues: [PaintIssue] = []
        if let requiredBaseKind, stack.paints.first?.content.kind != requiredBaseKind {
            issues.append(PaintIssue(paintID: nil, role: role, kind: .missingBasePaint(requiredBaseKind), isVisible: true))
        }
        for paint in stack.paints {
            func add(_ kind: PaintIssue.Kind) {
                issues.append(PaintIssue(paintID: paint.id, role: role, kind: kind, isVisible: paint.isVisible))
            }
            switch paint.content {
            case .unsupported(let unsupported):
                add(.unsupportedContent(type: unsupported.type))
                continue
            case .image(let image):
                if !fileExists(image.asset.path) { add(.missingAsset(path: image.asset.path)) }
            case .generated(let generated):
                let descriptor = GeneratedPaintCatalog.descriptor(for: generated.generator)
                if !descriptor.isRenderable { add(.unsupportedGenerator(generated.generator)) }
                else if !descriptor.isCapturable { add(.notCapturable(generated.generator)) }
            case .solid, .gradient:
                break
            }
            if !allows(paint.content) { add(.notAllowedForOwner) }
        }
        return issues
    }
}

extension PaintOwnerCapabilities {
    /// Issues that must prevent DMG export: only visible unsupported, non-capturable, or
    /// missing-asset paints on exported owners. Hidden paints and the editor workspace never block.
    func exportBlockingIssues(
        fill: PaintStack,
        stroke: PaintStack? = nil,
        fileExists: (String) -> Bool = { FileManager.default.isReadableFile(atPath: $0) }
    ) -> [PaintIssue] {
        guard isExported else { return [] }
        var candidates = self.fill.isSupported ? self.fill.issues(in: fill, role: .fill, fileExists: fileExists) : []
        if let stroke, self.stroke.isSupported {
            candidates += self.stroke.issues(in: stroke, role: .stroke, fileExists: fileExists)
        }
        return candidates.filter { issue in
            guard issue.isVisible else { return false }
            switch issue.kind {
            case .unsupportedContent, .notCapturable, .unsupportedGenerator, .missingAsset, .missingBasePaint: return true
            case .notAllowedForOwner: return false
            }
        }
    }
}
