import AppKit
import SwiftUI

// Shared paint rendering for the editor canvas, screenshots, template previews, and export.
//
// `FillStackView` draws a `PaintStack` back-to-front into its frame, isolated in its own compositing
// group so per-paint blend modes only affect paints beneath them in the same stack. Owners clip it:
// closed geometry with `paintStackFill(_:)`, glyphs with `foregroundPaintStack(_:)`, strokes by
// filling the stroke outline path. Gradients are drawn in normalized layer space so handles and
// gradient shape stretch with the layer, matching `FillStackSampler`, which computes the same colors
// without rendering for automatic contrast.

// MARK: - Bridges

extension PaintColor {
    var swiftUIColor: Color {
        Color(.sRGB, red: redComponent, green: greenComponent, blue: blueComponent, opacity: alpha)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: redComponent, green: greenComponent, blue: blueComponent, alpha: alpha)
    }

    var cgColor: CGColor {
        CGColor(srgbRed: redComponent, green: greenComponent, blue: blueComponent, alpha: alpha)
    }

    /// Converts any SwiftUI color through sRGB, quantizing channels to 8 bits.
    init?(_ color: Color) {
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(
            redComponent: srgb.redComponent,
            greenComponent: srgb.greenComponent,
            blueComponent: srgb.blueComponent,
            alpha: srgb.alphaComponent
        )
    }
}

extension PaintBlendMode {
    var swiftUIBlendMode: BlendMode {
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
        case .hue: .hue
        case .saturation: .saturation
        case .color: .color
        case .luminosity: .luminosity
        }
    }

    var cgBlendMode: CGBlendMode {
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
        case .hue: .hue
        case .saturation: .saturation
        case .color: .color
        case .luminosity: .luminosity
        }
    }
}

extension GradientPaint {
    var swiftUIGradient: Gradient {
        Gradient(stops: stops.map { Gradient.Stop(color: $0.color.swiftUIColor, location: $0.position) })
    }
}

// MARK: - Environment

/// How image paints are produced.
enum PaintRenderQuality: Sendable, Equatable {
    /// Rendered synchronously at full resolution. Required for `ImageRenderer` (screenshots, export).
    case final
    /// Rendered asynchronously at full resolution; the previous image stays up until the new one lands.
    case interactive
    /// Rendered asynchronously at reduced resolution, for use while a gesture is in progress.
    case draft

    var resolutionFactor: Double { self == .draft ? 0.5 : 1 }
}

/// Renders generated paints. Hosts install a renderer that knows document context (template artwork,
/// web pages) and fall back to `builtIn` for self-contained generators.
struct GeneratedPaintRenderer: Sendable {
    let render: @MainActor @Sendable (GeneratedPaint, CGSize) -> AnyView?

    init(render: @escaping @MainActor @Sendable (GeneratedPaint, CGSize) -> AnyView?) {
        self.render = render
    }

    /// Gradient presets and seeded grain.
    static let builtIn = GeneratedPaintRenderer { paint, _ in
        switch paint.generator {
        case .gradientPreset:
            return AnyView(ArtboardGradientView(gradient: ArtboardGradient.preset(id: paint.gradientPresetID ?? ArtboardGradient.defaultID)))
        case .grain:
            return AnyView(SeededGrainView(seed: paint.grainSeed, density: paint.grainDensity))
        default:
            return nil
        }
    }

    /// Tries this renderer first, then `fallback`.
    func withFallback(_ fallback: GeneratedPaintRenderer) -> GeneratedPaintRenderer {
        GeneratedPaintRenderer { paint, size in render(paint, size) ?? fallback.render(paint, size) }
    }
}

private struct PaintRenderQualityKey: EnvironmentKey {
    static let defaultValue: PaintRenderQuality = .final
}

private struct GeneratedPaintRendererKey: EnvironmentKey {
    static let defaultValue: GeneratedPaintRenderer = .builtIn
}

