import CryptoKit
import Foundation

// Paint model shared by fills, strokes, the Finder background, and the editor workspace.
//
// A `PaintStack` stores paints back-to-front: index 0 is painted first and the last paint is on top.
// Inspectors present `topFirst`. Every paint keeps a stable ID, its own visibility, opacity, and blend
// mode; layer opacity is applied separately by the layer renderer.
//
// Encoding is explicit and flattened, e.g. `{"id": …, "type": "solid", "visible": true, "opacity": 1,
// "blendMode": "normal", "color": {"mode": "literal", "hex": "1F2024", "alpha": 1}}`. Paints whose type
// or values this version cannot interpret decode as `.unsupported` and re-encode byte-for-byte equivalent
// JSON, so opening and saving a newer document never silently drops paint data.

// MARK: - Coding support

/// A string coding key for flattened, forward-compatible paint encoding.
struct PaintCodingKey: CodingKey, Hashable, Sendable {
    let stringValue: String
    var intValue: Int? { nil }

    init(_ stringValue: String) { self.stringValue = stringValue }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// A lossless JSON value, used to preserve paint data this version cannot interpret.
enum PaintJSONValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([PaintJSONValue])
    case object([String: PaintJSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([PaintJSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: PaintJSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unrecognized JSON value.")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var doubleValue: Double? {
        switch self {
        case .integer(let value): Double(value)
        case .number(let value): value
        default: nil
        }
    }

    var intValue: Int? {
        switch self {
        case .integer(let value): Int(exactly: value)
        case .number(let value): Int(exactly: value)
        default: nil
        }
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }
}

/// Deterministic identifiers for paints and gradient stops created by migrations and templates, so
/// loading the same legacy file always yields the same IDs and fingerprint.
enum PaintIdentity {
    /// A name-based (version 5 style) UUID derived from an owner ID and a component path such as
    /// `"fill.0"` or `"fill.0.stop.1"`.
    static func derivedID(from base: UUID, component: String) -> UUID {
        var hasher = SHA256()
        withUnsafeBytes(of: base.uuid) { hasher.update(bufferPointer: $0) }
        hasher.update(data: Data(component.utf8))
        var bytes = Array(hasher.finalize().prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}

extension Double {
    /// Clamps to the closed unit interval; non-finite values become zero.
    fileprivate var paintUnitClamped: Double {
        guard isFinite else { return 0 }
        return Swift.min(1, Swift.max(0, self))
    }
}

// MARK: - Color

/// An sRGB color with 8-bit channels and a continuous alpha. Channels are quantized on creation so a
/// color always round-trips through its hex encoding unchanged.
struct PaintColor: Hashable, Sendable, Codable {
    var red: UInt8
    var green: UInt8
    var blue: UInt8
    /// Straight (non-premultiplied) alpha in 0...1.
    var alpha: Double {
        didSet { alpha = alpha.paintUnitClamped }
    }

    init(red: UInt8, green: UInt8, blue: UInt8, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha.paintUnitClamped
    }

    /// Creates a color from unit components, rounding channels to 8 bits.
    init(redComponent: Double, greenComponent: Double, blueComponent: Double, alpha: Double = 1) {
        func channel(_ value: Double) -> UInt8 { UInt8((value.paintUnitClamped * 255).rounded()) }
        self.init(red: channel(redComponent), green: channel(greenComponent), blue: channel(blueComponent), alpha: alpha)
    }

    /// Accepts `RRGGBB` or `RRGGBBAA`, with or without a leading `#`.
    init?(hex: String, alpha: Double? = nil) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6 || cleaned.count == 8,
              cleaned.allSatisfy(\.isHexDigit),
              let value = UInt64(cleaned, radix: 16) else { return nil }
        if cleaned.count == 8 {
            self.init(
                red: UInt8((value >> 24) & 0xFF),
                green: UInt8((value >> 16) & 0xFF),
                blue: UInt8((value >> 8) & 0xFF),
                alpha: alpha ?? Double(value & 0xFF) / 255
            )
        } else {
            self.init(
                red: UInt8((value >> 16) & 0xFF),
                green: UInt8((value >> 8) & 0xFF),
                blue: UInt8(value & 0xFF),
                alpha: alpha ?? 1
            )
        }
    }

    static let black = PaintColor(red: 0, green: 0, blue: 0)
    static let white = PaintColor(red: 255, green: 255, blue: 255)
    static let clear = PaintColor(red: 0, green: 0, blue: 0, alpha: 0)

    /// Six-digit uppercase RGB hex without alpha, matching the rest of the design model.
    var hex: String { String(format: "%02X%02X%02X", red, green, blue) }

    var redComponent: Double { Double(red) / 255 }
    var greenComponent: Double { Double(green) / 255 }
    var blueComponent: Double { Double(blue) / 255 }

    func withAlpha(_ alpha: Double) -> PaintColor {
        var copy = self
        copy.alpha = alpha
        return copy
    }

    /// WCAG relative luminance of the RGB channels (alpha ignored).
    var relativeLuminance: Double {
        func linear(_ component: Double) -> Double {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(redComponent) + 0.7152 * linear(greenComponent) + 0.0722 * linear(blueComponent)
    }

    func contrastRatio(against other: PaintColor) -> Double {
        let lighter = Swift.max(relativeLuminance, other.relativeLuminance)
        let darker = Swift.min(relativeLuminance, other.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// Straight-alpha linear interpolation of every channel, matching gradient rendering.
    func interpolated(to other: PaintColor, amount: Double) -> PaintColor {
        let t = amount.paintUnitClamped
        return PaintColor(
            redComponent: redComponent + (other.redComponent - redComponent) * t,
            greenComponent: greenComponent + (other.greenComponent - greenComponent) * t,
            blueComponent: blueComponent + (other.blueComponent - blueComponent) * t,
            alpha: alpha + (other.alpha - alpha) * t
        )
    }

    private enum CodingKeys: String, CodingKey { case hex, alpha }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let hex = try values.decode(String.self, forKey: .hex)
        let alpha = try values.decodeIfPresent(Double.self, forKey: .alpha)
        guard let color = PaintColor(hex: hex, alpha: alpha) else {
            throw DecodingError.dataCorruptedError(forKey: .hex, in: values, debugDescription: "Invalid color hex \(hex).")
        }
        self = color
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(hex, forKey: .hex)
        try values.encode(alpha, forKey: .alpha)
    }
}

/// Text and symbol colors can follow the backdrop automatically instead of holding a literal value.
struct AutomaticContrastColor: Hashable, Sendable, Codable {
    var darkColor: PaintColor
    var lightColor: PaintColor
    /// A WCAG ratio; the dark color is kept whenever it meets this, otherwise the stronger candidate wins.
    var minimumRatio: Double
    /// The literal value to restore when automatic contrast is turned off again.
    var restoredLiteralColor: PaintColor?

    init(
        darkColor: PaintColor = PaintColor(red: 0x11, green: 0x13, blue: 0x18),
        lightColor: PaintColor = .white,
        minimumRatio: Double = 4,
        restoredLiteralColor: PaintColor? = nil
    ) {
        self.darkColor = darkColor
        self.lightColor = lightColor
        self.minimumRatio = minimumRatio
        self.restoredLiteralColor = restoredLiteralColor
    }

    static let standard = AutomaticContrastColor()

    /// The candidate with the stronger contrast against an opaque backdrop; ties prefer dark.
    func resolved(against backdrop: PaintColor?) -> PaintColor {
        guard let backdrop else { return darkColor }
        let opaque = backdrop.alpha < 1 ? backdrop.composited(over: .white) : backdrop
        let darkRatio = darkColor.contrastRatio(against: opaque)
        let lightRatio = lightColor.contrastRatio(against: opaque)
        return darkRatio >= lightRatio ? darkColor : lightColor
    }

    private enum CodingKeys: String, CodingKey { case dark, light, minimumRatio, restoredLiteralColor }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        darkColor = try values.decodeIfPresent(PaintColor.self, forKey: .dark) ?? Self.standard.darkColor
        lightColor = try values.decodeIfPresent(PaintColor.self, forKey: .light) ?? Self.standard.lightColor
        minimumRatio = try values.decodeIfPresent(Double.self, forKey: .minimumRatio) ?? Self.standard.minimumRatio
        restoredLiteralColor = try values.decodeIfPresent(PaintColor.self, forKey: .restoredLiteralColor)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(darkColor, forKey: .dark)
        try values.encode(lightColor, forKey: .light)
        try values.encode(minimumRatio, forKey: .minimumRatio)
        try values.encodeIfPresent(restoredLiteralColor, forKey: .restoredLiteralColor)
    }
}

extension PaintColor {
    /// Source-over compositing of this straight-alpha color over a backdrop.
    func composited(over backdrop: PaintColor) -> PaintColor {
        let sourceAlpha = alpha
        let outAlpha = sourceAlpha + backdrop.alpha * (1 - sourceAlpha)
        guard outAlpha > 0 else { return .clear }
        func channel(_ source: Double, _ destination: Double) -> Double {
            (source * sourceAlpha + destination * backdrop.alpha * (1 - sourceAlpha)) / outAlpha
        }
        return PaintColor(
            redComponent: channel(redComponent, backdrop.redComponent),
            greenComponent: channel(greenComponent, backdrop.greenComponent),
            blueComponent: channel(blueComponent, backdrop.blueComponent),
            alpha: outAlpha
        )
    }
}

/// Whether a solid paint holds a literal color or follows the backdrop for legibility.
enum PaintColorBinding: Hashable, Sendable, Codable {
    case literal(PaintColor)
    case automaticContrast(AutomaticContrastColor)

    var isAutomatic: Bool {
        if case .automaticContrast = self { return true }
        return false
    }

    /// The concrete color; automatic bindings resolve against `backdrop` (dark when unknown).
    func resolved(against backdrop: PaintColor?) -> PaintColor {
        switch self {
        case .literal(let color): color
        case .automaticContrast(let automatic): automatic.resolved(against: backdrop)
        }
    }

    /// Toggles automatic contrast without discarding the user's literal color.
    func settingAutomatic(_ enabled: Bool) -> PaintColorBinding {
        switch (enabled, self) {
        case (true, .literal(let color)):
            var automatic = AutomaticContrastColor.standard
            automatic.restoredLiteralColor = color
            return .automaticContrast(automatic)
        case (false, .automaticContrast(let automatic)):
            return .literal(automatic.restoredLiteralColor ?? automatic.darkColor)
        default:
            return self
        }
    }

    private enum Mode: String, Codable { case literal, automaticContrast }
    private enum CodingKeys: String, CodingKey { case mode, hex, alpha, dark, light, minimumRatio, restoredLiteralColor }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decodeIfPresent(Mode.self, forKey: .mode) ?? .literal {
        case .literal: self = .literal(try PaintColor(from: decoder))
        case .automaticContrast: self = .automaticContrast(try AutomaticContrastColor(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .literal(let color):
            try values.encode(Mode.literal, forKey: .mode)
            try values.encode(color.hex, forKey: .hex)
            try values.encode(color.alpha, forKey: .alpha)
        case .automaticContrast(let automatic):
            try values.encode(Mode.automaticContrast, forKey: .mode)
            try values.encode(automatic.darkColor, forKey: .dark)
            try values.encode(automatic.lightColor, forKey: .light)
            try values.encode(automatic.minimumRatio, forKey: .minimumRatio)
            try values.encodeIfPresent(automatic.restoredLiteralColor, forKey: .restoredLiteralColor)
        }
    }
}

// MARK: - Blend modes

/// Per-paint blend modes, matching the separable and non-separable modes of design tools and the W3C
/// compositing specification.
enum PaintBlendMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal
    case darken, multiply, colorBurn
    case lighten, screen, colorDodge
    case overlay, softLight, hardLight
    case difference, exclusion
    case hue, saturation, color, luminosity

    var id: String { rawValue }

    var displayName: String { BlendModeCatalog.displayName(for: rawValue) }

    /// Legacy layer blend modes share raw values with their paint equivalents.
    init(_ layerBlendMode: LayerBlendMode) {
        self = PaintBlendMode(rawValue: layerBlendMode.rawValue) ?? .normal
    }
}

// MARK: - Geometry

/// A point in normalized layer space: (0, 0) is the layer's top-leading corner and (1, 1) its
/// bottom-trailing corner. Values outside 0...1 are valid (handles may sit outside the layer).
struct PaintPoint: Hashable, Sendable, Codable {
    var x: Double
    var y: Double

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    static let zero = PaintPoint(x: 0, y: 0)
    static let center = PaintPoint(x: 0.5, y: 0.5)

    static func + (lhs: PaintPoint, rhs: PaintPoint) -> PaintPoint { PaintPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
    static func - (lhs: PaintPoint, rhs: PaintPoint) -> PaintPoint { PaintPoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y) }
    static func * (lhs: PaintPoint, rhs: Double) -> PaintPoint { PaintPoint(x: lhs.x * rhs, y: lhs.y * rhs) }

    var cgPoint: CGPoint { CGPoint(x: x, y: y) }

    /// Rotates about `pivot` by quarter turns; positive turns are clockwise on screen (y points down).
    func rotated(quarterTurns: Int, about pivot: PaintPoint = .center) -> PaintPoint {
        let offset = self - pivot
        let rotated: PaintPoint
        switch ((quarterTurns % 4) + 4) % 4 {
        case 1: rotated = PaintPoint(x: -offset.y, y: offset.x)
        case 2: rotated = PaintPoint(x: -offset.x, y: -offset.y)
        case 3: rotated = PaintPoint(x: offset.y, y: -offset.x)
        default: rotated = offset
        }
        return pivot + rotated
    }

    private enum CodingKeys: String, CodingKey { case x, y }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        x = try values.decode(Double.self, forKey: .x)
        y = try values.decode(Double.self, forKey: .y)
        guard x.isFinite, y.isFinite else {
            throw DecodingError.dataCorruptedError(forKey: .x, in: values, debugDescription: "Non-finite paint point.")
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(x, forKey: .x)
        try values.encode(y, forKey: .y)
    }
}

/// A normalized rectangle with a top-leading origin.
struct PaintRect: Hashable, Sendable, Codable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let unit = PaintRect(x: 0, y: 0, width: 1, height: 1)
    static let minimumExtent = 0.01

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    var isUnit: Bool { self == .unit }
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    /// Constrains the rectangle to the unit square with at least `minimumExtent` on each side.
    var clampedToUnit: PaintRect {
        let width = Swift.min(1, Swift.max(Self.minimumExtent, width.isFinite ? width : 1))
        let height = Swift.min(1, Swift.max(Self.minimumExtent, height.isFinite ? height : 1))
        let x = Swift.min(1 - width, Swift.max(0, x.isFinite ? x : 0))
        let y = Swift.min(1 - height, Swift.max(0, y.isFinite ? y : 0))
        return PaintRect(x: x, y: y, width: width, height: height)
    }

    /// The same region after rotating its containing unit square by quarter turns (clockwise positive).
    func rotated(quarterTurns: Int) -> PaintRect {
        switch ((quarterTurns % 4) + 4) % 4 {
        case 1: PaintRect(x: 1 - y - height, y: x, width: height, height: width)
        case 2: PaintRect(x: 1 - x - width, y: 1 - y - height, width: width, height: height)
        case 3: PaintRect(x: y, y: 1 - x - width, width: height, height: width)
        default: self
        }
    }

    private enum CodingKeys: String, CodingKey { case x, y, width, height }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self = PaintRect(
            x: try values.decode(Double.self, forKey: .x),
            y: try values.decode(Double.self, forKey: .y),
            width: try values.decode(Double.self, forKey: .width),
            height: try values.decode(Double.self, forKey: .height)
        ).clampedToUnit
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(x, forKey: .x)
        try values.encode(y, forKey: .y)
        try values.encode(width, forKey: .width)
        try values.encode(height, forKey: .height)
    }
}

// MARK: - Solid

struct SolidPaint: Hashable, Sendable {
    var color: PaintColorBinding

    init(color: PaintColorBinding) { self.color = color }
    init(_ color: PaintColor) { self.color = .literal(color) }
}

// MARK: - Gradient

enum GradientPaintKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case linear, radial, angular, diamond

    var id: String { rawValue }
    var displayName: String { rawValue.capitalized }
}

/// A gradient stop with a stable identity so selections and coalesced drags survive reordering.
struct PaintGradientStop: Identifiable, Hashable, Sendable, Codable {
    var id: UUID
    /// Position along the gradient in 0...1.
    var position: Double
    var color: PaintColor

    init(id: UUID = UUID(), position: Double, color: PaintColor) {
        self.id = id
        self.position = position.paintUnitClamped
        self.color = color
    }

    private enum CodingKeys: String, CodingKey { case id, position, color }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        position = try values.decode(Double.self, forKey: .position).paintUnitClamped
        color = try values.decode(PaintColor.self, forKey: .color)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(position, forKey: .position)
        try values.encode(color, forKey: .color)
    }
}

/// Three handles in normalized layer space that define a gradient's frame.
///
/// - Linear: `origin` is t = 0 and `primary` is t = 1; `secondary` is the editor's width handle only.
/// - Radial and diamond: `origin` is the center; `primary` and `secondary` end the two radii (t = 1).
/// - Angular: `origin` is the center; t = 0 points at `primary` and sweeps toward `secondary`.
///
/// Because the handles are normalized, gradients stretch with the layer when it is resized.
struct GradientHandles: Hashable, Sendable, Codable {
    var origin: PaintPoint
    var primary: PaintPoint
    var secondary: PaintPoint

