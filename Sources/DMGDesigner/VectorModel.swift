import CoreGraphics
import Foundation

/// Identifies layers that templates reposition or restyle. Template matching only: renderers must
/// never special-case a role.
enum LayerTemplateRole: String, Codable, CaseIterable, Sendable {
    case installArrow
    case installInstruction
    /// Template title text; follows the volume name until the user edits it.
    case heading
    /// Small label above the heading.
    case eyebrow
    /// Supporting line below the heading.
    case tagline

    /// Template text layers that a template switch may retitle, restyle, or remove while unedited.
    var isTemplateText: Bool {
        switch self {
        case .installInstruction, .heading, .eyebrow, .tagline: true
        case .installArrow: false
        }
    }
}

// MARK: - Geometry

/// A point in normalized layer space: (0, 0) is the layer frame's top-left, (1, 1) its bottom-right.
/// Values outside 0...1 are allowed (controls may overshoot the frame).
struct VectorPoint: Codable, Hashable, Sendable {
    var x: Double
    var y: Double

    init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    init(x: Double, y: Double) {
        self.init(x, y)
    }

    /// Maps into a layer frame. Negative or zero frame sizes mirror or collapse naturally.
    func mapped(into rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
    }
}

/// A path vertex with optional absolute Bézier handles (also normalized) and a corner radius in
/// points. The radius only applies where both adjacent segments are straight lines.
struct PathNode: Codable, Equatable, Sendable {
    var point: VectorPoint
    var inControl: VectorPoint?
    var outControl: VectorPoint?
    var cornerRadius: Double

    init(_ point: VectorPoint, inControl: VectorPoint? = nil, outControl: VectorPoint? = nil, cornerRadius: Double = 0) {
        self.point = point
        self.inControl = inControl
        self.outControl = outControl
        self.cornerRadius = cornerRadius
    }

    private enum CodingKeys: String, CodingKey { case point, inControl, outControl, cornerRadius }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        point = try values.decode(VectorPoint.self, forKey: .point)
        inControl = try values.decodeIfPresent(VectorPoint.self, forKey: .inControl)
        outControl = try values.decodeIfPresent(VectorPoint.self, forKey: .outControl)
        cornerRadius = max(0, try values.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 0)
    }
}

/// A single contour in normalized layer space.
struct VectorPath: Codable, Equatable, Sendable {
    var nodes: [PathNode]
    var isClosed: Bool

    init(nodes: [PathNode], isClosed: Bool = false) {
        self.nodes = nodes
        self.isClosed = isClosed
    }

    /// A path needs at least two nodes to draw anything.
    var isDrawable: Bool { nodes.count >= 2 }

    /// Reverses travel direction. Swapping stroke terminals does not call this: terminals are
    /// swapped as settings so the geometry is untouched.
    func reversed() -> VectorPath {
        VectorPath(
            nodes: nodes.reversed().map {
                PathNode($0.point, inControl: $0.outControl, outControl: $0.inControl, cornerRadius: $0.cornerRadius)
            },
            isClosed: isClosed
        )
    }

    /// Converts absolute layer-space nodes (points) into a normalized path plus the frame it
    /// normalizes against. The frame is the bounding box of points and handles. A dimension with
    /// zero extent maps every coordinate to 0.5 so the path stays centered when the frame grows.
    static func normalizing(absoluteNodes: [PathNode], isClosed: Bool) -> (path: VectorPath, frame: CGRect) {
        let coordinates = absoluteNodes.flatMap { [$0.point, $0.inControl, $0.outControl].compactMap { $0 } }
        guard let first = coordinates.first else { return (VectorPath(nodes: [], isClosed: isClosed), .zero) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in coordinates.dropFirst() {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        let frame = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        func normalize(_ point: VectorPoint) -> VectorPoint {
            VectorPoint(
                frame.width > 0 ? (point.x - minX) / frame.width : 0.5,
                frame.height > 0 ? (point.y - minY) / frame.height : 0.5
            )
        }
        let nodes = absoluteNodes.map {
            PathNode(
                normalize($0.point),
                inControl: $0.inControl.map(normalize),
                outControl: $0.outControl.map(normalize),
                cornerRadius: $0.cornerRadius
            )
        }
        return (VectorPath(nodes: nodes, isClosed: isClosed), frame)
    }
}

/// Shape geometry for vector layers, always expressed relative to the layer frame.
enum VectorGeometry: Codable, Equatable, Sendable {
    /// Corner radius in points, clamped to half the shorter side when drawn.
    case rectangle(cornerRadius: Double)
    case ellipse
    case path(VectorPath)

    /// Closed geometry supports fills and inside/outside stroke alignment; open paths take strokes
    /// with endpoint terminals only.
    var isClosed: Bool {
        switch self {
        case .rectangle, .ellipse: true
        case .path(let path): path.isClosed
        }
    }

    var supportsFill: Bool { isClosed }
    var supportsTerminals: Bool { !isClosed }
    var supportsStrokeAlignment: Bool { isClosed }

    private enum Kind: String, Codable { case rectangle, ellipse, path }
    private enum CodingKeys: String, CodingKey { case kind, cornerRadius, path }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(Kind.self, forKey: .kind) {
        case .rectangle:
            self = .rectangle(cornerRadius: max(0, try values.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 0))
        case .ellipse:
            self = .ellipse
        case .path:
            self = .path(try values.decode(VectorPath.self, forKey: .path))
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .rectangle(let cornerRadius):
            try values.encode(Kind.rectangle, forKey: .kind)
            try values.encode(cornerRadius, forKey: .cornerRadius)
        case .ellipse:
            try values.encode(Kind.ellipse, forKey: .kind)
        case .path(let path):
            try values.encode(Kind.path, forKey: .kind)
            try values.encode(path, forKey: .path)
        }
    }
}

// MARK: - Stroke settings

enum StrokeAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
    case inside, center, outside

    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }

    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .center
    }
}