private struct PaintImageProcessorKey: EnvironmentKey {
    static let defaultValue: PaintImageProcessor = .shared
}

extension EnvironmentValues {
    /// Defaults to `.final` so offscreen rendering is always complete; the live canvas should set
    /// `.interactive` (and `.draft` during drags).
    var paintRenderQuality: PaintRenderQuality {
        get { self[PaintRenderQualityKey.self] }
        set { self[PaintRenderQualityKey.self] = newValue }
    }

    var generatedPaintRenderer: GeneratedPaintRenderer {
        get { self[GeneratedPaintRendererKey.self] }
        set { self[GeneratedPaintRendererKey.self] = newValue }
    }

    var paintImageProcessor: PaintImageProcessor {
        get { self[PaintImageProcessorKey.self] }
        set { self[PaintImageProcessorKey.self] = newValue }
    }
}

// MARK: - Stack view

/// Draws a paint stack back-to-front across its frame. Hidden, zero-opacity, and unsupported paints
/// are skipped. Hit testing is disabled; owners provide their own hit shapes.
///
/// `bleed` is how far the frame extends past the owner's layer box on each side. Paints stay
/// positioned in layer-box coordinates -- a gradient's handles mean the same thing with or without
/// bleed -- but solids and gradients also cover the bleed. A stroke needs this: its outline (outside
/// alignment, caps, arrowheads) reaches past the layer box, and paint confined to the box left
/// those parts unpainted, so every terminal was cut off exactly at the bounding box.
struct FillStackView: View {
    let stack: PaintStack
    /// The color behind the owner, used to resolve automatic-contrast solid paints.
    var automaticBackdrop: PaintColor? = nil
    var bleed: EdgeInsets = EdgeInsets()

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(stack.renderablePaints) { paint in
                    PaintLayerView(paint: paint, size: proxy.size, automaticBackdrop: automaticBackdrop, bleed: bleed)
                        .opacity(paint.opacity)
                        .blendMode(paint.blendMode.swiftUIBlendMode)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .compositingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One paint filling `size`, before paint opacity and blend mode are applied. With `bleed`, `size`
/// is the whole frame and the layer box sits inside it; see `FillStackView`.
struct PaintLayerView: View {
    let paint: Paint
    let size: CGSize
    var automaticBackdrop: PaintColor? = nil
    var bleed: EdgeInsets = EdgeInsets()

    @Environment(\.generatedPaintRenderer) private var generatedRenderer

    private var layerSize: CGSize {
        CGSize(
            width: max(0, size.width - bleed.leading - bleed.trailing),
            height: max(0, size.height - bleed.top - bleed.bottom)
        )
    }

    var body: some View {
        content
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
    }

    @ViewBuilder
    private var content: some View {
        switch paint.content {
        case .solid(let solid):
            Rectangle().fill(solid.color.resolved(against: automaticBackdrop).swiftUIColor)
        case .gradient(let gradient):
            GradientPaintView(gradient: gradient, bleed: bleed)
        case .image(let image):
            // Images are placed against the layer box (fit, fill, crop, tile all refer to it) and
            // do not extend into the bleed.
            ImageAssetPaintView(paint: image, size: layerSize)
                .frame(width: layerSize.width, height: layerSize.height, alignment: .topLeading)
                .offset(x: bleed.leading, y: bleed.top)
        case .generated(let generated):
            if let view = generatedRenderer.render(generated, layerSize) {
                view
                    .frame(width: layerSize.width, height: layerSize.height, alignment: .topLeading)
                    .offset(x: bleed.leading, y: bleed.top)
            } else {
                Color.clear
            }
        case .unsupported:
            Color.clear
        }
    }
}

// MARK: - Owner conveniences

extension Shape {
    /// Fills closed geometry with a paint stack.
    func paintStackFill(
        _ stack: PaintStack,
        automaticBackdrop: PaintColor? = nil,
        style: FillStyle = FillStyle(),
        bleed: EdgeInsets = EdgeInsets()
    ) -> some View {
        FillStackView(stack: stack, automaticBackdrop: automaticBackdrop, bleed: bleed)
            .clipShape(self, style: style)
    }
}

extension View {
    /// Paints a stack through this view's coverage, e.g. masked to `Text` or SF Symbol glyphs. The
    /// receiver keeps its layout but is only used as the mask.
    func foregroundPaintStack(_ stack: PaintStack, automaticBackdrop: PaintColor? = nil) -> some View {
        hidden()
            .overlay {
                FillStackView(stack: stack, automaticBackdrop: automaticBackdrop)
                    .mask { self }
            }
    }
}

// MARK: - Gradients

/// Linear, radial, angular, and diamond gradients in normalized layer space.
struct GradientPaintView: View {
    let gradient: GradientPaint
    var bleed: EdgeInsets = EdgeInsets()

    var body: some View {
        Canvas { context, size in
            Self.draw(gradient, in: &context, size: size, bleed: bleed)
        }
    }

    /// `size` is the canvas; the layer box is that minus `bleed`. Handles are in the layer box's
    /// unit space, and the fill covers the whole canvas, so beyond the box a gradient continues
    /// past its end stops rather than stopping at the box edge.
    static func draw(_ gradient: GradientPaint, in context: inout GraphicsContext, size: CGSize, bleed: EdgeInsets = EdgeInsets()) {
        let layerW = size.width - bleed.leading - bleed.trailing
        let layerH = size.height - bleed.top - bleed.bottom
        guard layerW > 0, layerH > 0, let last = gradient.stops.last else { return }
        let shadingGradient = gradient.swiftUIGradient
        // Everything the canvas shows, in unit layer space: (0,0,1,1) when there is no bleed.
        let layerRect = CGRect(
            x: -bleed.leading / layerW,
            y: -bleed.top / layerH,
            width: size.width / layerW,
            height: size.height / layerH
        )
        context.translateBy(x: bleed.leading, y: bleed.top)
        context.scaleBy(x: layerW, y: layerH)

        if gradient.kind == .linear {
            context.fill(
                Path(layerRect),
                with: .linearGradient(
                    shadingGradient,
                    startPoint: gradient.handles.origin.cgPoint,
                    endPoint: gradient.handles.primary.cgPoint,
                    options: []
                )
            )
            return
        }

        // Radial, angular, and diamond are drawn in gradient space, where the handles map the unit
        // circle onto the gradient's ellipse.
        guard gradient.handles.isNonDegenerate else {
            context.fill(Path(layerRect), with: .color((gradient.kind == .angular ? gradient.stops[0] : last).color.swiftUIColor))
            return
        }
        let toLayer = gradient.handles.gradientToLayer
        let coverage = layerRect.applying(toLayer.inverted())
        context.concatenate(toLayer)

        switch gradient.kind {
        case .radial:
            context.fill(
                Path(coverage),
                with: .radialGradient(shadingGradient, center: .zero, startRadius: 0, endRadius: 1, options: [])
            )
        case .angular:
            context.fill(Path(coverage), with: .conicGradient(shadingGradient, center: .zero, angle: .zero, options: []))
        case .diamond:
            // t = |u| + |v|: each quadrant is a linear gradient from the center toward (±½, ±½). Quadrants
            // overlap slightly across the axes (where their values agree) to avoid hairline seams.
            let extent = max(abs(coverage.minX), abs(coverage.maxX), abs(coverage.minY), abs(coverage.maxY)) + 1
            let overlap = 0.002
            for (sx, sy) in [(1.0, 1.0), (-1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)] {
                let quadrant = CGRect(
                    x: sx > 0 ? -overlap : -extent,
                    y: sy > 0 ? -overlap : -extent,
                    width: extent + overlap,
                    height: extent + overlap
                )
                context.fill(
                    Path(quadrant),
                    with: .linearGradient(
                        shadingGradient,
                        startPoint: .zero,
                        endPoint: CGPoint(x: 0.5 * sx, y: 0.5 * sy),
                        options: []
                    )
                )
            }
        case .linear:
            break
        }
    }
}

// MARK: - Images

/// Where an image paint is drawn inside its layer, in layer points.
struct ImagePaintPlacement: Equatable, Sendable {
    let scaleMode: ImageScaleMode
    let layerSize: CGSize
    /// Region of the rotated image that is processed and drawn (the crop for `.crop`, else unit).
    let sourceRegion: PaintRect
    /// Where `sourceRegion` is drawn. For `.tile`, the first tile at the layer origin.
    let drawRect: CGRect

    var isTiled: Bool { scaleMode == .tile }

    /// - Parameter imageSize: the rotated image's natural size, one point per pixel.
    init(paint: ImageAssetPaint, layerSize: CGSize, imageSize: CGSize) {
        scaleMode = paint.scaleMode
        self.layerSize = layerSize
        let width = max(imageSize.width, 1)
        let height = max(imageSize.height, 1)
        switch paint.scaleMode {
        case .fill, .fit:
            let scale = paint.scaleMode == .fill
                ? max(layerSize.width / width, layerSize.height / height)
                : min(layerSize.width / width, layerSize.height / height)
            let size = CGSize(width: width * scale, height: height * scale)
            sourceRegion = .unit
            drawRect = CGRect(
                x: (layerSize.width - size.width) / 2,
                y: (layerSize.height - size.height) / 2,
                width: size.width,
                height: size.height
            )
        case .crop:
            sourceRegion = paint.cropRect
            drawRect = CGRect(origin: .zero, size: layerSize)
        case .tile:
            sourceRegion = .unit
            drawRect = CGRect(x: 0, y: 0, width: width * paint.tileScale, height: height * paint.tileScale)
        }
    }

    /// The normalized point in the rotated image under a layer point, or nil outside the image.
    func imagePoint(forLayerPoint point: CGPoint) -> PaintPoint? {
        guard drawRect.width > 0, drawRect.height > 0 else { return nil }
        var u = (point.x - drawRect.minX) / drawRect.width
        var v = (point.y - drawRect.minY) / drawRect.height
        if isTiled {
            u -= floor(u)
            v -= floor(v)
        } else if u < 0 || u > 1 || v < 0 || v > 1 {
            return nil
        }
        return PaintPoint(x: sourceRegion.x + u * sourceRegion.width, y: sourceRegion.y + v * sourceRegion.height)
    }

    /// The processing request for this placement at a display scale and quality. Targets never exceed
    /// the source region's pixels; SwiftUI upsamples beyond that.
    func request(
        for paint: ImageAssetPaint,
        source: PaintImageSourceInfo,
        displayScale: CGFloat,
        quality: PaintRenderQuality
    ) -> PaintImageRequest {
        let rotated = source.pixelSize.rotated(quarterTurns: paint.quarterTurns)
        let regionWidth = Double(rotated.width) * sourceRegion.width
        let regionHeight = Double(rotated.height) * sourceRegion.height
        let factor = Double(max(displayScale, 1)) * quality.resolutionFactor
        var width = min(regionWidth, drawRect.width * factor)
        var height = min(regionHeight, drawRect.height * factor)
        if quality != .final {
            // Bucket live sizes so continuous resizing reuses cache entries.
            width = min(regionWidth, (width / 32).rounded(.up) * 32)
            height = min(regionHeight, (height / 32).rounded(.up) * 32)
        }
        return PaintImageRequest(
            source: source.identity,
            quarterTurns: paint.quarterTurns,
            region: sourceRegion,
            adjustments: paint.adjustments,
            targetPixelSize: PaintPixelSize(CGSize(width: width, height: height))
        )
    }
}

/// An image paint processed through `PaintImageProcessor`. At `.final` quality the image is produced
/// synchronously; otherwise it loads asynchronously and the last compatible image stays visible.
struct ImageAssetPaintView: View {
    let paint: ImageAssetPaint
    let size: CGSize

    @Environment(\.displayScale) private var displayScale
    @Environment(\.paintRenderQuality) private var quality
    @Environment(\.paintImageProcessor) private var processor
    @State private var loaded: ProcessedPaintImage?

    var body: some View {
        if let info = processor.sourceInfo(forPath: paint.asset.path), size.width > 0, size.height > 0 {
            let placement = ImagePaintPlacement(
                paint: paint,
                layerSize: size,
                imageSize: info.pixelSize.rotated(quarterTurns: paint.quarterTurns).cgSize
            )
            let request = placement.request(for: paint, source: info, displayScale: displayScale, quality: quality)
            imageContent(displayedImage(for: request), placement: placement)
                .task(id: request) {
                    guard quality != .final, processor.cachedImage(for: request) == nil else { return }
                    let result = await processor.loadImage(for: request)
                    if !Task.isCancelled, let result { loaded = result }
                }
        } else {
            Color.clear
        }
    }

    private func displayedImage(for request: PaintImageRequest) -> ProcessedPaintImage? {
        if quality == .final { return processor.image(for: request) }
        if let cached = processor.cachedImage(for: request) { return cached }
        // While a new render is in flight, keep showing an image with the same framing.
        guard let loaded,
              loaded.request.source == request.source,
              loaded.request.quarterTurns == request.quarterTurns,
              loaded.request.region == request.region else { return nil }
        return loaded
    }

    @ViewBuilder
    private func imageContent(_ image: ProcessedPaintImage?, placement: ImagePaintPlacement) -> some View {
        if let image {
            if placement.isTiled {
                Image(decorative: image.cgImage, scale: CGFloat(image.cgImage.width) / max(placement.drawRect.width, 0.001))
                    .resizable(resizingMode: .tile)
                    .frame(width: size.width, height: size.height)
            } else {
                Image(decorative: image.cgImage, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: placement.drawRect.width, height: placement.drawRect.height)
                    .offset(x: placement.drawRect.minX, y: placement.drawRect.minY)
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
        } else {
            Color.clear
        }
    }
}

// MARK: - Generated

/// Deterministic film grain. Seed 0 at density 1 reproduces the legacy `GrainOverlay` speck pattern;
/// the paint's opacity and blend mode (typically 15% multiply) are applied by the stack.
struct SeededGrainView: View {
    var seed: Int = 0
    var density: Double = 1

    var body: some View {
        Canvas { context, size in
            let count = Int((650 * max(0, density)).rounded())
            let offset = seed &* 7_919
            for index in 0..<count {
                let x = Self.pseudoRandom(index &* 17 &+ 3 &+ offset) * size.width
                let y = Self.pseudoRandom(index &* 29 &+ 11 &+ offset) * size.height
                let alpha = 0.08 + Self.pseudoRandom(index &* 7 &+ offset) * 0.16
                context.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: 1.1, height: 1.1)),
                    with: .color(.black.opacity(alpha))
                )
            }
        }
        .allowsHitTesting(false)
    }