    init(origin: PaintPoint, primary: PaintPoint, secondary: PaintPoint) {
        self.origin = origin
        self.primary = primary
        self.secondary = secondary
    }

    /// Top-to-bottom linear default, or a centered circle for the other kinds.
    static func `default`(for kind: GradientPaintKind) -> GradientHandles {
        switch kind {
        case .linear:
            GradientHandles(origin: PaintPoint(x: 0.5, y: 0), primary: PaintPoint(x: 0.5, y: 1), secondary: PaintPoint(x: 0, y: 0))
        case .radial, .angular, .diamond:
            GradientHandles(origin: .center, primary: PaintPoint(x: 1, y: 0.5), secondary: PaintPoint(x: 0.5, y: 1))
        }
    }

    /// Maps gradient space, where `origin` is (0, 0), `primary` is (1, 0), and `secondary` is (0, 1),
    /// into normalized layer space.
    var gradientToLayer: CGAffineTransform {
        let u = primary - origin
        let v = secondary - origin
        return CGAffineTransform(a: u.x, b: u.y, c: v.x, d: v.y, tx: origin.x, ty: origin.y)
    }

    /// Whether the radial/angular/diamond frame has area (its transform is invertible).
    var isNonDegenerate: Bool {
        let t = gradientToLayer
        return abs(t.a * t.d - t.b * t.c) > 1e-9
    }

