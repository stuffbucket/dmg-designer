import CryptoKit
import Foundation

public enum FingerprintError: LocalizedError {
    case invalidApplicationBundle(String)
    case unreadableItem(String)

    public var errorDescription: String? {
        switch self {
        case .invalidApplicationBundle(let path):
            "The application source is not a readable .app bundle: \(path)"
        case .unreadableItem(let path):
            "The application bundle contains an unreadable item: \(path)"
        }
    }
}

/// A deterministic content fingerprint for an application bundle. File dates and Finder metadata
/// are intentionally ignored; relative paths, entry kinds, symbolic-link targets, and file bytes
/// participate in the digest.
public enum AppBundleFingerprint {
    public static func compute(at bundleURL: URL, fileManager: FileManager = .default) throws -> String {
        var isDirectory: ObjCBool = false
        guard bundleURL.pathExtension.lowercased() == "app",
              fileManager.fileExists(atPath: bundleURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              fileManager.isReadableFile(atPath: bundleURL.path),
              Bundle(url: bundleURL) != nil else {
            throw FingerprintError.invalidApplicationBundle(bundleURL.path)
        }

        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        var unreadablePath: String?
        guard let enumerator = fileManager.enumerator(
            at: bundleURL,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { url, _ in
                unreadablePath = url.path
                return false
            }
        ) else {
            throw FingerprintError.invalidApplicationBundle(bundleURL.path)
        }

        let rootPath = bundleURL.standardizedFileURL.path
        var entries: [(relativePath: String, url: URL)] = []
        for case let childURL as URL in enumerator {
            let standardized = childURL.standardizedFileURL.path
            guard standardized.hasPrefix(rootPath + "/") else { continue }
            let relative = String(standardized.dropFirst(rootPath.count + 1))
            let components = relative.split(separator: "/").map(String.init)
            if components.contains(where: isTransientMetadata) {
                if (try? childURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            entries.append((relative.precomposedStringWithCanonicalMapping, childURL))
        }
        if let unreadablePath { throw FingerprintError.unreadableItem(unreadablePath) }
        entries.sort { $0.relativePath.utf8.lexicographicallyPrecedes($1.relativePath.utf8) }

        var digest = SHA256()
        update(&digest, marker: "DMGStudioAppBundleFingerprint-v1")
        for entry in entries {
            let values = try entry.url.resourceValues(forKeys: Set(keys))
            if values.isSymbolicLink == true {
                update(&digest, marker: "L")
                update(&digest, marker: entry.relativePath)
                let target = try fileManager.destinationOfSymbolicLink(atPath: entry.url.path)
                update(&digest, data: Data(target.utf8))
            } else if values.isDirectory == true {
                update(&digest, marker: "D")
                update(&digest, marker: entry.relativePath)
            } else if values.isRegularFile == true {
                update(&digest, marker: "F")
                update(&digest, marker: entry.relativePath)
                var size = UInt64(values.fileSize ?? 0).bigEndian
                withUnsafeBytes(of: &size) { digest.update(data: Data($0)) }
                guard let handle = try? FileHandle(forReadingFrom: entry.url) else {
                    throw FingerprintError.unreadableItem(entry.relativePath)
                }
                defer { try? handle.close() }
                while true {
                    let chunk = try handle.read(upToCount: 1_048_576) ?? Data()
                    if chunk.isEmpty { break }
                    digest.update(data: chunk)
                }
            } else {
                throw FingerprintError.unreadableItem(entry.relativePath)
            }
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func isTransientMetadata(_ component: String) -> Bool {
        component == ".DS_Store"
            || component.hasPrefix("._")
            || component == ".Spotlight-V100"
            || component == ".Trashes"
            || component == ".fseventsd"
    }

    private static func update(_ digest: inout SHA256, marker: String) {
        update(&digest, data: Data(marker.utf8))
    }

    private static func update(_ digest: inout SHA256, data: Data) {
        var length = UInt64(data.count).bigEndian
        withUnsafeBytes(of: &length) { digest.update(data: Data($0)) }
        digest.update(data: data)
    }
}

public enum CanonicalFingerprint {
    public static func sha256<T: Encodable>(of value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public struct ExportRecord: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var applicationFingerprint: String
    public var buildInputFingerprint: String
    public var outputPath: String
    public var exportedAt: Date

    public init(
        version: Int = ExportRecord.currentVersion,
        applicationFingerprint: String,
        buildInputFingerprint: String,
        outputPath: String,
        exportedAt: Date
    ) {
        self.version = version
        self.applicationFingerprint = applicationFingerprint
        self.buildInputFingerprint = buildInputFingerprint
        self.outputPath = outputPath
        self.exportedAt = exportedAt
    }
}

public struct ExportInputs: Equatable, Sendable {
    public var applicationFingerprint: String
    public var buildInputFingerprint: String

    public init(applicationFingerprint: String, buildInputFingerprint: String) {
        self.applicationFingerprint = applicationFingerprint
        self.buildInputFingerprint = buildInputFingerprint
    }
}

public enum ExportFreshness: String, Equatable, Sendable {
    case current
    case neverExported
    case applicationChanged
    case buildInputsChanged

    public static func evaluate(current: ExportInputs, lastExport: ExportRecord?) -> ExportFreshness {
        guard let lastExport else { return .neverExported }
        if current.applicationFingerprint != lastExport.applicationFingerprint { return .applicationChanged }
        if current.buildInputFingerprint != lastExport.buildInputFingerprint { return .buildInputsChanged }
        return .current
    }
}

public struct ProjectLifecycleState: Equatable, Sendable {
    public private(set) var projectURL: URL?
    public private(set) var isDirty: Bool
    public private(set) var lastExport: ExportRecord?

    public init(projectURL: URL? = nil, isDirty: Bool = false, lastExport: ExportRecord? = nil) {
        self.projectURL = projectURL
        self.isDirty = isDirty
        self.lastExport = lastExport
    }

    public enum Event: Equatable, Sendable {
        case edited
        case saveSucceeded(URL)
        case exportSucceeded(ExportRecord)
        case cancelled
        case failed
    }

    public mutating func apply(_ event: Event) {
        switch event {
        case .edited:
            isDirty = true
        case .saveSucceeded(let url):
            projectURL = url
            isDirty = false
        case .exportSucceeded(let record):
            lastExport = record
        case .cancelled, .failed:
            break
        }
    }
}