    static func pseudoRandom(_ seed: Int) -> Double {
        let value = sin(Double(seed) * 12.9898) * 43758.5453
        return value - floor(value)
    }
}

// MARK: - Sampling

/// Computes the colors a paint stack renders without drawing, for automatic contrast. Gradient and
/// solid paints are exact; image paints read a small adjusted thumbnail; generated paints use their
/// built-in approximations.
struct FillStackSampler: Sendable {
    /// Color at a normalized point of the rotated image, or nil when unavailable.
    var imageColor: @Sendable (ImageAssetPaint, PaintPoint) -> PaintColor?
    /// The rotated image's natural size in pixels, or nil when unavailable.
    var imageSize: @Sendable (ImageAssetPaint) -> CGSize?
    /// Color of a generated paint at a normalized layer point for a layer size.
    var generatedColor: @Sendable (GeneratedPaint, PaintPoint, CGSize) -> PaintColor?

    /// Images are treated as transparent; useful for tests and before assets load.
    static let withoutImages = FillStackSampler(
        imageColor: { _, _ in nil },
        imageSize: { _ in nil },
        generatedColor: builtInGeneratedColor
    )

    /// Samples images through a processor's cached thumbnails.
    static func live(processor: PaintImageProcessor = .shared) -> FillStackSampler {
        FillStackSampler(
            imageColor: { paint, point in processor.sampleGrid(for: paint)?.color(at: point) },
            imageSize: { paint in
                processor.sourceInfo(forPath: paint.asset.path)?.pixelSize.rotated(quarterTurns: paint.quarterTurns).cgSize
            },
            generatedColor: builtInGeneratedColor
        )
    }