    func rotated(quarterTurns: Int, about pivot: PaintPoint = .center) -> GradientHandles {
        GradientHandles(
            origin: origin.rotated(quarterTurns: quarterTurns, about: pivot),
            primary: primary.rotated(quarterTurns: quarterTurns, about: pivot),
            secondary: secondary.rotated(quarterTurns: quarterTurns, about: pivot)
        )
    }

    private enum CodingKeys: String, CodingKey { case origin, primary, secondary }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        origin = try values.decode(PaintPoint.self, forKey: .origin)
        primary = try values.decode(PaintPoint.self, forKey: .primary)
        secondary = try values.decode(PaintPoint.self, forKey: .secondary)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(origin, forKey: .origin)
        try values.encode(primary, forKey: .primary)
        try values.encode(secondary, forKey: .secondary)
    }
}

struct GradientPaint: Hashable, Sendable {
    static let minimumStopCount = 2

    var kind: GradientPaintKind
    var handles: GradientHandles
    /// Kept sorted by position (stable for equal positions) by every mutating operation.
    private(set) var stops: [PaintGradientStop]

    init(kind: GradientPaintKind, handles: GradientHandles? = nil, stops: [PaintGradientStop]) {
        self.kind = kind
        self.handles = handles ?? .default(for: kind)
        self.stops = Self.normalized(stops)
    }

