import CoreGraphics
import Foundation

// MARK: - Terminal metrics

/// Marker and cap sizes as functions of stroke weight. Triangle proportions match the legacy
/// install arrow so migrated designs keep their look.
enum StrokeTerminalMetrics {
    static func triangleLength(weight: CGFloat) -> CGFloat { 14 + 0.9 * max(0, weight) }
    static func triangleWidth(weight: CGFloat) -> CGFloat { 12 + 1.15 * max(0, weight) }
    static func lineArrowArmLength(weight: CGFloat) -> CGFloat { 0.75 * triangleLength(weight: weight) }
    static let lineArrowHalfAngle: CGFloat = .pi * 40 / 180
    static func circleDiameter(weight: CGFloat) -> CGFloat { 6 + 2 * max(0, weight) }
    static func diamondSize(weight: CGFloat) -> CGFloat { 8 + 2.2 * max(0, weight) }

    /// Arc-length distance the shaft is trimmed back from an endpoint so it never pokes through a
    /// marker tip while still overlapping the marker (no seams once unioned).
    static func setback(for terminal: StrokeTerminal, weight: CGFloat) -> CGFloat {
        let weight = max(0, weight)
        switch terminal {
        case .none, .round, .square, .reversedTriangle, .circle, .diamond:
            return 0
        case .lineArrow:
            return weight / 2
        case .triangle:
            let length = triangleLength(weight: weight)
            let width = triangleWidth(weight: weight)
            // The triangle is `width * s / length` wide at distance s from its tip; the shaft fits
            // once that reaches the stroke weight.
            return min(length, max(length * 0.5, length * weight / width))
        }
    }
}

// MARK: - Segments

/// A cubic (or straight) segment in layer space.
struct VectorSegment: Equatable, Sendable {
    var start: CGPoint
    var control1: CGPoint
    var control2: CGPoint
    var end: CGPoint
    var isLine: Bool

    static func line(_ start: CGPoint, _ end: CGPoint) -> VectorSegment {
        VectorSegment(start: start, control1: start, control2: end, end: end, isLine: true)
    }

    static func cubic(_ start: CGPoint, _ control1: CGPoint, _ control2: CGPoint, _ end: CGPoint) -> VectorSegment {
        VectorSegment(start: start, control1: control1, control2: control2, end: end, isLine: false)
    }

    func point(at t: CGFloat) -> CGPoint {
        if isLine { return start + (end - start) * t }
        let mt = 1 - t
        let a = mt * mt * mt, b = 3 * mt * mt * t, c = 3 * mt * t * t, d = t * t * t
        return CGPoint(
            x: a * start.x + b * control1.x + c * control2.x + d * end.x,
            y: a * start.y + b * control1.y + c * control2.y + d * end.y
        )
    }

    /// De Casteljau split.
    func split(at t: CGFloat) -> (VectorSegment, VectorSegment) {
        let t = min(1, max(0, t))
        if isLine {
            let middle = point(at: t)
            return (.line(start, middle), .line(middle, end))
        }
        let p01 = start + (control1 - start) * t
        let p12 = control1 + (control2 - control1) * t
        let p23 = control2 + (end - control2) * t
        let p012 = p01 + (p12 - p01) * t
        let p123 = p12 + (p23 - p12) * t
        let middle = p012 + (p123 - p012) * t
        return (.cubic(start, p01, p012, middle), .cubic(middle, p123, p23, end))
    }

    private static let sampleCount = 48

    private var samples: [CGFloat] {
        var lengths: [CGFloat] = [0]
        lengths.reserveCapacity(Self.sampleCount + 1)
        var previous = start
        for index in 1...Self.sampleCount {
            let next = point(at: CGFloat(index) / CGFloat(Self.sampleCount))
            lengths.append(lengths[index - 1] + previous.distance(to: next))
            previous = next
        }
        return lengths
    }

    var length: CGFloat {
        isLine ? start.distance(to: end) : samples.last ?? 0
    }

