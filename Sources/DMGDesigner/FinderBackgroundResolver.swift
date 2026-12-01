import Foundation

/// Shared Finder-background sampling and automatic-contrast resolution for canvas, inspector,
/// screenshots and export-facing previews.
struct FinderBackgroundResolver {
    let document: DesignDocument
    var sampleImage: (PaintAssetReference, CanvasItem) -> String? = { _, _ in nil }

    func effectiveHex(for item: CanvasItem) -> String {
        guard document.finderBackgroundVisible else { return "FFFFFF" }
        let backgroundHex = FinderBackgroundContrast.approximateHex(
            fills: document.finderBackgroundFills,
            style: document.style,
            x: item.x,
            y: item.y,
            width: document.canvasWidth,
            height: document.canvasHeight,
            sampleImage: { asset in sampleImage(asset, item) }
        )
        return AccessibleContrast.blendedHex(
            foregroundHex: backgroundHex,
            over: "FFFFFF",
            alpha: document.finderBackgroundOpacity
        )
    }

    func automaticLabelHex(for item: CanvasItem) -> String {
        let base = effectiveHex(for: item)
        let effective = item.labelBackdrop == .none
            ? base
            : AccessibleContrast.blendedHex(
                foregroundHex: item.labelBackdropHex,
                over: base,
                alpha: 0.88
            )
        return AccessibleContrast.foregroundHex(backgroundHex: effective)
    }
}