    /// A two-stop gradient between `start` and `end`.
    init(
        kind: GradientPaintKind = .linear,
        from start: PaintColor,
        to end: PaintColor,
        handles: GradientHandles? = nil,
        stopIDs: (UUID, UUID) = (UUID(), UUID())
    ) {
        self.init(kind: kind, handles: handles, stops: [
            PaintGradientStop(id: stopIDs.0, position: 0, color: start),
            PaintGradientStop(id: stopIDs.1, position: 1, color: end),
        ])
    }

    /// Valid gradients have at least two stops; decoders reject anything shorter.
    var isValid: Bool { stops.count >= Self.minimumStopCount }

    func stop(id: UUID) -> PaintGradientStop? { stops.first { $0.id == id } }

    /// The interpolated color at a gradient parameter, padding beyond the end stops.
    func color(at parameter: Double) -> PaintColor {
        guard let first = stops.first, let last = stops.last else { return .clear }
        let t = parameter.isFinite ? parameter : 0
        if t <= first.position { return first.color }
        if t >= last.position { return last.color }
        for index in 1..<stops.count {
            let upper = stops[index]
            guard t <= upper.position else { continue }
            let lower = stops[index - 1]
            let span = upper.position - lower.position
            return span <= 0 ? upper.color : lower.color.interpolated(to: upper.color, amount: (t - lower.position) / span)
        }
        return last.color
    }

    /// The unclamped gradient parameter at a point in normalized layer space.
    func parameter(at point: PaintPoint) -> Double {
        switch kind {
        case .linear:
            let axis = handles.primary - handles.origin
            let lengthSquared = axis.x * axis.x + axis.y * axis.y
            guard lengthSquared > 1e-12 else { return 0 }
            let offset = point - handles.origin
            return (offset.x * axis.x + offset.y * axis.y) / lengthSquared
        case .radial, .angular, .diamond:
            guard handles.isNonDegenerate else { return kind == .angular ? 0 : 1 }
            let local = point.cgPoint.applying(handles.gradientToLayer.inverted())
            switch kind {
            case .radial:
                return (local.x * local.x + local.y * local.y).squareRoot()
            case .diamond:
                return abs(local.x) + abs(local.y)
            default:
                let angle = atan2(local.y, local.x) / (2 * Double.pi)
                return angle < 0 ? angle + 1 : angle
            }
        }
    }

    func color(at point: PaintPoint) -> PaintColor { color(at: parameter(at: point)) }

    // MARK: Stop operations

    /// Inserts a stop whose color matches the gradient at `position`, returning its ID.
    @discardableResult
    mutating func addStop(at position: Double, id: UUID = UUID()) -> UUID {
        let clamped = position.paintUnitClamped
        stops.append(PaintGradientStop(id: id, position: clamped, color: color(at: clamped)))
        stops = Self.normalized(stops)
        return id
    }

    /// Inserts a stop with an explicit color, returning its ID.
    @discardableResult
    mutating func addStop(_ stop: PaintGradientStop) -> UUID {
        stops.removeAll { $0.id == stop.id }
        stops.append(stop)
        stops = Self.normalized(stops)
        return stop.id
    }

    /// Removes a stop unless that would leave fewer than two. Returns whether a stop was removed.
    @discardableResult
    mutating func removeStop(id: UUID) -> Bool {
        guard stops.count > Self.minimumStopCount, let index = stops.firstIndex(where: { $0.id == id }) else { return false }
        stops.remove(at: index)
        return true
    }

    mutating func moveStop(id: UUID, to position: Double) {
        guard let index = stops.firstIndex(where: { $0.id == id }) else { return }
        stops[index].position = position.paintUnitClamped
        stops = Self.normalized(stops)
    }

    mutating func setStopColor(id: UUID, to color: PaintColor) {
        guard let index = stops.firstIndex(where: { $0.id == id }) else { return }
        stops[index].color = color
    }

    /// Mirrors stop positions (t → 1 − t), keeping every stop ID. Applying twice is the identity.
    mutating func reverseStops() {
        stops = Self.normalized(stops.reversed().map {
            PaintGradientStop(id: $0.id, position: 1 - $0.position, color: $0.color)
        })
    }

    /// Spaces stops evenly in their current order.
    mutating func distributeStopsEvenly() {
        guard stops.count > 1 else { return }
        let step = 1 / Double(stops.count - 1)
        for index in stops.indices { stops[index].position = Double(index) * step }
    }

    /// Changes the geometry while preserving the ordered stops. Handles from one gradient kind do not
    /// carry useful semantics to another, so each kind starts from its canonical frame.
    mutating func changeKind(to newKind: GradientPaintKind) {
        guard kind != newKind else { return }
        kind = newKind
        handles = .default(for: newKind)
    }

    /// Rotates the gradient frame by 90° about the layer center (clockwise by default).
    mutating func rotate90(clockwise: Bool = true) {
        handles = handles.rotated(quarterTurns: clockwise ? 1 : -1)
    }