    /// Parameter at an arc-length distance from the start, by sampled inversion.
    func parameter(atLength distance: CGFloat) -> CGFloat {
        if isLine {
            let total = length
            return total > 0 ? min(1, max(0, distance / total)) : 0
        }
        let lengths = samples
        guard let total = lengths.last, total > 0 else { return 0 }
        let target = min(total, max(0, distance))
        var index = 1
        while index < lengths.count, lengths[index] < target { index += 1 }
        guard index < lengths.count else { return 1 }
        let span = lengths[index] - lengths[index - 1]
        let fraction = span > 0 ? (target - lengths[index - 1]) / span : 0
        return (CGFloat(index - 1) + fraction) / CGFloat(Self.sampleCount)
    }

    /// Direction of travel leaving `start`, falling back through the handles for degenerate controls.
    var startDirection: CGVector? {
        for candidate in [control1, control2, end] {
            if let direction = (candidate - start).normalized { return direction }
        }
        return nil
    }

    /// Direction of travel arriving at `end`.
    var endDirection: CGVector? {
        for candidate in [control2, control1, start] {
            if let direction = (end - candidate).normalized { return direction }
        }
        return nil
    }

    func append(to path: CGMutablePath) {
        if isLine {
            path.addLine(to: end)
        } else {
            path.addCurve(to: end, control1: control1, control2: control2)
        }
    }
}

/// Converts normalized geometry into layer-space segments, applying corner radii.
enum VectorSegmentBuilder {
    /// Maps `path` into `rect`, then applies `transform` (e.g. rotation about the layer center).
    /// Corner radii and stroke weights are applied after mapping, so they stay in points under
    /// non-uniform frame scaling.
    static func segments(for path: VectorPath, in rect: CGRect, transform: CGAffineTransform = .identity) -> [VectorSegment] {
        let nodes = path.nodes
        let count = nodes.count
        guard count >= 2 else { return [] }
        let map = { (point: VectorPoint) in point.mapped(into: rect).applying(transform) }
        let points = nodes.map { map($0.point) }
        let outs = nodes.map { $0.outControl.map(map) }
        let ins = nodes.map { $0.inControl.map(map) }
        let segmentCount = path.isClosed ? count : count - 1

        func isStraight(from index: Int) -> Bool {
            outs[index] == nil && ins[(index + 1) % count] == nil
        }

        struct Corner {
            var entry: CGPoint
            var exit: CGPoint
            var arc: VectorSegment
        }

        var corners = [Corner?](repeating: nil, count: count)
        for index in 0..<count {
            let radius = CGFloat(nodes[index].cornerRadius)
            guard radius > 0,
                  path.isClosed || (index > 0 && index < count - 1) else { continue }
            let previous = (index - 1 + count) % count
            let next = (index + 1) % count
            guard isStraight(from: previous), isStraight(from: index) else { continue }
            let vertex = points[index]
            guard let towardPrevious = (points[previous] - vertex).normalized,
                  let towardNext = (points[next] - vertex).normalized else { continue }
            let cosine = min(1, max(-1, towardPrevious.dx * towardNext.dx + towardPrevious.dy * towardNext.dy))
            let interior = acos(cosine)
            guard interior > 0.001, interior < .pi - 0.001 else { continue }
            let tanHalf = tan(interior / 2)
            let available = min(points[previous].distance(to: vertex), points[next].distance(to: vertex)) / 2
            let tangentDistance = min(radius / tanHalf, available)
            let effectiveRadius = tangentDistance * tanHalf
            let entry = vertex + towardPrevious * tangentDistance
            let exit = vertex + towardNext * tangentDistance
            let handle = 4.0 / 3.0 * tan((.pi - interior) / 4) * effectiveRadius
            corners[index] = Corner(
                entry: entry,
                exit: exit,
                arc: .cubic(entry, entry - towardPrevious * handle, exit - towardNext * handle, exit)
            )
        }

        var segments: [VectorSegment] = []
        segments.reserveCapacity(segmentCount * 2)
        for index in 0..<segmentCount {
            let next = (index + 1) % count
            if isStraight(from: index) {
                segments.append(.line(corners[index]?.exit ?? points[index], corners[next]?.entry ?? points[next]))
            } else {
                segments.append(.cubic(points[index], outs[index] ?? points[index], ins[next] ?? points[next], points[next]))
            }
            if let corner = corners[next], path.isClosed || next != 0 {
                segments.append(corner.arc)
            }
        }
        return segments
    }