    @Sendable
    static func builtInGeneratedColor(_ paint: GeneratedPaint, at point: PaintPoint, layerSize: CGSize) -> PaintColor? {
        switch paint.generator {
        case .gradientPreset:
            let colors = ArtboardGradient.preset(id: paint.gradientPresetID ?? ArtboardGradient.defaultID).colors
            let amount = min(1, max(0, (point.x + point.y) / 2))
            return PaintColor(hex: AccessibleContrast.interpolatedHex(colors: colors, amount: amount))
        case .finderTemplate:
            guard let style = paint.templateStyle else { return nil }
            return PaintColor(hex: FinderBackgroundContrast.approximateHex(
                source: .template,
                style: style,
                colorHex: "FFFFFF",
                gradientID: ArtboardGradient.defaultID,
                x: point.x * layerSize.width,
                y: point.y * layerSize.height,
                width: layerSize.width,
                height: layerSize.height
            ))
        default:
            // Grain is a subtle texture and web pages cannot be sampled; both are ignored.
            return nil
        }
    }

    /// The stack's color at a point, composited in isolation (transparent where nothing is painted).
    func color(
        of stack: PaintStack,
        at point: PaintPoint,
        layerSize: CGSize,
        automaticBackdrop: PaintColor? = nil
    ) -> PaintColor {
        var result = PaintBlendMath.RGBA.clear
        for paint in stack.renderablePaints {
            guard let source = color(of: paint.content, at: point, layerSize: layerSize, automaticBackdrop: automaticBackdrop) else {
                continue
            }
            result = PaintBlendMath.composite(
                PaintBlendMath.RGBA(source, opacity: paint.opacity),
                over: result,
                mode: paint.blendMode
            )
        }
        return result.paintColor
    }

