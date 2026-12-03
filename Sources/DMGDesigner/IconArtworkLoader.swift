import AppKit
import Foundation
import QuickLookThumbnailing

/// Loads icon artwork without retaining an application bundle or disk image as a project asset.
enum IconArtworkLoader {
    struct PreparedIcon: Sendable {
        let fileURL: URL
        let imageData: Data
        let createdDirectory: URL?
    }

    enum LoaderError: LocalizedError {
        case unsupportedArtwork
        case invalidApplication
        case missingApplicationIcon
        case invalidDiskImageIcon

        var errorDescription: String? {
            switch self {
            case .unsupportedArtwork:
                "The selected file is not a supported SVG, PDF, PNG, TIFF, JPEG, or ICNS image."
            case .invalidApplication:
                "The selected application does not have a readable Info.plist."
            case .missingApplicationIcon:
                "The selected application does not contain the ICNS file named by CFBundleIconFile."
            case .invalidDiskImageIcon:
                "The selected disk image does not have a readable Finder icon."
            }
        }
    }

    static let artworkExtensions: Set<String> = ["svg", "pdf", "png", "tiff", "tif", "jpg", "jpeg", "icns"]
    static let importExtensions = artworkExtensions.union(["app", "dmg"])
    static let acceptedInputsDescription = "SVG, PDF, PNG, TIFF, JPEG, ICNS, application bundles (.app), and disk images (.dmg)"

    static func applicationIcon(at appURL: URL) -> NSImage? {
        if let bundle = Bundle(url: appURL),
           let iconName = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String {
            let iconFile = (iconName as NSString).pathExtension.isEmpty ? "\(iconName).icns" : iconName
            if let resources = bundle.resourceURL {
                let iconURL = resources.appendingPathComponent(iconFile)
                if let image = NSImage(contentsOf: iconURL) {
                    return image
                }
            }
        }

        let workspaceIcon = NSWorkspace.shared.icon(forFile: appURL.path)
        return workspaceIcon.isValid ? workspaceIcon : nil
    }

    /// Prepares an inspector icon import. Artwork remains referenced in place; app and DMG inputs
    /// are reduced to icon bytes in Application Support so the source container is never retained.
    static func prepareIconImport(at url: URL, requestID: UUID) async throws -> PreparedIcon {
        let source = url.standardizedFileURL
        return try await Task.detached(priority: .userInitiated) {
            let pathExtension = source.pathExtension.lowercased()
            switch pathExtension {
            case "app":
                return try prepareApplicationIcon(at: source, requestID: requestID)
            case "dmg":
                return try prepareDiskImageIcon(at: source, requestID: requestID)
            default:
                guard artworkExtensions.contains(pathExtension) else { throw LoaderError.unsupportedArtwork }
                let data = try Data(contentsOf: source, options: [.mappedIfSafe])
                guard let image = NSImage(data: data), image.isValid else { throw LoaderError.unsupportedArtwork }
                return PreparedIcon(fileURL: source, imageData: data, createdDirectory: nil)
            }
        }.value
    }

    @MainActor
    static func image(from preparedIcon: PreparedIcon) throws -> NSImage {
        guard let image = NSImage(data: preparedIcon.imageData), image.isValid else {
            throw LoaderError.unsupportedArtwork
        }
        return image
    }

    @MainActor
    static func assetIcon(at url: URL) async throws -> NSImage {
        let source = url.standardizedFileURL
        if artworkExtensions.contains(source.pathExtension.lowercased()) {
            let data = try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: source, options: [.mappedIfSafe])
            }.value
            if let image = NSImage(data: data), image.isValid {
                return image
            }
        }

        let request = QLThumbnailGenerator.Request(
            fileAt: source,
            size: CGSize(width: 1024, height: 1024),
            scale: 2,
            representationTypes: .thumbnail
        )
        let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        let image = representation.nsImage
        guard image.isValid else { throw LoaderError.unsupportedArtwork }
        return image
    }

    static func removeCreatedAsset(for preparedIcon: PreparedIcon) {
        guard let directory = preparedIcon.createdDirectory else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    static func importedIconsRoot(fileManager: FileManager = .default) -> URL {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return support.appendingPathComponent("DMG Studio/Imported Icons", isDirectory: true)
    }

    private static func prepareApplicationIcon(at appURL: URL, requestID: UUID) throws -> PreparedIcon {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: appURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw LoaderError.invalidApplication
        }

        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        let infoURL = contentsURL.appendingPathComponent("Info.plist", isDirectory: false)
        let infoData: Data
        let propertyList: Any
        do {
            infoData = try Data(contentsOf: infoURL, options: [.mappedIfSafe])
            propertyList = try PropertyListSerialization.propertyList(from: infoData, options: [], format: nil)
        } catch {
            throw LoaderError.invalidApplication
        }
        guard let info = propertyList as? [String: Any],
              let configuredName = info["CFBundleIconFile"] as? String,
              !configuredName.isEmpty else {
            throw LoaderError.missingApplicationIcon
        }

        let iconName = (configuredName as NSString).pathExtension.isEmpty
            ? "\(configuredName).icns"
            : configuredName
        guard (iconName as NSString).pathExtension.lowercased() == "icns" else {
            throw LoaderError.missingApplicationIcon
        }
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath()
        let iconURL = resourcesURL.appendingPathComponent(iconName, isDirectory: false)
            .standardizedFileURL.resolvingSymlinksInPath()
        let resourcesPrefix = resourcesURL.path.hasSuffix("/") ? resourcesURL.path : resourcesURL.path + "/"
        guard iconURL.path.hasPrefix(resourcesPrefix), isRegularFile(iconURL) else {
            throw LoaderError.missingApplicationIcon
        }

        let iconData = try Data(contentsOf: iconURL, options: [.mappedIfSafe])
        guard let image = NSImage(data: iconData), image.isValid else {
            throw LoaderError.missingApplicationIcon
        }
        return try materialize(
            data: iconData,
            filename: "ApplicationIcon.icns",
            requestID: requestID,
            validationError: LoaderError.missingApplicationIcon
        )
    }

    private static func prepareDiskImageIcon(at dmgURL: URL, requestID: UUID) throws -> PreparedIcon {
        guard isRegularFile(dmgURL) else { throw LoaderError.invalidDiskImageIcon }

        // NSWorkspace asks Launch Services/Finder for the file's existing custom or type icon. It
        // does not attach or inspect the disk image's volume contents.
        let icon = NSWorkspace.shared.icon(forFile: dmgURL.path)
        guard icon.isValid, let tiff = icon.tiffRepresentation, !tiff.isEmpty else {
            throw LoaderError.invalidDiskImageIcon
        }
        return try materialize(
            data: tiff,
            filename: "DiskImageIcon.tiff",
            requestID: requestID,
            validationError: LoaderError.invalidDiskImageIcon
        )
    }

    private static func materialize(
        data: Data,
        filename: String,
        requestID: UUID,
        validationError: LoaderError
    ) throws -> PreparedIcon {
        let manager = FileManager.default
        let directory = importedIconsRoot(fileManager: manager)
            .appendingPathComponent(requestID.uuidString, isDirectory: true)
        let destination = directory.appendingPathComponent(filename, isDirectory: false)
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: destination, options: [.atomic])
            guard isRegularFile(destination) else { throw validationError }
            return PreparedIcon(fileURL: destination, imageData: data, createdDirectory: directory)
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }
}