    static func cgPath(for segments: [VectorSegment], closed: Bool) -> CGPath {
        let path = CGMutablePath()
        guard let first = segments.first else { return path }
        path.move(to: first.start)
        for segment in segments { segment.append(to: path) }
        if closed { path.closeSubpath() }
        return path
    }

    /// Removes `startDistance` and `endDistance` of arc length from an open contour.
    static func trimmed(_ segments: [VectorSegment], startDistance: CGFloat, endDistance: CGFloat) -> [VectorSegment] {
        let lengths = segments.map(\.length)
        let total = lengths.reduce(0, +)
        guard total > startDistance + endDistance else { return [] }

        var result = segments
        var resultLengths = lengths
        var remaining = max(0, startDistance)
        while remaining > 0, let first = result.first {
            let length = resultLengths[0]
            if length <= remaining {
                remaining -= length
                result.removeFirst()
                resultLengths.removeFirst()
            } else {
                let tail = first.split(at: first.parameter(atLength: remaining)).1
                result[0] = tail
                resultLengths[0] = tail.length
                remaining = 0
            }
        }

        remaining = max(0, endDistance)
        while remaining > 0, let last = result.last {
            let length = resultLengths[resultLengths.count - 1]
            if length <= remaining {
                remaining -= length
                result.removeLast()
                resultLengths.removeLast()
            } else {
                result[result.count - 1] = last.split(at: last.parameter(atLength: length - remaining)).0
                remaining = 0
            }
        }
        return result
    }
}

// MARK: - Outline

/// A stroke rendered as a single fillable outline (nonzero winding) in layer space.
///
/// - Center strokes use a normal stroked path.
/// - Inside strokes are `stroke(2w) ∩ fill`; outside strokes are `stroke(2w) − fill`.
/// - Open shafts are trimmed by marker setbacks, then start/end terminals (oriented by the actual
///   mapped endpoint tangents) are unioned with the shaft.
///
/// Every stroke paint fills the same `outline`, so stacked translucent paints never show seams.
struct VectorStrokeOutline {
    /// The fillable stroke outline. Empty when the weight is zero or the geometry is degenerate.
    let outline: CGPath
    /// The closed fill region in layer space, or `nil` for open paths.
    let fillRegion: CGPath?
    /// The mapped centerline (untrimmed).
    let centerline: CGPath
    /// Outward unit direction at the start endpoint of an open path (pointing away from the path).
    let startDirection: CGVector?
    /// Outward unit direction at the end endpoint of an open path.
    let endDirection: CGVector?

    init(
        geometry: VectorGeometry,
        style: StrokeOutlineStyle,
        in rect: CGRect,
        transform: CGAffineTransform = .identity
    ) {
        let weight = CGFloat(StrokeSettings.clampedWeight(style.weight))
        let join = style.join.cgLineJoin
        let miterLimit = CGFloat(max(1, style.miterLimit))

        switch geometry {
        case .rectangle(let cornerRadius):
            let region = Self.rectanglePath(rect, cornerRadius: cornerRadius, transform: transform)
            centerline = region
            fillRegion = region
            startDirection = nil
            endDirection = nil
            outline = Self.closedOutline(region, weight: weight, alignment: style.alignment, join: join, miterLimit: miterLimit)
        case .ellipse:
            var transform = transform
            let region = CGPath(ellipseIn: rect.standardized, transform: &transform)
            centerline = region
            fillRegion = region
            startDirection = nil
            endDirection = nil
            outline = Self.closedOutline(region, weight: weight, alignment: style.alignment, join: join, miterLimit: miterLimit)
        case .path(let path):
            let segments = VectorSegmentBuilder.segments(for: path, in: rect, transform: transform)
            let mapped = VectorSegmentBuilder.cgPath(for: segments, closed: path.isClosed)
            centerline = mapped
            if path.isClosed {
                fillRegion = mapped
                startDirection = nil
                endDirection = nil
                outline = Self.closedOutline(mapped, weight: weight, alignment: style.alignment, join: join, miterLimit: miterLimit)
            } else {
                fillRegion = nil
                let start = segments.first?.startDirection.map { -$0 }
                let end = segments.last?.endDirection
                startDirection = start
                endDirection = end
                outline = Self.openOutline(
                    segments,
                    weight: weight,
                    join: join,
                    miterLimit: miterLimit,
                    startTerminal: style.startTerminal,
                    startDirection: start,
                    endTerminal: style.endTerminal,
                    endDirection: end
                )
            }
        }
    }