    /// The stack's color at a point over an opaque backdrop (normal compositing of the isolated group).
    func color(
        of stack: PaintStack,
        at point: PaintPoint,
        layerSize: CGSize,
        over backdrop: PaintColor,
        automaticBackdrop: PaintColor? = nil
    ) -> PaintColor {
        let isolated = PaintBlendMath.RGBA(color(of: stack, at: point, layerSize: layerSize, automaticBackdrop: automaticBackdrop))
        return PaintBlendMath.composite(isolated, over: PaintBlendMath.RGBA(backdrop), mode: .normal).paintColor
    }

    /// The average color over a normalized region using an evenly spaced grid of samples.
    func averageColor(
        of stack: PaintStack,
        in region: PaintRect,
        layerSize: CGSize,
        over backdrop: PaintColor,
        samplesPerAxis: Int = 3
    ) -> PaintColor {
        let count = max(1, samplesPerAxis)
        var red = 0.0, green = 0.0, blue = 0.0, alpha = 0.0
        for row in 0..<count {
            for column in 0..<count {
                let point = PaintPoint(
                    x: region.x + region.width * (Double(column) + 0.5) / Double(count),
                    y: region.y + region.height * (Double(row) + 0.5) / Double(count)
                )
                let sample = color(of: stack, at: point, layerSize: layerSize, over: backdrop)
                red += sample.redComponent
                green += sample.greenComponent
                blue += sample.blueComponent
                alpha += sample.alpha
            }
        }
        let total = Double(count * count)
        return PaintColor(redComponent: red / total, greenComponent: green / total, blueComponent: blue / total, alpha: alpha / total)
    }

