import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO

// Non-destructive image-paint processing: orientation, quarter turns, crop, resampling, and the seven
// photo adjustments, rendered through one shared sRGB Core Image context and cached by asset identity,
// geometry, adjustment values, and target pixel size.
//
// The processor is thread-safe. Interactive previews call the async API (optionally at reduced
// resolution); screenshots and export call the synchronous API so `ImageRenderer` captures the
// final-resolution result.

/// An integer pixel size used in cache keys.
struct PaintPixelSize: Hashable, Sendable {
    var width: Int
    var height: Int

    init(width: Int, height: Int) {
        self.width = max(1, width)
        self.height = max(1, height)
    }

    init(_ size: CGSize) {
        self.init(width: Int(size.width.rounded(.up)), height: Int(size.height.rounded(.up)))
    }

    var cgSize: CGSize { CGSize(width: width, height: height) }

    func rotated(quarterTurns: Int) -> PaintPixelSize {
        ImageAssetPaint.normalizedTurns(quarterTurns) % 2 == 1 ? PaintPixelSize(width: height, height: width) : self
    }
}

/// Identifies one version of a file, so edits on disk invalidate cached results.
struct PaintImageSourceIdentity: Hashable, Sendable {
    let path: String
    let modificationTime: TimeInterval
    let fileSize: Int

    /// Reads the file's current identity, or nil when it is missing or unreadable.
    static func current(path: String) -> PaintImageSourceIdentity? {
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
              values.isRegularFile == true else { return nil }
        return PaintImageSourceIdentity(
            path: url.standardizedFileURL.path,
            modificationTime: values.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0,
            fileSize: values.fileSize ?? 0
        )
    }
}

struct PaintImageSourceInfo: Hashable, Sendable {
    let identity: PaintImageSourceIdentity
    /// Upright size after EXIF orientation and before the paint's quarter turns.
    let pixelSize: PaintPixelSize
}

/// One processing job. Every field participates in the cache key.
struct PaintImageRequest: Hashable, Sendable {
    var source: PaintImageSourceIdentity
    var quarterTurns: Int
    /// Visible region of the rotated image, normalized with a top-leading origin.
    var region: PaintRect
    var adjustments: ImageAdjustments
    var targetPixelSize: PaintPixelSize

    init(
        source: PaintImageSourceIdentity,
        quarterTurns: Int = 0,
        region: PaintRect = .unit,
        adjustments: ImageAdjustments = .identity,
        targetPixelSize: PaintPixelSize
    ) {
        self.source = source
        self.quarterTurns = ImageAssetPaint.normalizedTurns(quarterTurns)
        self.region = region.clampedToUnit
        self.adjustments = adjustments.clamped
        self.targetPixelSize = targetPixelSize
    }
}

/// A processed, immutable sRGB bitmap.
final class ProcessedPaintImage: @unchecked Sendable {
    // CGImage is immutable; the wrapper only exists to cross concurrency domains and live in NSCache.
    let cgImage: CGImage
    let request: PaintImageRequest

    init(cgImage: CGImage, request: PaintImageRequest) {
        self.cgImage = cgImage
        self.request = request
    }

    var pixelSize: PaintPixelSize { PaintPixelSize(width: cgImage.width, height: cgImage.height) }
}

/// A small RGBA8 bitmap of a whole rotated, adjusted image, used for automatic-contrast sampling.
struct PaintImageSampleGrid: Sendable {
    let width: Int
    let height: Int
    /// Premultiplied RGBA8, top row first.
    let pixels: [UInt8]

    /// The straight-alpha color nearest a normalized point in rotated image space.
    func color(at point: PaintPoint) -> PaintColor? {
        guard width > 0, height > 0, point.x.isFinite, point.y.isFinite else { return nil }
        let x = min(width - 1, max(0, Int(point.x * Double(width))))
        let y = min(height - 1, max(0, Int(point.y * Double(height))))
        let offset = (y * width + x) * 4
        let alpha = Double(pixels[offset + 3]) / 255
        guard alpha > 0 else { return .clear }
        return PaintColor(
            redComponent: Double(pixels[offset]) / 255 / alpha,
            greenComponent: Double(pixels[offset + 1]) / 255 / alpha,
            blueComponent: Double(pixels[offset + 2]) / 255 / alpha,
            alpha: alpha
        )
    }
}

