import AppKit
import Foundation
import UniformTypeIdentifiers

/// File-panel and artwork-loading workflows for editor-managed assets.
@MainActor
final class DesignerAssetWorkflow {
    private static let imageExtensions = ["svg", "pdf", "png", "tiff", "tif", "jpg", "jpeg"]
    private static let iconExtensions = imageExtensions + ["icns", "app", "dmg"]

    private let document: DesignDocument
    private let mutations: DocumentMutationCoordinator
    private let assets: DesignerAssetStore
    private let itemCommands: CanvasItemCommands
    private var latestIconRequests: [UUID: UUID] = [:]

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
        panel.treatsFilePackagesAsDirectories = false
        panel.message = item.kind == .application
            ? "Choose artwork, an application bundle, or a disk image for this application icon."
            : "Choose artwork for this image layer."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        applyIconAsset(url, for: itemID, reportError: reportError)
    }

    func applyIconAsset(
        _ url: URL,
        for itemID: UUID,
        reportError: @escaping (String) -> Void
    ) {
        guard let item = document.items.first(where: { $0.id == itemID }) else { return }
        let startingPath = item.customIconPath
        guard url.isFileURL,
              Self.iconExtensions.contains(url.pathExtension.lowercased()) else {
            reportError("Choose one of these icon sources: \(IconArtworkLoader.acceptedInputsDescription).")
            return
        }

        let requestID = UUID()
        latestIconRequests[itemID] = requestID
        Task { @MainActor [weak self] in
            do {
                let prepared = try await IconArtworkLoader.prepareIconImport(at: url, requestID: requestID)
                guard let self else {
                    IconArtworkLoader.removeCreatedAsset(for: prepared)
                    return
                }
                guard latestIconRequests[itemID] == requestID,
                      let index = document.items.firstIndex(where: { $0.id == itemID }),
                      document.items[index].customIconPath == startingPath else {
                    IconArtworkLoader.removeCreatedAsset(for: prepared)
                    if latestIconRequests[itemID] == requestID {
                        latestIconRequests[itemID] = nil
                    }
                    return
                }
                let image: NSImage
                do {
                    image = try IconArtworkLoader.image(from: prepared)
                } catch {
                    IconArtworkLoader.removeCreatedAsset(for: prepared)
                    throw error
                }
                mutations.perform("Change Icon") {
                    document.items[index].customIconPath = prepared.fileURL.path
                    assets[itemID] = image
                }
                latestIconRequests[itemID] = nil
            } catch {
                guard let self,
                      latestIconRequests[itemID] == requestID,
                      let currentItem = document.items.first(where: { $0.id == itemID }),
                      currentItem.customIconPath == startingPath else { return }
                latestIconRequests[itemID] = nil
                reportError("The icon could not be imported: \(error.localizedDescription) Accepted inputs: \(IconArtworkLoader.acceptedInputsDescription).")
            }
        }
    }

    func restoreApplicationIcon(for itemID: UUID) {
        latestIconRequests[itemID] = nil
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