    private func color(
        of content: PaintContent,
        at point: PaintPoint,
        layerSize: CGSize,
        automaticBackdrop: PaintColor?
    ) -> PaintColor? {
        switch content {
        case .solid(let solid):
            return solid.color.resolved(against: automaticBackdrop)
        case .gradient(let gradient):
            return gradient.color(at: point)
        case .image(let image):
            guard let size = imageSize(image) else { return nil }
            let placement = ImagePaintPlacement(paint: image, layerSize: layerSize, imageSize: size)
            let layerPoint = CGPoint(x: point.x * layerSize.width, y: point.y * layerSize.height)
            guard let imagePoint = placement.imagePoint(forLayerPoint: layerPoint) else { return .clear }
            return imageColor(image, imagePoint)
        case .generated(let generated):
            return generatedColor(generated, point, layerSize)
        case .unsupported:
            return nil
        }
    }
}

/// W3C Compositing and Blending Level 1 math in straight-alpha sRGB, matching how the renderer
/// composites paints inside a stack.
enum PaintBlendMath {
    struct RGBA: Equatable, Sendable {
        var red: Double
        var green: Double
        var blue: Double
        var alpha: Double

        static let clear = RGBA(red: 0, green: 0, blue: 0, alpha: 0)

        init(red: Double, green: Double, blue: Double, alpha: Double) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }

