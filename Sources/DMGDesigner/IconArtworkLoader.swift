import AppKit
import QuickLookThumbnailing

@MainActor
enum IconArtworkLoader {
    enum LoaderError: LocalizedError {
        case unsupportedArtwork

        var errorDescription: String? {
            "The selected file is not a supported SVG, PDF, PNG, TIFF, JPEG, or ICNS image."
        }
    }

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

    static func assetIcon(at url: URL) async throws -> NSImage {
        if let image = NSImage(contentsOf: url), image.isValid {
            return image
        }

        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 1024, height: 1024),
            scale: 2,
            representationTypes: .thumbnail
        )
        let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        let image = representation.nsImage
        guard image.isValid else { throw LoaderError.unsupportedArtwork }
        return image
    }
}
