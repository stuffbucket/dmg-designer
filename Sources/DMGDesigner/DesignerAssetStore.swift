import AppKit
import Foundation

/// Single owner for editor image/icon state shared by Layers, Canvas, Inspector and screenshots.
@MainActor
@Observable
final class DesignerAssetStore {
    struct ItemIdentity: Equatable {
        let id: UUID
        let kind: CanvasItemKind
        let sourcePath: String?
        let customIconPath: String?
    }

    private(set) var resolvedIcons: [UUID: NSImage] = [:]
    private(set) var volumeIconImage: NSImage?

    private static let paintImageCache = NSCache<NSString, NSImage>()

    subscript(itemID: UUID) -> NSImage? {
        get { resolvedIcons[itemID] }
        set { resolvedIcons[itemID] = newValue }
    }

    func remove(itemID: UUID) {
        resolvedIcons[itemID] = nil
    }

    func copyIcon(from sourceID: UUID, to destinationID: UUID) {
        resolvedIcons[destinationID] = resolvedIcons[sourceID]
    }

    func setVolumeIcon(_ image: NSImage?) {
        volumeIconImage = image
    }

    func itemIdentities(in document: DesignDocument) -> [ItemIdentity] {
        document.items.map { item in
            ItemIdentity(
                id: item.id,
                kind: item.kind,
                sourcePath: item.sourcePath ?? (item.kind == .application ? document.sourceAppPath : nil),
                customIconPath: item.customIconPath
            )
        }
    }

    func reconcile(document: DesignDocument, previous: [ItemIdentity]) {
        let current = itemIdentities(in: document)
        let currentIDs = Set(current.map(\.id))
        for id in Array(resolvedIcons.keys) where !currentIDs.contains(id) {
            resolvedIcons[id] = nil
        }

        let previousByID = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        for identity in current where previousByID[identity.id] != identity {
            guard let item = document.items.first(where: { $0.id == identity.id }) else { continue }
            restore(item: item, document: document)
        }
    }

    func restore(document: DesignDocument) {
        let currentIDs = Set(document.items.map(\.id))
        for id in Array(resolvedIcons.keys) where !currentIDs.contains(id) {
            resolvedIcons[id] = nil
        }
        for item in document.items {
            restore(item: item, document: document)
        }
        restoreVolumeIcon(path: document.customVolumeIconPath, document: document)
    }

    func restore(item: CanvasItem, document: DesignDocument) {
        if let path = item.customIconPath {
            let itemID = item.id
            resolvedIcons[itemID] = nil
            Task { @MainActor [weak self] in
                let image = try? await IconArtworkLoader.assetIcon(at: URL(fileURLWithPath: path))
                guard document.items.contains(where: { $0.id == itemID && $0.customIconPath == path }) else { return }
                self?.resolvedIcons[itemID] = image
            }
        } else if item.kind == .application, let path = item.sourcePath ?? document.sourceAppPath {
            resolvedIcons[item.id] = IconArtworkLoader.applicationIcon(at: URL(fileURLWithPath: path))
        } else if let path = item.sourcePath {
            resolvedIcons[item.id] = NSWorkspace.shared.icon(forFile: path)
        } else {
            resolvedIcons[item.id] = nil
        }
    }

    func loadArtwork(itemID: UUID, path: String, document: DesignDocument) async throws {
        let image = try await IconArtworkLoader.assetIcon(at: URL(fileURLWithPath: path))
        guard document.items.contains(where: { $0.id == itemID && ($0.customIconPath == path || $0.sourcePath == path) }) else { return }
        resolvedIcons[itemID] = image
    }

    func restoreVolumeIcon(path: String?, document: DesignDocument) {
        guard let path else {
            volumeIconImage = nil
            return
        }
        Task { @MainActor [weak self] in
            let image = try? await IconArtworkLoader.assetIcon(at: URL(fileURLWithPath: path))
            guard document.customVolumeIconPath == path else { return }
            self?.volumeIconImage = image
        }
    }

    func sampledHex(asset: PaintAssetReference, at item: CanvasItem, document: DesignDocument) -> String? {
        let key = asset.path as NSString
        let image: NSImage
        if let cached = Self.paintImageCache.object(forKey: key) {
            image = cached
        } else {
            guard let loaded = NSImage(contentsOfFile: asset.path) else { return nil }
            Self.paintImageCache.setObject(loaded, forKey: key)
            image = loaded
        }
        return image.sampledHex(
            normalizedX: item.x / max(document.canvasWidth, 1),
            normalizedY: item.y / max(document.canvasHeight, 1)
        )
    }
}