enum StrokeJoin: String, Codable, CaseIterable, Identifiable, Sendable {
    case miter, round, bevel

    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }

    var cgLineJoin: CGLineJoin {
        switch self {
        case .miter: .miter
        case .round: .round
        case .bevel: .bevel
        }
    }

    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .miter
    }
}

/// One Figma-style endpoint treatment covering both caps and markers.
enum StrokeTerminal: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case round
    case square
    case lineArrow
    case triangle
    case reversedTriangle
    case circle
    case diamond

    enum Section: String, CaseIterable, Sendable {
        case caps, markers

        var displayName: String {
            switch self {
            case .caps: "Caps"
            case .markers: "Markers"
            }
        }

        var terminals: [StrokeTerminal] { StrokeTerminal.allCases.filter { $0.section == self } }
    }

    var id: String { rawValue }

    var section: Section {
        switch self {
        case .none, .round, .square: .caps
        case .lineArrow, .triangle, .reversedTriangle, .circle, .diamond: .markers
        }
    }

    var isMarker: Bool { section == .markers }

    var displayName: String {
        switch self {
        case .none: "None"
        case .round: "Round"
        case .square: "Square"
        case .lineArrow: "Line Arrow"
        case .triangle: "Triangle Arrow"
        case .reversedTriangle: "Reversed Triangle"
        case .circle: "Circle Arrow"
        case .diamond: "Diamond Arrow"
        }
    }

    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .none
    }
}

/// Everything that determines the stroke outline shape, independent of paint.
struct StrokeOutlineStyle: Equatable, Sendable {
    var weight: Double
    var alignment: StrokeAlignment
    var join: StrokeJoin
    var miterLimit: Double
    var startTerminal: StrokeTerminal
    var endTerminal: StrokeTerminal

    init(
        weight: Double,
        alignment: StrokeAlignment = .center,
        join: StrokeJoin = .miter,
        miterLimit: Double = StrokeSettings.defaultMiterLimit,
        startTerminal: StrokeTerminal = .none,
        endTerminal: StrokeTerminal = .none
    ) {
        self.weight = weight
        self.alignment = alignment
        self.join = join
        self.miterLimit = miterLimit
        self.startTerminal = startTerminal
        self.endTerminal = endTerminal
    }
}

/// Stroke paint applied to vector geometry. Paints are an ordered back-to-front stack painted over
/// one unioned outline so overlapping terminals and shafts never show opacity seams.
struct StrokeSettings: Codable, Equatable, Sendable {
    static let defaultMiterLimit = 4.0
    static let maximumWeight = 200.0

    var paints: PaintStack
    var weight: Double
    /// Closed geometry only; open paths always stroke centered.
    var alignment: StrokeAlignment
    var join: StrokeJoin
    var miterLimit: Double
    /// Open geometry only.
    var startTerminal: StrokeTerminal
    /// Open geometry only.
    var endTerminal: StrokeTerminal

    init(
        paints: PaintStack,
        weight: Double = 1,
        alignment: StrokeAlignment = .center,
        join: StrokeJoin = .miter,
        miterLimit: Double = StrokeSettings.defaultMiterLimit,
        startTerminal: StrokeTerminal = .none,
        endTerminal: StrokeTerminal = .none
    ) {
        self.paints = paints
        self.weight = Self.clampedWeight(weight)
        self.alignment = alignment
        self.join = join
        self.miterLimit = max(1, miterLimit)
        self.startTerminal = startTerminal
        self.endTerminal = endTerminal
    }

    /// Single solid stroke paint. The only place this file constructs a paint.
    static func solid(
        hex: String,
        opacity: Double = 1,
        weight: Double = 1,
        alignment: StrokeAlignment = .center,
        join: StrokeJoin = .miter,
        startTerminal: StrokeTerminal = .none,
        endTerminal: StrokeTerminal = .none,
        paintID: UUID = UUID()
    ) -> StrokeSettings {
        StrokeSettings(
            paints: PaintStack.solid(hex: hex, opacity: opacity, id: paintID),
            weight: weight,
            alignment: alignment,
            join: join,
            startTerminal: startTerminal,
            endTerminal: endTerminal
        )
    }

    static func clampedWeight(_ weight: Double) -> Double {
        guard weight.isFinite else { return 0 }
        return min(maximumWeight, max(0, weight))
    }