final class PaintImageProcessor: @unchecked Sendable {
    // Thread safety: `ciContext` is thread-safe; NSCache is thread-safe; every other mutable member is
    // guarded by `lock`.

    static let shared = PaintImageProcessor()

    static let sampleGridLongEdge = 64
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// The one Core Image context for paint processing: linear working space, sRGB output.
    let ciContext: CIContext

    private let cache = NSCache<RequestKey, ProcessedPaintImage>()
    private let lock = NSLock()
    private var sourceInfoByPath: [String: PaintImageSourceInfo] = [:]
    private var sampleGrids: [SampleGridKey: PaintImageSampleGrid] = [:]
    private var inFlight: [PaintImageRequest: Task<ProcessedPaintImage?, Never>] = [:]

    init(cacheCostLimit: Int = 256 * 1_024 * 1_024) {
        ciContext = CIContext(options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
            .outputColorSpace: Self.sRGB,
            .cacheIntermediates: false,
            .name: "DMGStudio.PaintImageProcessor",
        ])
        cache.totalCostLimit = cacheCostLimit
        cache.name = "DMGStudio.PaintImageCache"
    }

    // MARK: Source information

    /// The current identity and upright pixel size of an image file, read from its header only.
    func sourceInfo(forPath path: String) -> PaintImageSourceInfo? {
        guard let identity = PaintImageSourceIdentity.current(path: path) else {
            lock.withLock { _ = sourceInfoByPath.removeValue(forKey: path) }
            return nil
        }
        if let cached = lock.withLock({ sourceInfoByPath[path] }), cached.identity == identity {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        // EXIF orientations 5–8 swap the axes.
        let upright = (5...8).contains(orientation)
            ? PaintPixelSize(width: height, height: width)
            : PaintPixelSize(width: width, height: height)
        let info = PaintImageSourceInfo(identity: identity, pixelSize: upright)
        lock.withLock { sourceInfoByPath[path] = info }
        return info
    }

    // MARK: Processed images

    func cachedImage(for request: PaintImageRequest) -> ProcessedPaintImage? {
        cache.object(forKey: RequestKey(request))
    }

    /// Returns the processed image, rendering synchronously on a cache miss. Use for export.
    func image(for request: PaintImageRequest) -> ProcessedPaintImage? {
        if let cached = cachedImage(for: request) { return cached }
        guard let result = render(request) else { return nil }
        store(result)
        return result
    }

    /// Returns the processed image, rendering off the calling actor (named distinctly so async callers
    /// can still choose the synchronous `image(for:)`). Concurrent requests for the same
    /// key share one render.
    func loadImage(for request: PaintImageRequest) async -> ProcessedPaintImage? {
        if let cached = cachedImage(for: request) { return cached }
        let task: Task<ProcessedPaintImage?, Never> = lock.withLock {
            if let existing = inFlight[request] { return existing }
            let task = Task.detached(priority: .userInitiated) { [self] () -> ProcessedPaintImage? in
                let result = render(request)
                if let result { store(result) }
                lock.withLock { _ = inFlight.removeValue(forKey: request) }
                return result
            }
            inFlight[request] = task
            return task
        }
        return await task.value
    }

    func removeAllCachedImages() {
        cache.removeAllObjects()
        lock.withLock {
            sourceInfoByPath.removeAll()
            sampleGrids.removeAll()
        }
    }

    private func store(_ image: ProcessedPaintImage) {
        cache.setObject(image, forKey: RequestKey(image.request), cost: image.cgImage.bytesPerRow * image.cgImage.height)
    }

    // MARK: Sampling

    /// A small adjusted bitmap of the whole rotated image for contrast sampling, cached per file
    /// version, rotation, and adjustments.
    func sampleGrid(for paint: ImageAssetPaint) -> PaintImageSampleGrid? {
        guard let info = sourceInfo(forPath: paint.asset.path) else { return nil }
        let key = SampleGridKey(source: info.identity, quarterTurns: paint.quarterTurns, adjustments: paint.adjustments)
        if let cached = lock.withLock({ sampleGrids[key] }) { return cached }

        let rotated = info.pixelSize.rotated(quarterTurns: paint.quarterTurns)
        let scale = min(1, Double(Self.sampleGridLongEdge) / Double(max(rotated.width, rotated.height)))
        let target = PaintPixelSize(
            width: Int((Double(rotated.width) * scale).rounded()),
            height: Int((Double(rotated.height) * scale).rounded())
        )
        let request = PaintImageRequest(
            source: info.identity,
            quarterTurns: paint.quarterTurns,
            adjustments: paint.adjustments,
            targetPixelSize: target
        )
        guard let image = processedCIImage(for: request) else { return nil }
        var pixels = [UInt8](repeating: 0, count: target.width * target.height * 4)
        // `render(_:toBitmap:)` writes the top of `bounds` as row 0, matching the grid's layout.
        ciContext.render(
            image,
            toBitmap: &pixels,
            rowBytes: target.width * 4,
            bounds: CGRect(origin: .zero, size: target.cgSize),
            format: .RGBA8,
            colorSpace: Self.sRGB
        )
        let grid = PaintImageSampleGrid(width: target.width, height: target.height, pixels: pixels)
        lock.withLock { sampleGrids[key] = grid }
        return grid
    }

    // MARK: Pipeline

    private func render(_ request: PaintImageRequest) -> ProcessedPaintImage? {
        guard let image = processedCIImage(for: request),
              let cgImage = ciContext.createCGImage(
                  image,
                  from: CGRect(origin: .zero, size: request.targetPixelSize.cgSize),
                  format: .RGBA8,
                  colorSpace: Self.sRGB
              ) else { return nil }
        return ProcessedPaintImage(cgImage: cgImage, request: request)
    }

    /// Builds the lazy Core Image graph for a request, with a finite extent of exactly the target size.
    private func processedCIImage(for request: PaintImageRequest) -> CIImage? {
        guard let info = sourceInfo(forPath: request.source.path), info.identity == request.source else { return nil }
        let rotatedSize = info.pixelSize.rotated(quarterTurns: request.quarterTurns)
        let region = request.region
        let target = request.targetPixelSize

        // Decode no more pixels than the target needs (with a small margin for resampling quality).
        let regionWidth = max(1, region.width * Double(rotatedSize.width))
        let regionHeight = max(1, region.height * Double(rotatedSize.height))
        let neededScale = min(1, max(Double(target.width) / regionWidth, Double(target.height) / regionHeight) * 1.25)
        let longEdge = max(info.pixelSize.width, info.pixelSize.height)
        let decodeLongEdge = max(1, Int((Double(longEdge) * neededScale).rounded(.up)))
        guard let decoded = Self.decode(path: request.source.path, maxLongEdge: decodeLongEdge) else { return nil }

        var image = CIImage(cgImage: decoded)
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))

        // Quarter turns: clockwise on screen is a negative angle in Core Image's y-up space.
        if request.quarterTurns != 0 {
            image = image.transformed(by: CGAffineTransform(rotationAngle: -CGFloat(request.quarterTurns) * .pi / 2))
            image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        }

        // Crop: normalized top-leading region → bottom-leading Core Image rectangle.
        let width = image.extent.width
        let height = image.extent.height
        let cropRect = CGRect(
            x: region.x * width,
            y: (1 - region.y - region.height) * height,
            width: region.width * width,
            height: region.height * height
        )
        image = image.clampedToExtent()
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))

        // Resample the region to exactly the target size.
        let scaleX = Double(target.width) / cropRect.width
        let scaleY = Double(target.height) / cropRect.height
        if abs(scaleX - 1) > 1e-6 || abs(scaleY - 1) > 1e-6 {
            if scaleX <= 1 && scaleY <= 1 {
                let lanczos = CIFilter.lanczosScaleTransform()
                lanczos.inputImage = image
                lanczos.scale = Float(scaleY)
                lanczos.aspectRatio = Float(scaleX / scaleY)
                image = lanczos.outputImage ?? image.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            } else {
                image = image.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            }
        }

        // Adjust on the clamped (infinite) image so neighborhood filters don't darken the edges.
        image = Self.applying(request.adjustments, to: image)
        return image.cropped(to: CGRect(origin: .zero, size: target.cgSize))
    }

    /// Decodes an upright (EXIF-oriented) image with its long edge at most `maxLongEdge`.
    private static func decode(path: String, maxLongEdge: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, [
            kCGImageSourceShouldCache: false,
        ] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxLongEdge,
        ] as CFDictionary)
    }

    // MARK: Adjustments

    /// Applies adjustments in a fixed order. Identity adjustments return `image` unchanged.
    ///
    /// Mappings for values in −1...1: exposure ±2 EV; contrast 0.25×–1.75×; saturation 0×–2×;
    /// temperature shifts the white point between ~4,060 K and ~10,400 K (positive is warmer); tint ±100
    /// (positive is magenta); shadows lift or crush local shadows; negative highlights recover local
    /// highlights while positive highlights brighten the upper tones.
    static func applying(_ adjustments: ImageAdjustments, to input: CIImage) -> CIImage {
        let values = adjustments.clamped
        guard !values.isIdentity else { return input }
        var image = input

        if values.exposure != 0 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = image
            filter.ev = Float(values.exposure * 2)
            image = filter.outputImage ?? image
        }

        if values.temperature != 0 || values.tint != 0 {
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = image
            filter.neutral = CIVector(x: 6_500 * pow(1.6, values.temperature), y: values.tint * 100)
            filter.targetNeutral = CIVector(x: 6_500, y: 0)
            image = filter.outputImage ?? image
        }

        if values.contrast != 0 || values.saturation != 0 {
            let filter = CIFilter.colorControls()
            filter.inputImage = image
            filter.brightness = 0
            filter.contrast = Float(1 + values.contrast * 0.75)
            filter.saturation = Float(1 + values.saturation)
            image = filter.outputImage ?? image
        }

        if values.shadows != 0 || values.highlights < 0 {
            let filter = CIFilter.highlightShadowAdjust()
            filter.inputImage = image
            filter.highlightAmount = Float(1 + min(0, values.highlights) * 0.7)
            filter.shadowAmount = Float(values.shadows * 0.6)
            image = filter.outputImage ?? image
        }

        if values.highlights > 0 {
            // Core Image's highlight recovery cannot brighten, so lift the upper tones with a curve
            // evaluated in gamma-encoded sRGB for perceptually even steps.
            let amount = values.highlights
            let curve = CIFilter.toneCurve()
            curve.inputImage = image.applyingFilter("CILinearToSRGBToneCurve")
            curve.point0 = CGPoint(x: 0, y: 0)
            curve.point1 = CGPoint(x: 0.25, y: 0.25)
            curve.point2 = CGPoint(x: 0.5, y: 0.5 + 0.04 * amount)
            curve.point3 = CGPoint(x: 0.75, y: 0.75 + 0.12 * amount)
            curve.point4 = CGPoint(x: 1, y: 1)
            image = (curve.outputImage ?? image).applyingFilter("CISRGBToneCurveToLinear")
        }

        return image
    }

    // MARK: Keys

    private final class RequestKey: NSObject {
        let request: PaintImageRequest
        init(_ request: PaintImageRequest) { self.request = request }
        override var hash: Int { request.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? RequestKey)?.request == request }
    }

    private struct SampleGridKey: Hashable {
        let source: PaintImageSourceIdentity
        let quarterTurns: Int
        let adjustments: ImageAdjustments
    }
}