    /// Replaces the stop list, enforcing the sort invariant. Lists shorter than two are ignored.
    mutating func replaceStops(_ newStops: [PaintGradientStop]) {
        guard newStops.count >= Self.minimumStopCount else { return }
        stops = Self.normalized(newStops)
    }

    /// Clamps positions, sorts stably by position, and drops duplicate IDs (first wins).
    static func normalized(_ stops: [PaintGradientStop]) -> [PaintGradientStop] {
        var seen = Set<UUID>()
        var unique: [(offset: Int, stop: PaintGradientStop)] = []
        for (offset, stop) in stops.enumerated() where seen.insert(stop.id).inserted {
            // Re-initializing clamps the position.
            unique.append((offset, PaintGradientStop(id: stop.id, position: stop.position, color: stop.color)))
        }
        unique.sort { lhs, rhs in
            lhs.stop.position == rhs.stop.position ? lhs.offset < rhs.offset : lhs.stop.position < rhs.stop.position
        }
        return unique.map(\.stop)
    }
}

// MARK: - Image

/// A reference to an image file. `path` is absolute while editing; `ProjectBridge` rewrites it to a
/// package-relative path under `assetID` when saving and back again when loading.
struct PaintAssetReference: Hashable, Sendable, Codable {
    var assetID: UUID
    var path: String

    init(assetID: UUID = UUID(), path: String) {
        self.assetID = assetID
        self.path = path
    }

    var fileURL: URL { URL(fileURLWithPath: path) }

    private enum CodingKeys: String, CodingKey { case assetID, path }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        assetID = try values.decode(UUID.self, forKey: .assetID)
        path = try values.decode(String.self, forKey: .path)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(assetID, forKey: .assetID)
        try values.encode(path, forKey: .path)
    }
}

/// Non-destructive photo adjustments, each in −1...1 where 0 leaves the image unchanged.
struct ImageAdjustments: Hashable, Sendable, Codable {
    static let range: ClosedRange<Double> = -1...1

    enum Parameter: String, CaseIterable, Identifiable, Sendable {
        case exposure, contrast, saturation, temperature, tint, highlights, shadows

        var id: String { rawValue }
        var displayName: String { rawValue.capitalized }
    }

    var exposure: Double = 0
    var contrast: Double = 0
    var saturation: Double = 0
    var temperature: Double = 0
    var tint: Double = 0
    var highlights: Double = 0
    var shadows: Double = 0

    static let identity = ImageAdjustments()

    init(
        exposure: Double = 0,
        contrast: Double = 0,
        saturation: Double = 0,
        temperature: Double = 0,
        tint: Double = 0,
        highlights: Double = 0,
        shadows: Double = 0
    ) {
        self.exposure = exposure
        self.contrast = contrast
        self.saturation = saturation
        self.temperature = temperature
        self.tint = tint
        self.highlights = highlights
        self.shadows = shadows
        self = clamped
    }

    /// Reads or writes one adjustment; writes are clamped to `range`.
    subscript(parameter: Parameter) -> Double {
        get {
            switch parameter {
            case .exposure: exposure
            case .contrast: contrast
            case .saturation: saturation
            case .temperature: temperature
            case .tint: tint
            case .highlights: highlights
            case .shadows: shadows
            }
        }
        set {
            let value = Self.clamp(newValue)
            switch parameter {
            case .exposure: exposure = value
            case .contrast: contrast = value
            case .saturation: saturation = value
            case .temperature: temperature = value
            case .tint: tint = value
            case .highlights: highlights = value
            case .shadows: shadows = value
            }
        }
    }

    /// Every value is (after clamping) exactly zero, so processing can bypass all filters.
    var isIdentity: Bool { Parameter.allCases.allSatisfy { Self.clamp(self[$0]) == 0 } }

    var clamped: ImageAdjustments {
        var copy = self
        for parameter in Parameter.allCases { copy[parameter] = self[parameter] }
        return copy
    }

    static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return Swift.min(range.upperBound, Swift.max(range.lowerBound, value))
    }

    private enum CodingKeys: String, CodingKey {
        case exposure, contrast, saturation, temperature, tint, highlights, shadows
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            exposure: try values.decodeIfPresent(Double.self, forKey: .exposure) ?? 0,
            contrast: try values.decodeIfPresent(Double.self, forKey: .contrast) ?? 0,
            saturation: try values.decodeIfPresent(Double.self, forKey: .saturation) ?? 0,
            temperature: try values.decodeIfPresent(Double.self, forKey: .temperature) ?? 0,
            tint: try values.decodeIfPresent(Double.self, forKey: .tint) ?? 0,
            highlights: try values.decodeIfPresent(Double.self, forKey: .highlights) ?? 0,
            shadows: try values.decodeIfPresent(Double.self, forKey: .shadows) ?? 0
        )
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(exposure, forKey: .exposure)
        try values.encode(contrast, forKey: .contrast)
        try values.encode(saturation, forKey: .saturation)
        try values.encode(temperature, forKey: .temperature)
        try values.encode(tint, forKey: .tint)
        try values.encode(highlights, forKey: .highlights)
        try values.encode(shadows, forKey: .shadows)
    }
}

/// An image fill. Named to avoid colliding with `SwiftUI.ImagePaint`.
struct ImageAssetPaint: Hashable, Sendable {
    static let tileScaleRange: ClosedRange<Double> = 0.05...16

    var asset: PaintAssetReference
    var scaleMode: ImageScaleMode
    /// Clockwise quarter turns applied to the source before cropping or scaling, in 0...3.
    var quarterTurns: Int {
        didSet { quarterTurns = Self.normalizedTurns(quarterTurns) }
    }
    /// The visible region of the rotated image for `.crop`, normalized with a top-leading origin.
    var cropRect: PaintRect {
        didSet { cropRect = cropRect.clampedToUnit }
    }
    /// Multiplier on the image's natural point size for `.tile`.
    var tileScale: Double {
        didSet { tileScale = Self.clampTileScale(tileScale) }
    }
    var adjustments: ImageAdjustments {
        didSet { adjustments = adjustments.clamped }
    }

    init(
        asset: PaintAssetReference,
        scaleMode: ImageScaleMode = .fill,
        quarterTurns: Int = 0,
        cropRect: PaintRect = .unit,
        tileScale: Double = 1,
        adjustments: ImageAdjustments = .identity
    ) {
        self.asset = asset
        self.scaleMode = scaleMode
        self.quarterTurns = Self.normalizedTurns(quarterTurns)
        self.cropRect = cropRect.clampedToUnit
        self.tileScale = Self.clampTileScale(tileScale)
        self.adjustments = adjustments.clamped
    }