    /// Visual bounds: the stroke outline (including outside strokes and terminals) united with
    /// the geometry so zero-weight strokes still select by their frame.
    var bounds: CGRect {
        let geometryBounds = centerline.boundingBoxOfPath
        guard !outline.isEmpty else { return geometryBounds }
        return outline.boundingBoxOfPath.union(geometryBounds)
    }

    /// The region that accepts clicks: visible stroke outline, optionally the fill, expanded by a
    /// tolerance. Callers pass `screenTolerance / zoomScale` for a constant on-screen slop.
    func hitRegion(tolerance: CGFloat, includeFill: Bool) -> CGPath {
        var region: CGPath? = outline.isEmpty ? nil : outline
        if includeFill, let fillRegion, !fillRegion.isEmpty {
            region = region.map { $0.union(fillRegion, using: .winding) } ?? fillRegion
        }
        // A zero-weight open path still needs a grabbable centerline.
        let source = region ?? centerline
        guard tolerance > 0 else { return source }
        let slop = source.copy(strokingWithWidth: tolerance * 2, lineCap: .round, lineJoin: .round, miterLimit: 1)
        return region.map { $0.union(slop, using: .winding) } ?? slop
    }

    func hitTest(_ point: CGPoint, tolerance: CGFloat, includeFill: Bool) -> Bool {
        hitRegion(tolerance: tolerance, includeFill: includeFill).contains(point, using: .winding)
    }

    // MARK: Builders