        init(_ color: PaintColor, opacity: Double = 1) {
            self.init(
                red: color.redComponent,
                green: color.greenComponent,
                blue: color.blueComponent,
                alpha: color.alpha * min(1, max(0, opacity))
            )
        }

        var paintColor: PaintColor {
            PaintColor(redComponent: red, greenComponent: green, blueComponent: blue, alpha: alpha)
        }

        fileprivate var rgb: RGB { RGB(r: red, g: green, b: blue) }
    }

    fileprivate struct RGB {
        var r: Double
        var g: Double
        var b: Double
    }

    /// Composites `source` over `backdrop` with a blend mode (source-over Porter–Duff).
    static func composite(_ source: RGBA, over backdrop: RGBA, mode: PaintBlendMode) -> RGBA {
        let sourceAlpha = source.alpha
        let backdropAlpha = backdrop.alpha
        let outAlpha = sourceAlpha + backdropAlpha * (1 - sourceAlpha)
        guard outAlpha > 0 else { return .clear }
        let blended = blend(backdrop.rgb, source.rgb, mode: mode)

        func channel(_ cs: Double, _ cb: Double, _ b: Double) -> Double {
            let mixed = (1 - backdropAlpha) * cs + backdropAlpha * b
            return (sourceAlpha * mixed + (1 - sourceAlpha) * backdropAlpha * cb) / outAlpha
        }
        return RGBA(
            red: channel(source.red, backdrop.red, blended.r),
            green: channel(source.green, backdrop.green, blended.g),
            blue: channel(source.blue, backdrop.blue, blended.b),
            alpha: outAlpha
        )
    }

    /// The blend function B(Cb, Cs) for one paint over its backdrop.
    static func blend(backdrop: PaintColor, source: PaintColor, mode: PaintBlendMode) -> PaintColor {
        let result = blend(RGBA(backdrop).rgb, RGBA(source).rgb, mode: mode)
        return PaintColor(redComponent: result.r, greenComponent: result.g, blueComponent: result.b)
    }

    fileprivate static func blend(_ cb: RGB, _ cs: RGB, mode: PaintBlendMode) -> RGB {
        func separable(_ f: (Double, Double) -> Double) -> RGB {
            RGB(r: f(cb.r, cs.r), g: f(cb.g, cs.g), b: f(cb.b, cs.b))
        }
        switch mode {
        case .normal: return cs
        case .multiply: return separable { $0 * $1 }
        case .screen: return separable(screen)
        case .overlay: return separable { b, s in hardLight(s, b) }
        case .darken: return separable(min)
        case .lighten: return separable(max)
        case .colorDodge:
            return separable { b, s in b == 0 ? 0 : (s >= 1 ? 1 : min(1, b / (1 - s))) }
        case .colorBurn:
            return separable { b, s in b >= 1 ? 1 : (s <= 0 ? 0 : 1 - min(1, (1 - b) / s)) }
        case .hardLight: return separable { b, s in hardLight(b, s) }
        case .softLight:
            return separable { b, s in
                if s <= 0.5 { return b - (1 - 2 * s) * b * (1 - b) }
                let d = b <= 0.25 ? ((16 * b - 12) * b + 4) * b : b.squareRoot()
                return b + (2 * s - 1) * (d - b)
            }
        case .difference: return separable { abs($0 - $1) }
        case .exclusion: return separable { $0 + $1 - 2 * $0 * $1 }
        case .hue: return setLum(setSat(cs, sat(cb)), lum(cb))
        case .saturation: return setLum(setSat(cb, sat(cs)), lum(cb))
        case .color: return setLum(cs, lum(cb))
        case .luminosity: return setLum(cb, lum(cs))
        }
    }

    private static func screen(_ b: Double, _ s: Double) -> Double { b + s - b * s }

    private static func hardLight(_ b: Double, _ s: Double) -> Double {
        s <= 0.5 ? b * 2 * s : screen(b, 2 * s - 1)
    }

    private static func lum(_ c: RGB) -> Double { 0.3 * c.r + 0.59 * c.g + 0.11 * c.b }

    private static func clipColor(_ c: RGB) -> RGB {
        let l = lum(c)
        let n = min(c.r, c.g, c.b)
        let x = max(c.r, c.g, c.b)
        var result = c
        if n < 0 {
            let scale = l - n
            result = RGB(r: l + (c.r - l) * l / scale, g: l + (c.g - l) * l / scale, b: l + (c.b - l) * l / scale)
        }
        if x > 1 {
            let scale = x - l
            result = RGB(
                r: l + (result.r - l) * (1 - l) / scale,
                g: l + (result.g - l) * (1 - l) / scale,
                b: l + (result.b - l) * (1 - l) / scale
            )
        }
        return result
    }

    private static func setLum(_ c: RGB, _ l: Double) -> RGB {
        let d = l - lum(c)
        return clipColor(RGB(r: c.r + d, g: c.g + d, b: c.b + d))
    }

    private static func sat(_ c: RGB) -> Double { max(c.r, c.g, c.b) - min(c.r, c.g, c.b) }

    private static func setSat(_ c: RGB, _ s: Double) -> RGB {
        var channels = [c.r, c.g, c.b]
        let order = channels.indices.sorted { channels[$0] < channels[$1] }
        let (minIndex, midIndex, maxIndex) = (order[0], order[1], order[2])
        if channels[maxIndex] > channels[minIndex] {
            channels[midIndex] = (channels[midIndex] - channels[minIndex]) * s / (channels[maxIndex] - channels[minIndex])
            channels[maxIndex] = s
        } else {
            channels[midIndex] = 0
            channels[maxIndex] = 0
        }
        channels[minIndex] = 0
        return RGB(r: channels[0], g: channels[1], b: channels[2])
    }
}