    /// Rotates the image a quarter turn, carrying the crop region with it.
    mutating func rotate90(clockwise: Bool = true) {
        let turns = clockwise ? 1 : -1
        cropRect = cropRect.rotated(quarterTurns: turns)
        quarterTurns += turns
    }

    mutating func resetAdjustments() { adjustments = .identity }

    static func normalizedTurns(_ turns: Int) -> Int { ((turns % 4) + 4) % 4 }

    static func clampTileScale(_ scale: Double) -> Double {
        guard scale.isFinite else { return 1 }
        return Swift.min(tileScaleRange.upperBound, Swift.max(tileScaleRange.lowerBound, scale))
    }
}

// MARK: - Generated

/// Identifies a procedural or external paint source. Unknown identifiers are preserved and reported
/// as unsupported by `GeneratedPaintCatalog`, which is the extension point for future generators.
struct GeneratedPaintGenerator: RawRepresentable, Hashable, Sendable, Codable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }

    /// The legacy built-in Finder template artwork (`style`, `accentHex`).
    static let finderTemplate = GeneratedPaintGenerator(rawValue: "finderTemplate")
    /// A named `ArtboardGradient` preset (`presetID`).
    static let gradientPreset = GeneratedPaintGenerator(rawValue: "gradientPreset")
    /// Deterministic seeded film grain (`seed`, `density`).
    static let grain = GeneratedPaintGenerator(rawValue: "grain")
    /// A live web page (`url`); editor-only because it cannot be captured for export.
    static let webPage = GeneratedPaintGenerator(rawValue: "webPage")

    init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A paint produced by a generator with JSON-typed parameters.
struct GeneratedPaint: Hashable, Sendable {
    var generator: GeneratedPaintGenerator
    var parameters: [String: PaintJSONValue]

    init(generator: GeneratedPaintGenerator, parameters: [String: PaintJSONValue] = [:]) {
        self.generator = generator
        self.parameters = parameters
    }

    static func finderTemplate(style: BackgroundStyle, accentHex: String) -> GeneratedPaint {
        GeneratedPaint(generator: .finderTemplate, parameters: [
            "style": .string(style.rawValue),
            "accentHex": .string(accentHex),
        ])
    }

    static func gradientPreset(id: String) -> GeneratedPaint {
        GeneratedPaint(generator: .gradientPreset, parameters: ["presetID": .string(id)])
    }

    /// `density` scales the legacy 650-speck pattern; seed 0 and density 1 reproduce `GrainOverlay`.
    static func grain(seed: Int = 0, density: Double = 1) -> GeneratedPaint {
        GeneratedPaint(generator: .grain, parameters: ["seed": .integer(Int64(seed)), "density": .number(density)])
    }

    static func webPage(url: String) -> GeneratedPaint {
        GeneratedPaint(generator: .webPage, parameters: ["url": .string(WorkspaceWebURL.normalize(url))])
    }

    mutating func setWebURL(_ url: String) {
        guard generator == .webPage else { return }
        parameters["url"] = .string(WorkspaceWebURL.normalize(url))
    }

    var templateStyle: BackgroundStyle? { parameters["style"]?.stringValue.flatMap(BackgroundStyle.init(rawValue:)) }
    var templateAccentHex: String? { parameters["accentHex"]?.stringValue }
    var gradientPresetID: String? { parameters["presetID"]?.stringValue }
    var grainSeed: Int { parameters["seed"]?.intValue ?? 0 }
    var grainDensity: Double { Swift.max(0, parameters["density"]?.doubleValue ?? 1) }
    var webURL: String? { parameters["url"]?.stringValue }
}

// MARK: - Unsupported

/// A paint this version cannot interpret. Its `type` and every field other than the common paint
/// fields decoded into `Paint` are preserved and re-encoded unchanged.
struct UnsupportedPaint: Hashable, Sendable {
    var type: String
    var fields: [String: PaintJSONValue]
    /// Optional common keys (`visible`, `opacity`) absent from the original JSON; they stay absent on
    /// re-encode unless the user changes them from their defaults.
    var absentCommonKeys: Set<String> = []
}

// MARK: - Paint

enum PaintContent: Hashable, Sendable {
    case solid(SolidPaint)
    case gradient(GradientPaint)
    case image(ImageAssetPaint)
    case generated(GeneratedPaint)
    case unsupported(UnsupportedPaint)

    /// The encoded `type` discriminator.
    var typeIdentifier: String {
        switch self {
        case .solid: "solid"
        case .gradient: "gradient"
        case .image: "image"
        case .generated: "generated"
        case .unsupported(let paint): paint.type
        }
    }

    var isUnsupported: Bool {
        if case .unsupported = self { return true }
        return false
    }
}

struct Paint: Identifiable, Hashable, Sendable {
    var id: UUID
    var content: PaintContent
    var isVisible: Bool
    /// Paint opacity in 0...1, independent of layer opacity.
    var opacity: Double {
        didSet { opacity = opacity.paintUnitClamped }
    }
    var blendMode: PaintBlendMode

    init(
        id: UUID = UUID(),
        content: PaintContent,
        isVisible: Bool = true,
        opacity: Double = 1,
        blendMode: PaintBlendMode = .normal
    ) {
        self.id = id
        self.content = content
        self.isVisible = isVisible
        self.opacity = opacity.paintUnitClamped
        self.blendMode = blendMode
    }

    static func solid(
        _ color: PaintColor,
        id: UUID = UUID(),
        opacity: Double = 1,
        blendMode: PaintBlendMode = .normal
    ) -> Paint {
        Paint(id: id, content: .solid(SolidPaint(color)), opacity: opacity, blendMode: blendMode)
    }

    /// A literal solid paint from six-digit hex; invalid hex falls back to black.
    static func solid(
        hex: String,
        id: UUID = UUID(),
        opacity: Double = 1,
        blendMode: PaintBlendMode = .normal
    ) -> Paint {
        solid(PaintColor(hex: hex) ?? .black, id: id, opacity: opacity, blendMode: blendMode)
    }

    static func automaticContrast(
        _ automatic: AutomaticContrastColor = .standard,
        id: UUID = UUID(),
        opacity: Double = 1
    ) -> Paint {
        Paint(id: id, content: .solid(SolidPaint(color: .automaticContrast(automatic))), opacity: opacity)
    }