    /// Outline parameters for `geometry`. Alignment collapses to center on open paths and
    /// terminals collapse to none on closed geometry, so renderers never need to re-check.
    func outlineStyle(for geometry: VectorGeometry) -> StrokeOutlineStyle {
        StrokeOutlineStyle(
            weight: weight,
            alignment: geometry.isClosed ? alignment : .center,
            join: join,
            miterLimit: miterLimit,
            startTerminal: geometry.isClosed ? .none : startTerminal,
            endTerminal: geometry.isClosed ? .none : endTerminal
        )
    }

    /// Swaps terminal assignments without reversing the path. Applying twice is the identity.
    func swappingTerminals() -> StrokeSettings {
        var copy = self
        copy.startTerminal = endTerminal
        copy.endTerminal = startTerminal
        return copy
    }

    private enum CodingKeys: String, CodingKey {
        case paints, weight, alignment, join, miterLimit, startTerminal, endTerminal
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        paints = try values.decode(PaintStack.self, forKey: .paints)
        weight = Self.clampedWeight(try values.decodeIfPresent(Double.self, forKey: .weight) ?? 1)
        alignment = try values.decodeIfPresent(StrokeAlignment.self, forKey: .alignment) ?? .center
        join = try values.decodeIfPresent(StrokeJoin.self, forKey: .join) ?? .miter
        miterLimit = max(1, try values.decodeIfPresent(Double.self, forKey: .miterLimit) ?? Self.defaultMiterLimit)
        startTerminal = try values.decodeIfPresent(StrokeTerminal.self, forKey: .startTerminal) ?? .none
        endTerminal = try values.decodeIfPresent(StrokeTerminal.self, forKey: .endTerminal) ?? .none
    }
}

// MARK: - Path presets

/// Path/stroke creation tools. Presets produce normalized geometry for a given frame size so
/// endpoint padding and marker clearance stay constant in points regardless of frame size.
enum VectorPathPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case line, arrow, arc, elbow, swoosh

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .line: "Line"
        case .arrow: "Arrow"
        case .arc: "Arc"
        case .elbow: "Elbow"
        case .swoosh: "Swoosh"
        }
    }

    var systemImage: String {
        switch self {
        case .line: "line.diagonal"
        case .arrow: "arrow.right"
        case .arc: "arrow.turn.up.right"
        case .elbow: "arrow.turn.right.down"
        case .swoosh: "scribble"
        }
    }

    var defaultStartTerminal: StrokeTerminal { self == .line ? .none : .round }
    var defaultEndTerminal: StrokeTerminal { self == .line ? .none : .triangle }

    /// Normalized path for a frame of `size` points, matching the legacy install-arrow routes.
    /// `weight` sizes the endpoint padding and the arc's approach so the marker clears the curve.
    func path(size: CGSize, weight: Double) -> VectorPath {
        let width = max(1, Double(abs(size.width)))
        let height = max(1, Double(abs(size.height)))
        let padding = max(2, weight * 0.55)
        let markerLength = Double(StrokeTerminalMetrics.triangleLength(weight: CGFloat(weight)))
        let startX = min(0.5, padding / width)
        let endX = max(0.5, 1 - padding / width)

        switch self {
        case .line, .arrow:
            return VectorPath(nodes: [PathNode(VectorPoint(startX, 0.5)), PathNode(VectorPoint(endX, 0.5))])
        case .arc:
            let approachX = endX - (markerLength + width * 0.26) / width
            return VectorPath(nodes: [
                PathNode(VectorPoint(startX, 0.64), outControl: VectorPoint(0.28, 0.05)),
                PathNode(VectorPoint(endX, 0.64), inControl: VectorPoint(approachX, 0.64))
            ])
        case .elbow:
            let radius = min(width * 0.07, height * 0.5 * 0.30)
            return VectorPath(nodes: [
                PathNode(VectorPoint(startX, 0.24)),
                PathNode(VectorPoint(0.54, 0.24), cornerRadius: radius),
                PathNode(VectorPoint(0.54, 0.74), cornerRadius: radius),
                PathNode(VectorPoint(endX, 0.74))
            ])
        case .swoosh:
            // Final tangent (1, -0.34) in points, independent of frame aspect.
            let length = hypot(1, 0.34)
            let direction = (x: 1 / length, y: -0.34 / length)
            let reach = markerLength + width * 0.28
            let tip = (x: endX * width, y: 0.28 * height)
            return VectorPath(nodes: [
                PathNode(VectorPoint(startX, 0.78), outControl: VectorPoint(0.30, 0.92)),
                PathNode(
                    VectorPoint(endX, 0.28),
                    inControl: VectorPoint((tip.x - direction.x * reach) / width, (tip.y - direction.y * reach) / height)
                )
            ])
        }
    }

    func defaultStroke(colorHex: String, weight: Double, paintID: UUID = UUID()) -> StrokeSettings {
        StrokeSettings.solid(
            hex: colorHex,
            weight: weight,
            join: .round,
            startTerminal: defaultStartTerminal,
            endTerminal: defaultEndTerminal,
            paintID: paintID
        )
    }
}
