import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum DesignerScreenshotTarget {
    case finderWindow
    case overallScene
}

@MainActor
struct DesignerScreenshots {
    private enum CaptureError: LocalizedError {
        case renderingFailed

        var errorDescription: String? {
            "The screenshot could not be rendered."
        }
    }

    let document: DesignDocument
    let assets: DesignerAssetStore

    func capture(
        _ target: DesignerScreenshotTarget,
        layerTree: LayerTree,
        reportStatus: (String) -> Void
    ) {
        switch target {
        case .finderWindow where document.finderBackgroundFills.containsVisibleWebPage:
            reportStatus("Web Finder backgrounds cannot currently be captured. Choose a template, color, gradient, or image background first.")
            return
        case .overallScene where document.finderBackgroundFills.containsVisibleWebPage
            || document.workspaceArtboardFills.containsVisibleWebPage:
            reportStatus("Web backgrounds cannot currently be captured in scene screenshots. Choose a color, gradient, or image first.")
            return
        default:
            break
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = Self.filename(for: target, projectName: document.projectName)
        panel.message = target == .finderWindow
            ? "Save the composed Finder window as a Retina PNG."
            : "Save the workspace artboard and Finder window as a 1920 × 1080 PNG."

        guard panel.runModal() == .OK, let destination = panel.url else { return }

        do {
            let data: Data
            switch target {
            case .finderWindow:
                data = try pngData(
                    for: FinderWindowSnapshot(document: document, assets: assets, layerTree: layerTree),
                    scale: 2
                )
            case .overallScene:
                data = try pngData(
                    for: OverallSceneSnapshot(document: document, assets: assets, layerTree: layerTree),
                    scale: 1
                )
            }
            try data.write(to: destination, options: .atomic)
            reportStatus("Saved screenshot to \(destination.lastPathComponent).")
        } catch {
            reportStatus("Screenshot failed: \(error.localizedDescription)")
        }
    }

    static func filename(for target: DesignerScreenshotTarget, projectName: String) -> String {
        let rawName = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = (rawName.isEmpty ? "DMG Studio" : rawName)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        switch target {
        case .finderWindow: return "\(baseName)-finder-window.png"
        case .overallScene: return "\(baseName)-scene-1920x1080.png"
        }
    }

    private func pngData<Content: View>(for content: Content, scale: CGFloat) throws -> Data {
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        guard let image = renderer.cgImage else {
            throw CaptureError.renderingFailed
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = NSSize(width: image.width, height: image.height)
        guard let data = bitmap.representation(using: .png, properties: [.compressionFactor: 1]) else {
            throw CaptureError.renderingFailed
        }
        return data
    }
}

struct WorkspaceGridOverlay: View {
    let appearance: PreviewAppearance

    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 20
            var path = Path()
            stride(from: 0, through: size.width, by: spacing).forEach { x in
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            stride(from: 0, through: size.height, by: spacing).forEach { y in
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(color), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }

    private var color: Color {
        switch appearance {
        case .light: .black.opacity(0.055)
        case .dark: .white.opacity(0.09)
        case .system:
            NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? .white.opacity(0.09)
                : .black.opacity(0.055)
        }
    }
}

private struct FinderWindowSnapshot: View {
    let document: DesignDocument
    let assets: DesignerAssetStore
    let layerTree: LayerTree

    var body: some View {
        FinderWindowPreview(
            style: document.style,
            accentHex: document.accentHex,
            volumeName: document.volumeName,
            canvasWidth: document.canvasWidth,
            canvasHeight: document.canvasHeight,
            items: document.items,
            layerTree: layerTree,
            iconSize: document.iconSize,
            textSize: document.textSize,
            showInstruction: document.showInstruction,
            finderBackgroundVisible: document.finderBackgroundVisible,
            finderBackgroundOpacity: document.finderBackgroundOpacity,
            finderBackgroundFills: document.finderBackgroundFills,
            selectedItemIDs: [],
            resizeHandleItemID: nil,
            finderPreviewAppearance: document.finderPreviewAppearance,
            iconProvider: { item in assets[item.id] },
            labelBackgroundProvider: { item in backgroundResolver.effectiveHex(for: item) },
            itemGesture: nil,
            resizeGesture: nil,
            onVolumeNameChange: nil,
            onCancelEditing: nil,
            onSelect: nil
        )
    }

    private var backgroundResolver: FinderBackgroundResolver {
        FinderBackgroundResolver(
            document: document,
            sampleImage: { asset, item in
                assets.sampledHex(asset: asset, at: item, document: document)
            }
        )
    }
}

private struct OverallSceneSnapshot: View {
    let document: DesignDocument
    let assets: DesignerAssetStore
    let layerTree: LayerTree

    var body: some View {
        let outputSize = CGSize(width: 1920, height: 1080)
        let horizontalMargin: CGFloat = 160
        let verticalMargin: CGFloat = 160
        let maximumScale = min(
            (outputSize.width - horizontalMargin) / document.canvasWidth,
            (outputSize.height - verticalMargin) / (document.canvasHeight + 34)
        )
        // Prefer an integer 2× transform for the standard window so strokes, text and vector icons
        // land on output pixels instead of being interpolated at an arbitrary fractional scale.
        let windowScale = min(2, maximumScale)

        ZStack {
            WorkspaceArtboardView(
                fills: document.workspaceArtboardFills,
                appearance: document.workspaceArtboardAppearance
            )
            if document.workspaceGridVisible {
                WorkspaceGridOverlay(appearance: document.workspaceArtboardAppearance)
            }
            FinderWindowSnapshot(document: document, assets: assets, layerTree: layerTree)
                .scaleEffect(windowScale)
        }
        .frame(width: outputSize.width, height: outputSize.height)
        .clipped()
    }
}