    static func gradient(_ gradient: GradientPaint, id: UUID = UUID(), opacity: Double = 1) -> Paint {
        Paint(id: id, content: .gradient(gradient), opacity: opacity)
    }

    static func image(_ image: ImageAssetPaint, id: UUID = UUID(), opacity: Double = 1) -> Paint {
        Paint(id: id, content: .image(image), opacity: opacity)
    }

    static func generated(
        _ generated: GeneratedPaint,
        id: UUID = UUID(),
        opacity: Double = 1,
        blendMode: PaintBlendMode = .normal
    ) -> Paint {
        Paint(id: id, content: .generated(generated), opacity: opacity, blendMode: blendMode)
    }

    /// Visible with non-zero opacity and interpretable content.
    var contributesToRendering: Bool { isVisible && opacity > 0 && !content.isUnsupported }

    /// A copy with fresh paint and gradient-stop IDs from `makeID`, for duplicate and paste.
    func remappingIDs(_ makeID: (UUID) -> UUID) -> Paint {
        var copy = self
        copy.id = makeID(id)
        if case .gradient(var gradient) = content {
            gradient.replaceStops(gradient.stops.map {
                PaintGradientStop(id: makeID($0.id), position: $0.position, color: $0.color)
            })
            copy.content = .gradient(gradient)
        }
        return copy
    }
}

// MARK: Paint coding

extension Paint: Codable {
    private enum Key {
        static let id = PaintCodingKey("id")
        static let type = PaintCodingKey("type")
        static let visible = PaintCodingKey("visible")
        static let opacity = PaintCodingKey("opacity")
        static let blendMode = PaintCodingKey("blendMode")
        static let color = PaintCodingKey("color")
        static let gradientKind = PaintCodingKey("gradientKind")
        static let handles = PaintCodingKey("handles")
        static let stops = PaintCodingKey("stops")
        static let asset = PaintCodingKey("asset")
        static let scaleMode = PaintCodingKey("scaleMode")
        static let quarterTurns = PaintCodingKey("quarterTurns")
        static let cropRect = PaintCodingKey("cropRect")
        static let tileScale = PaintCodingKey("tileScale")
        static let adjustments = PaintCodingKey("adjustments")
        static let generator = PaintCodingKey("generator")
        static let parameters = PaintCodingKey("parameters")

        /// Fields owned by `Paint` itself rather than by its content.
        static let common: Set<String> = ["id", "type", "visible", "opacity"]
    }

    private struct InvalidContent: Error {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: PaintCodingKey.self)
        id = try values.decode(UUID.self, forKey: Key.id)
        let type = try values.decode(String.self, forKey: Key.type)
        isVisible = try values.decodeIfPresent(Bool.self, forKey: Key.visible) ?? true
        opacity = (try values.decodeIfPresent(Double.self, forKey: Key.opacity) ?? 1).paintUnitClamped

        // The blend mode and content are interpreted together: if either is unknown to this version
        // the whole paint is preserved as unsupported rather than partially reinterpreted.
        do {
            blendMode = try values.decodeIfPresent(PaintBlendMode.self, forKey: Key.blendMode) ?? .normal
            content = try Self.decodeContent(type: type, from: values)
        } catch {
            blendMode = .normal
            var fields: [String: PaintJSONValue] = [:]
            for key in values.allKeys where !Key.common.contains(key.stringValue) {
                fields[key.stringValue] = try values.decode(PaintJSONValue.self, forKey: key)
            }
            let absent = Set(["visible", "opacity"]).filter { !values.contains(PaintCodingKey($0)) }
            content = .unsupported(UnsupportedPaint(type: type, fields: fields, absentCommonKeys: absent))
        }
    }

    private static func decodeContent(type: String, from values: KeyedDecodingContainer<PaintCodingKey>) throws -> PaintContent {
        switch type {
        case "solid":
            return .solid(SolidPaint(color: try values.decode(PaintColorBinding.self, forKey: Key.color)))
        case "gradient":
            let kind = try values.decode(GradientPaintKind.self, forKey: Key.gradientKind)
            let stops = try values.decode([PaintGradientStop].self, forKey: Key.stops)
            let gradient = GradientPaint(
                kind: kind,
                handles: try values.decode(GradientHandles.self, forKey: Key.handles),
                stops: stops
            )
            guard gradient.isValid, gradient.stops.count == stops.count else { throw InvalidContent() }
            return .gradient(gradient)
        case "image":
            return .image(ImageAssetPaint(
                asset: try values.decode(PaintAssetReference.self, forKey: Key.asset),
                scaleMode: try values.decode(ImageScaleMode.self, forKey: Key.scaleMode),
                quarterTurns: try values.decodeIfPresent(Int.self, forKey: Key.quarterTurns) ?? 0,
                cropRect: try values.decodeIfPresent(PaintRect.self, forKey: Key.cropRect) ?? .unit,
                tileScale: try values.decodeIfPresent(Double.self, forKey: Key.tileScale) ?? 1,
                adjustments: try values.decodeIfPresent(ImageAdjustments.self, forKey: Key.adjustments) ?? .identity
            ))
        case "generated":
            return .generated(GeneratedPaint(
                generator: try values.decode(GeneratedPaintGenerator.self, forKey: Key.generator),
                parameters: try values.decodeIfPresent([String: PaintJSONValue].self, forKey: Key.parameters) ?? [:]
            ))
        default:
            throw InvalidContent()
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: PaintCodingKey.self)
        try values.encode(id, forKey: Key.id)
        try values.encode(content.typeIdentifier, forKey: Key.type)
        var absent: Set<String> = []
        if case .unsupported(let unsupported) = content { absent = unsupported.absentCommonKeys }
        if !(absent.contains("visible") && isVisible) {
            try values.encode(isVisible, forKey: Key.visible)
        }
        if !(absent.contains("opacity") && opacity == 1) {
            try values.encode(opacity, forKey: Key.opacity)
        }

        switch content {
        case .solid(let solid):
            try values.encode(blendMode, forKey: Key.blendMode)
            try values.encode(solid.color, forKey: Key.color)
        case .gradient(let gradient):
            try values.encode(blendMode, forKey: Key.blendMode)
            try values.encode(gradient.kind, forKey: Key.gradientKind)
            try values.encode(gradient.handles, forKey: Key.handles)
            try values.encode(gradient.stops, forKey: Key.stops)
        case .image(let image):
            try values.encode(blendMode, forKey: Key.blendMode)
            try values.encode(image.asset, forKey: Key.asset)
            try values.encode(image.scaleMode, forKey: Key.scaleMode)
            try values.encode(image.quarterTurns, forKey: Key.quarterTurns)
            try values.encode(image.cropRect, forKey: Key.cropRect)
            try values.encode(image.tileScale, forKey: Key.tileScale)
            try values.encode(image.adjustments, forKey: Key.adjustments)
        case .generated(let generated):
            try values.encode(blendMode, forKey: Key.blendMode)
            try values.encode(generated.generator, forKey: Key.generator)
            try values.encode(generated.parameters, forKey: Key.parameters)
        case .unsupported(let unsupported):
            // Preserved fields (including an uninterpretable blend mode) are written back verbatim.
            for key in unsupported.fields.keys.sorted() where !Key.common.contains(key) {
                try values.encode(unsupported.fields[key], forKey: PaintCodingKey(key))
            }
        }
    }
}

