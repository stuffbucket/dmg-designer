import Foundation

public enum ProjectArchiveError: LocalizedError, Equatable {
    case notAProjectPackage
    case unsupportedFormat(Int)
    case invalidManifest(String)
    case missingAsset(String)
    case unsafeRelativePath(String)

    public var errorDescription: String? {
        switch self {
        case .notAProjectPackage: "The selected item is not a DMG Studio project package."
        case .unsupportedFormat(let version): "Project format version \(version) is not supported."
        case .invalidManifest(let reason): "The project manifest is invalid: \(reason)"
        case .missingAsset(let path): "The project is missing the embedded asset “\(path)”."
        case .unsafeRelativePath(let path): "The manifest contains an unsafe asset path: \(path)"
        }
    }
}

public struct AssetCopy: Sendable {
    public var sourceURL: URL
    public var relativePath: String
    public init(sourceURL: URL, relativePath: String) {
        self.sourceURL = sourceURL
        self.relativePath = relativePath
    }
}

public enum ProjectArchive {
    public static let packageExtension = "dmgstudio"
    public static let manifestFilename = "manifest.json"

    public static func load(from packageURL: URL) throws -> ProjectManifest {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: packageURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ProjectArchiveError.notAProjectPackage
        }
        let manifestURL = packageURL.appendingPathComponent(manifestFilename, isDirectory: false)
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw ProjectArchiveError.notAProjectPackage
        }
        let manifest = try JSONDecoder().decode(ProjectManifest.self, from: Data(contentsOf: manifestURL))
        try validate(manifest, packageURL: packageURL)
        return manifest
    }

    public static func write(_ manifest: ProjectManifest, assets: [AssetCopy], to packageURL: URL) throws {
        try validateStructure(manifest)
        let manager = FileManager.default
        let parent = packageURL.deletingLastPathComponent()
        let temporary = parent.appendingPathComponent(".\(packageURL.lastPathComponent).\(UUID().uuidString).tmp", isDirectory: true)
        defer { try? manager.removeItem(at: temporary) }
        try manager.createDirectory(at: temporary, withIntermediateDirectories: true)

        for asset in assets {
            try validateRelativePath(asset.relativePath)
            let destination = temporary.appendingPathComponent(asset.relativePath)
            try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if manager.fileExists(atPath: destination.path) { try manager.removeItem(at: destination) }
            try manager.copyItem(at: asset.sourceURL, to: destination)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(manifest).write(to: temporary.appendingPathComponent(manifestFilename), options: .atomic)
        try validate(manifest, packageURL: temporary)

        if manager.fileExists(atPath: packageURL.path) {
            _ = try manager.replaceItemAt(packageURL, withItemAt: temporary)
        } else {
            try manager.moveItem(at: temporary, to: packageURL)
        }
    }

    public static func validate(_ manifest: ProjectManifest, packageURL: URL) throws {
        try validateStructure(manifest)
        for asset in manifest.assets {
            try validateRelativePath(asset.path)
            guard FileManager.default.fileExists(atPath: packageURL.appendingPathComponent(asset.path).path) else {
                throw ProjectArchiveError.missingAsset(asset.path)
            }
        }
        for path in referencedAssetPaths(in: manifest) {
            try validateRelativePath(path)
            guard manifest.assets.contains(where: { $0.path == path }) else {
                throw ProjectArchiveError.invalidManifest("Referenced asset \(path) is not declared in assets.")
            }
        }
    }

    public static func assetURL(for relativePath: String, in packageURL: URL) throws -> URL {
        try validateRelativePath(relativePath)
        return packageURL.appendingPathComponent(relativePath)
    }

    private static func validateStructure(_ manifest: ProjectManifest) throws {
        guard manifest.formatVersion == ProjectManifest.currentFormatVersion else {
            throw ProjectArchiveError.unsupportedFormat(manifest.formatVersion)
        }
        guard !manifest.project.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProjectArchiveError.invalidManifest("project.name is empty.")
        }
        guard !manifest.diskImage.volumeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProjectArchiveError.invalidManifest("diskImage.volumeName is empty.")
        }
        guard !manifest.diskImage.outputFilename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProjectArchiveError.invalidManifest("diskImage.outputFilename is empty.")
        }
        guard manifest.finder.window.width.isFinite, manifest.finder.window.width > 0,
              manifest.finder.window.height.isFinite, manifest.finder.window.height > 0,
              manifest.finder.window.width * manifest.finder.window.height <= 4_194_304 else {
            throw ProjectArchiveError.invalidManifest("Finder window dimensions must be positive and no larger than 4,194,304 square pixels.")
        }
        guard manifest.finder.iconSize.isFinite, manifest.finder.iconSize > 0 else {
            throw ProjectArchiveError.invalidManifest("finder.iconSize must be a positive finite number.")
        }
        if let textSize = manifest.finder.textSize {
            guard textSize.isFinite, textSize > 0 else {
                throw ProjectArchiveError.invalidManifest("finder.textSize must be a positive finite number.")
            }
        }
        guard manifest.finder.items.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            throw ProjectArchiveError.invalidManifest("Finder item positions must be finite numbers.")
        }
        switch manifest.diskImage.format {
        case .compressedReadOnly:
            guard manifest.diskImage.compression != nil else {
                throw ProjectArchiveError.invalidManifest("Compressed images require diskImage.compression.")
            }
        case .readOnly, .readWrite:
            guard manifest.diskImage.compression == nil else {
                throw ProjectArchiveError.invalidManifest("Compression is only valid for compressed read-only images.")
            }
        }
        let duplicatePaths = Dictionary(grouping: manifest.assets, by: \.path).filter { $0.value.count > 1 }
        guard duplicatePaths.isEmpty else {
            throw ProjectArchiveError.invalidManifest("Asset paths must be unique.")
        }
    }

    private static func referencedAssetPaths(in manifest: ProjectManifest) -> [String] {
        var paths: [String] = []
        if case .asset(let path) = manifest.finder.background { paths.append(path) }
        if case .asset(let path) = manifest.diskImage.volumeIcon { paths.append(path) }
        for item in manifest.finder.items {
            if case .asset(let path) = item.source { paths.append(path) }
            if case .asset(let path) = item.icon { paths.append(path) }
        }
        return paths
    }

    private static func validateRelativePath(_ path: String) throws {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.hasPrefix("~"),
              !path.hasSuffix("/"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw ProjectArchiveError.unsafeRelativePath(path)
        }
    }
}
