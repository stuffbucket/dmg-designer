import AppKit
import Foundation

struct ApplicationSignatureDetails {
    let isSigned: Bool
    let status: String
    let identity: String?
}

enum ApplicationSignatureVerifier {
    static func isSigned(at url: URL) -> Bool { inspect(at: url).isSigned }

    static func inspect(at url: URL) -> ApplicationSignatureDetails {
        let verification = Process()
        verification.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        verification.arguments = ["--verify", "--deep", "--strict", url.path]
        verification.standardOutput = FileHandle.nullDevice
        verification.standardError = FileHandle.nullDevice

        do {
            try verification.run()
            verification.waitUntilExit()
            guard verification.terminationStatus == 0 else {
                return ApplicationSignatureDetails(isSigned: false, status: "Unsigned or invalid", identity: nil)
            }

            let details = Process()
            let detailsPipe = Pipe()
            details.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            details.arguments = ["--display", "--verbose=4", url.path]
            details.standardOutput = FileHandle.nullDevice
            details.standardError = detailsPipe
            try details.run()
            let data = detailsPipe.fileHandleForReading.readDataToEndOfFile()
            details.waitUntilExit()
            let output = String(decoding: data, as: UTF8.self)
            let identity = output
                .split(whereSeparator: \.isNewline)
                .map(String.init)
                .first(where: { $0.hasPrefix("Authority=") })
                .map { String($0.dropFirst("Authority=".count)) }
            let isAdHoc = output.contains("Signature=adhoc")
            let isSigned = details.terminationStatus == 0 && !isAdHoc && identity != nil
            return ApplicationSignatureDetails(
                isSigned: isSigned,
                status: isSigned ? "Signed" : (isAdHoc ? "Ad hoc (treated as unsigned)" : "Unsigned"),
                identity: isSigned ? identity : nil
            )
        } catch {
            return ApplicationSignatureDetails(isSigned: false, status: "Unavailable", identity: nil)
        }
    }
}

struct ApplicationMetadata {
    let displayName: String
    let bundleIdentifier: String?
    let shortVersion: String?
    let buildVersion: String?
    let signatureStatus: String
    let signatureIdentity: String?
    let architectures: [String]

    static func load(from url: URL) -> ApplicationMetadata {
        let bundle = Bundle(url: url)
        let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let signature = ApplicationSignatureVerifier.inspect(at: url)
        return ApplicationMetadata(
            displayName: displayName,
            bundleIdentifier: bundle?.bundleIdentifier,
            shortVersion: bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            buildVersion: bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            signatureStatus: signature.status,
            signatureIdentity: signature.identity,
            architectures: architectures(for: bundle?.executableURL)
        )
    }

    private static func architectures(for executableURL: URL?) -> [String] {
        guard let executableURL else { return [] }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/lipo")
        process.arguments = ["-archs", executableURL.path]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return [] }
            return String(decoding: data, as: UTF8.self)
                .split(whereSeparator: \.isWhitespace)
                .map(String.init)
        } catch {
            return []
        }
    }
}

@MainActor
func attachApplication(
    _ url: URL,
    isSigned: Bool,
    allowUnsigned: Bool,
    to document: DesignDocument
) -> (itemID: UUID, icon: NSImage?) {
    document.sourceAppPath = url.path
    document.sourceAppIsSigned = isSigned
    document.allowUnsignedApp = allowUnsigned
    document.synchronizeApplicationItem()

    let appName = url.deletingPathExtension().lastPathComponent
    let index = document.items.firstIndex(where: { $0.kind == .application })!
    document.items[index].label = appName
    document.items[index].sourcePath = url.path
    document.items[index].customIconPath = nil
    let attachedIcon = IconArtworkLoader.applicationIcon(at: url)
    if ["Your App", "Install", "Aurora App", "Studio App", "Application Not Selected"].contains(document.volumeName) {
        let oldVolumeName = document.volumeName
        let usedDefaultFilename = document.outputFilename == DesignDocument.defaultOutputFilename(for: oldVolumeName)
        document.volumeName = appName
        if usedDefaultFilename {
            document.outputFilename = DesignDocument.defaultOutputFilename(for: appName)
        }
    }
    document.refreshEstimatedImageSize()
    return (document.items[index].id, attachedIcon)
}