// MARK: - Paint stack

/// An ordered list of paints stored back-to-front. Encoded as a JSON array in that order.
struct PaintStack: Hashable, Sendable, Codable {
    /// Back-to-front: `paints[0]` is painted first, `paints.last` is on top.
    var paints: [Paint]

    init(_ paints: [Paint] = []) { self.paints = paints }
    init(paints: [Paint]) { self.paints = paints }

    static let empty = PaintStack()

    /// A single literal solid paint.
    static func solid(
        hex: String,
        opacity: Double = 1,
        blendMode: PaintBlendMode = .normal,
        id: UUID = UUID()
    ) -> PaintStack {
        PaintStack([.solid(hex: hex, id: id, opacity: opacity, blendMode: blendMode)])
    }

    init(from decoder: Decoder) throws {
        paints = try decoder.singleValueContainer().decode([Paint].self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(paints)
    }

    // MARK: Queries

    var isEmpty: Bool { paints.isEmpty }

    /// Front-to-back order for inspectors, which list the top paint first.
    var topFirst: [Paint] { paints.reversed() }

    var renderablePaints: [Paint] { paints.filter(\.contributesToRendering) }

    /// Nothing visible would be drawn.
    var isVisuallyEmpty: Bool { renderablePaints.isEmpty }

    var containsUnsupportedPaints: Bool { paints.contains { $0.content.isUnsupported } }

    subscript(id id: UUID) -> Paint? {
        paints.first { $0.id == id }
    }

    func index(of id: UUID) -> Int? { paints.firstIndex { $0.id == id } }

    /// The first literal solid color from the top, used for swatches and legacy adapters.
    var topSolidColor: PaintColor? {
        for paint in paints.reversed() where paint.isVisible {
            if case .solid(let solid) = paint.content, case .literal(let color) = solid.color { return color }
        }
        return nil
    }

    /// Image assets referenced by paints, in stack order and without duplicates.
    var referencedAssets: [PaintAssetReference] {
        var seen = Set<PaintAssetReference>()
        return paints.compactMap { paint -> PaintAssetReference? in
            guard case .image(let image) = paint.content, seen.insert(image.asset).inserted else { return nil }
            return image.asset
        }
    }

    // MARK: Mutations

    /// Adds a paint above every existing paint.
    mutating func addOnTop(_ paint: Paint) { paints.append(paint) }

    /// Inserts at a position in the inspector's top-first list (0 is the new top).
    mutating func insert(_ paint: Paint, atTopFirstIndex index: Int) {
        let clamped = Swift.min(Swift.max(0, index), paints.count)
        paints.insert(paint, at: paints.count - clamped)
    }

    @discardableResult
    mutating func remove(id: UUID) -> Paint? {
        guard let index = index(of: id) else { return nil }
        return paints.remove(at: index)
    }

    /// Applies `body` to the paint with `id`. Returns whether the paint existed.
    @discardableResult
    mutating func update(id: UUID, _ body: (inout Paint) -> Void) -> Bool {
        guard let index = index(of: id) else { return false }
        body(&paints[index])
        return true
    }

    mutating func setVisible(_ isVisible: Bool, id: UUID) {
        update(id: id) { $0.isVisible = isVisible }
    }

    /// `List.onMove` semantics expressed in the top-first order the inspector displays.
    mutating func move(fromTopFirstOffsets source: IndexSet, toTopFirstOffset destination: Int) {
        var topFirst = self.topFirst
        let moving = source.sorted().filter { topFirst.indices.contains($0) }.map { topFirst[$0] }
        guard !moving.isEmpty else { return }
        let destination = Swift.min(Swift.max(0, destination), topFirst.count)
        let insertion = destination - source.filter { $0 < destination }.count
        for offset in source.sorted(by: >) where topFirst.indices.contains(offset) { topFirst.remove(at: offset) }
        topFirst.insert(contentsOf: moving, at: Swift.min(insertion, topFirst.count))
        paints = topFirst.reversed()
    }

    /// Moves one paint toward the top (`steps > 0`) or the back (`steps < 0`).
    mutating func move(id: UUID, by steps: Int) {
        guard let index = index(of: id) else { return }
        let target = Swift.min(Swift.max(0, index + steps), paints.count - 1)
        guard target != index else { return }
        let paint = paints.remove(at: index)
        paints.insert(paint, at: target)
    }

    /// Inserts a copy (with new IDs) directly above the original and returns the copy's ID.
    @discardableResult
    mutating func duplicate(id: UUID, makeID: (UUID) -> UUID = { _ in UUID() }) -> UUID? {
        guard let index = index(of: id) else { return nil }
        let copy = paints[index].remappingIDs(makeID)
        paints.insert(copy, at: index + 1)
        return copy.id
    }

    /// A copy whose paint and stop IDs are remapped, e.g. when pasting a layer.
    func remappingIDs(_ makeID: (UUID) -> UUID) -> PaintStack {
        PaintStack(paints.map { $0.remappingIDs(makeID) })
    }

    /// Rewrites every image asset path, e.g. absolute ↔ package-relative during save and load.
    mutating func rewriteAssetPaths(_ transform: (PaintAssetReference) throws -> String) rethrows {
        for index in paints.indices {
            guard case .image(var image) = paints[index].content else { continue }
            image.asset.path = try transform(image.asset)
            paints[index].content = .image(image)
        }
    }
}