    static func rectanglePath(_ rect: CGRect, cornerRadius: Double, transform: CGAffineTransform) -> CGPath {
        var transform = transform
        let rect = rect.standardized
        let radius = min(CGFloat(max(0, cornerRadius)), min(rect.width, rect.height) / 2)
        guard radius > 0 else { return CGPath(rect: rect, transform: &transform) }
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: &transform)
    }

    private static func closedOutline(
        _ region: CGPath,
        weight: CGFloat,
        alignment: StrokeAlignment,
        join: CGLineJoin,
        miterLimit: CGFloat
    ) -> CGPath {
        guard weight > 0, !region.isEmpty else { return CGMutablePath() }
        switch alignment {
        case .center:
            return region
                .copy(strokingWithWidth: weight, lineCap: .butt, lineJoin: join, miterLimit: miterLimit)
                .normalized(using: .winding)
        case .inside:
            return region
                .copy(strokingWithWidth: weight * 2, lineCap: .butt, lineJoin: join, miterLimit: miterLimit)
                .intersection(region, using: .winding)
        case .outside:
            return region
                .copy(strokingWithWidth: weight * 2, lineCap: .butt, lineJoin: join, miterLimit: miterLimit)
                .subtracting(region, using: .winding)
        }
    }

    private static func openOutline(
        _ segments: [VectorSegment],
        weight: CGFloat,
        join: CGLineJoin,
        miterLimit: CGFloat,
        startTerminal: StrokeTerminal,
        startDirection: CGVector?,
        endTerminal: StrokeTerminal,
        endDirection: CGVector?
    ) -> CGPath {
        guard weight > 0, let first = segments.first, let last = segments.last else { return CGMutablePath() }
        let startPoint = first.start
        let endPoint = last.end
        let shaftSegments = VectorSegmentBuilder.trimmed(
            segments,
            startDistance: StrokeTerminalMetrics.setback(for: startTerminal, weight: weight),
            endDistance: StrokeTerminalMetrics.setback(for: endTerminal, weight: weight)
        )

        var pieces: [CGPath] = []
        if !shaftSegments.isEmpty {
            pieces.append(
                VectorSegmentBuilder.cgPath(for: shaftSegments, closed: false)
                    .copy(strokingWithWidth: weight, lineCap: .butt, lineJoin: join, miterLimit: miterLimit)
            )
        }
        // A degenerate path (all points coincide) has no direction; draw caps facing +x so a
        // single click still produces a visible dot for round/square terminals.
        let fallback = CGVector(dx: 1, dy: 0)
        if let terminal = terminalPath(startTerminal, at: startPoint, direction: startDirection ?? -fallback, weight: weight) {
            pieces.append(terminal)
        }
        if let terminal = terminalPath(endTerminal, at: endPoint, direction: endDirection ?? fallback, weight: weight) {
            pieces.append(terminal)
        }

        guard var result = pieces.first else { return CGMutablePath() }
        for piece in pieces.dropFirst() {
            result = result.union(piece, using: .winding)
        }
        return pieces.count == 1 ? result.normalized(using: .winding) : result
    }

    /// Terminal geometry at `point`, where `direction` is the outward unit tangent.
    static func terminalPath(_ terminal: StrokeTerminal, at point: CGPoint, direction: CGVector, weight: CGFloat) -> CGPath? {
        let normal = CGVector(dx: -direction.dy, dy: direction.dx)
        let halfWeight = weight / 2
        switch terminal {
        case .none:
            return nil
        case .round:
            return CGPath(ellipseIn: CGRect(x: point.x - halfWeight, y: point.y - halfWeight, width: weight, height: weight), transform: nil)
        case .square:
            return polygon([
                point + normal * halfWeight,
                point + normal * halfWeight + direction * halfWeight,
                point - normal * halfWeight + direction * halfWeight,
                point - normal * halfWeight
            ])
        case .lineArrow:
            let tip = point - direction * halfWeight
            let arm = StrokeTerminalMetrics.lineArrowArmLength(weight: weight)
            let angle = StrokeTerminalMetrics.lineArrowHalfAngle
            let back = direction * (-arm * cos(angle))
            let side = normal * (arm * sin(angle))
            let chevron = CGMutablePath()
            chevron.move(to: tip + back + side)
            chevron.addLine(to: tip)
            chevron.addLine(to: tip + back - side)
            return chevron.copy(strokingWithWidth: weight, lineCap: .round, lineJoin: .round, miterLimit: 1)
        case .triangle:
            let length = StrokeTerminalMetrics.triangleLength(weight: weight)
            let halfWidth = StrokeTerminalMetrics.triangleWidth(weight: weight) / 2
            let base = point - direction * length
            return polygon([point, base + normal * halfWidth, base - normal * halfWidth])
        case .reversedTriangle:
            let length = StrokeTerminalMetrics.triangleLength(weight: weight)
            let halfWidth = StrokeTerminalMetrics.triangleWidth(weight: weight) / 2
            return polygon([point + normal * halfWidth, point - direction * length, point - normal * halfWidth])
        case .circle:
            let radius = StrokeTerminalMetrics.circleDiameter(weight: weight) / 2
            return CGPath(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2), transform: nil)
        case .diamond:
            let half = StrokeTerminalMetrics.diamondSize(weight: weight) / 2
            return polygon([point + direction * half, point + normal * half, point - direction * half, point - normal * half])
        }
    }

    private static func polygon(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }
}

// MARK: - Vector math

extension CGPoint {
    fileprivate static func + (lhs: CGPoint, rhs: CGVector) -> CGPoint { CGPoint(x: lhs.x + rhs.dx, y: lhs.y + rhs.dy) }
    fileprivate static func - (lhs: CGPoint, rhs: CGVector) -> CGPoint { CGPoint(x: lhs.x - rhs.dx, y: lhs.y - rhs.dy) }
    fileprivate static func - (lhs: CGPoint, rhs: CGPoint) -> CGVector { CGVector(dx: lhs.x - rhs.x, dy: lhs.y - rhs.y) }

    fileprivate func distance(to other: CGPoint) -> CGFloat { hypot(other.x - x, other.y - y) }
}

extension CGVector {
    fileprivate static func * (lhs: CGVector, rhs: CGFloat) -> CGVector { CGVector(dx: lhs.dx * rhs, dy: lhs.dy * rhs) }
    fileprivate static prefix func - (vector: CGVector) -> CGVector { CGVector(dx: -vector.dx, dy: -vector.dy) }

    fileprivate var normalized: CGVector? {
        let length = hypot(dx, dy)
        guard length > 1e-9, length.isFinite else { return nil }
        return CGVector(dx: dx / length, dy: dy / length)
    }
}
