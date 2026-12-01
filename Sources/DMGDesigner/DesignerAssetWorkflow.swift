import AppKit
import Foundation
import UniformTypeIdentifiers

/// File-panel and artwork-loading workflows for editor-managed assets.
@MainActor
final class DesignerAssetWorkflow {
    private static let imageExtensions = ["svg", "pdf", "png", "tiff", "tif", "jpg", "jpeg"]
    private static let iconExtensions = imageExtensions + ["icns"]

    private let document: DesignDocument
    private let mutations: DocumentMutationCoordinator
    private let assets: DesignerAssetStore
    private let itemCommands: CanvasItemCommands

    init(
        document: DesignDocument,
        mutations: DocumentMutationCoordinator,
        assets: DesignerAssetStore,
        itemCommands: CanvasItemCommands
    ) {
        self.document = document
        self.mutations = mutations
        self.assets = assets
        self.itemCommands = itemCommands
    }

    func choosePaintImage() -> PaintAssetReference? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.contentTypes(for: Self.imageExtensions)
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return PaintAssetReference(path: url.path)
    }

    func chooseOutputLocation() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: document.outputLocationPath)
        panel.prompt = "Choose"
        panel.message = "Choose where the finished DMG file will be written."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        mutations.perform("Change Output Location") {
            document.outputLocationPath = url.path
        }
    }

    func chooseVolumeIcon(reportError: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "icns") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose artwork for the mounted volume icon."
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task { @MainActor in
            do {
                let image = try await IconArtworkLoader.assetIcon(at: url)
                mutations.perform("Change Volume Icon") {
                    assets.setVolumeIcon(image)
                    document.customVolumeIconPath = url.path
                    document.volumeIconTreatment = .custom
                }
            } catch {
                reportError("The volume icon artwork could not be loaded: \(error.localizedDescription)")
            }
        }
    }

    func useApplicationVolumeIcon() {
        guard let path = document.sourceAppPath,
              DesignDocument.hasReadableApplicationIcon(at: URL(fileURLWithPath: path)) else { return }
        mutations.perform("Use Application Volume Icon") {
            document.volumeIconTreatment = .application
        }
    }

    func resetVolumeIcon() {
        mutations.perform("Reset Volume Icon") {
            document.volumeIconTreatment = .systemDisk
            document.customVolumeIconPath = nil
            assets.setVolumeIcon(nil)
        }
    }

    func chooseIconAsset(for itemID: UUID, reportError: @escaping (String) -> Void) {
        guard let item = document.items.first(where: { $0.id == itemID }) else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.contentTypes(for: Self.iconExtensions)
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = item.kind == .application
            ? "Choose vector or high-resolution artwork for this application icon."
            : "Choose artwork for this image layer."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        applyIconAsset(url, for: itemID, reportError: reportError)
    }

    func applyIconAsset(
        _ url: URL,
        for itemID: UUID,
        reportError: @escaping (String) -> Void
    ) {
        guard url.isFileURL,
              Self.iconExtensions.contains(url.pathExtension.lowercased()) else { return }
        Task { @MainActor in
            do {
                let image = try await IconArtworkLoader.assetIcon(at: url)
                guard let index = document.items.firstIndex(where: { $0.id == itemID }) else { return }
                mutations.perform("Change Icon") {
                    document.items[index].customIconPath = url.path
                    assets[itemID] = image
                }
            } catch {
                reportError("The icon artwork could not be loaded: \(error.localizedDescription)")
            }
        }
    }

    func restoreApplicationIcon(for itemID: UUID) {
        guard let index = document.items.firstIndex(where: { $0.id == itemID }) else { return }
        mutations.perform("Use Application Icon") {
            document.items[index].customIconPath = nil
            assets.restore(item: document.items[index], document: document)
        }
    }

    func chooseContentItem(_ kind: CanvasItemKind, at position: CGPoint? = nil) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = kind != .folder
        panel.canChooseDirectories = kind == .folder || kind == .symlink
        panel.resolvesAliases = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        mutations.perform("Add Item") {
            var item = CanvasItem(
                kind: kind,
                label: url.lastPathComponent,
                x: position.map { Double($0.x) } ?? 150 + Double((document.items.count % 4) * 120),
                y: position.map { Double($0.y) } ?? 280,
                sourcePath: url.path
            )
            if kind == .symlink {
                item.label = url.deletingPathExtension().lastPathComponent
            }
            itemCommands.insert(item)
            assets[item.id] = NSWorkspace.shared.icon(forFile: url.path)
            document.refreshEstimatedImageSize()
        }
    }

    func chooseArtworkImage(
        at position: CGPoint? = nil,
        reportError: @escaping (String) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.contentTypes(for: Self.imageExtensions)
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task { @MainActor in
            do {
                let image = try await IconArtworkLoader.assetIcon(at: url)
                let item = CanvasItem(
                    kind: .image,
                    label: url.deletingPathExtension().lastPathComponent,
                    x: position.map { Double($0.x) } ?? 330,
                    y: position.map { Double($0.y) } ?? 120,
                    customIconPath: url.path,
                    width: 220,
                    height: 120
                )
                mutations.perform("Add Artwork") {
                    itemCommands.insert(item)
                    assets[item.id] = image
                }
            } catch {
                reportError("The artwork could not be loaded: \(error.localizedDescription)")
            }
        }
    }

    func restoreArtwork() {
        assets.restore(document: document)
        document.refreshEstimatedImageSize()
    }

    private static func contentTypes(for extensions: [String]) -> [UTType] {
        extensions.compactMap { UTType(filenameExtension: $0) }
    }
}
